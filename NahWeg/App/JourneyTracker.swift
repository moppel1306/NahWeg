import BackgroundTasks
import Foundation
import NahWegKit
import Observation
import UIKit
import UserNotifications

/// Begleitet eine Verbindung mit Mitteilungen.
///
/// Erinnerungen werden fest auf dem iPhone geplant und kommen auch bei
/// geschlossener App pünktlich. Änderungen bemerkt die App jede Minute, solange
/// sie offen ist, sonst nur, wenn iOS ihr eine Aktualisierung erlaubt. Mit
/// eingerichtetem Push-Server überwacht zusätzlich dieser die Verbindung.
@MainActor
@Observable
final class JourneyTracker {
    nonisolated static let refreshTaskID = "io.github.moppel1306.NahWeg.refresh"

    private(set) var tracked: TrackedJourney?
    private var push: PushState

    /// Der Server meldet Änderungen; die App schweigt dann, sonst käme alles doppelt.
    var isPushActive: Bool { push.isActive }

    /// Eigener Push-Server, siehe Server/README.md. `nil` schaltet Push ab.
    var pushServer: URL? { push.server }

    private let client = TransitClient(userAgent: AppConfig.userAgent)
    private let file = LocalFile<TrackedJourney>(url: LocalFile<TrackedJourney>.defaultURL("Begleitung.json"))
    private let pushFile = LocalFile<PushState>(url: LocalFile<PushState>.defaultURL("Push.json"))
    private var deviceToken: String?
    private var pushSync: Task<Void, Never>?
    private let presenter = NotificationPresenter()
    private var center: UNUserNotificationCenter { .current() }

    init() {
        tracked = file.load()
        push = pushFile.load() ?? PushState()
        center.delegate = presenter
        stopIfOver()
    }

    func isTracking(_ itinerary: Itinerary) -> Bool { tracked?.itinerary.id == itinerary.id }

    /// Liefert `false`, wenn Mitteilungen nicht erlaubt sind.
    func start(_ itinerary: Itinerary) async -> Bool {
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return false }
        // Beginnt die Reise an der Haltestelle, ist der Weg dorthin nicht eingerechnet.
        store(TrackedJourney(itinerary, leadMinutes: itinerary.firstStopWithoutWalk == nil ? 5 : 15))
        syncPush()
        return true
    }

    func stop() {
        tracked = nil
        file.delete()
        center.removeAllPendingNotificationRequests()
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshTaskID)
        syncPush()
    }

    func setLeadMinutes(_ minutes: Int) {
        guard var journey = tracked else { return }
        journey.leadMinutes = minutes
        store(journey)
        syncPush()
    }

    /// Übernimmt neue Zeiten, auch wenn sie die Detailansicht geladen hat.
    func apply(_ itinerary: Itinerary) {
        guard var journey = tracked, isTracking(itinerary) else { return }
        let messages = journey.update(with: itinerary)
        store(journey)
        guard !isPushActive else { return }
        for message in messages { send(message, id: UUID().uuidString, trigger: nil) }
    }

    /// Läuft, solange die App offen ist.
    func followWhileActive() async {
        syncPush()
        while !Task.isCancelled {
            stopIfOver()
            // Die Detailansicht aktualisiert womöglich gerade selbst.
            if let journey = tracked, Date.now.timeIntervalSince(journey.updatedAt) > 50 { await refresh() }
            try? await Task.sleep(for: .seconds(60))
        }
    }

    func refreshInBackground() async {
        stopIfOver()
        scheduleBackgroundRefresh()
        await refresh()
    }

    /// iOS entscheidet selbst, wann es die Aktualisierung wirklich ausführt.
    func scheduleBackgroundRefresh() {
        guard let journey = tracked else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        request.earliestBeginDate = max(
            Date.now.addingTimeInterval(5 * 60), journey.leaveReminderDate.addingTimeInterval(-60 * 60))
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: Push

    func receive(deviceToken: Data) {
        self.deviceToken = deviceToken.map { String(format: "%02x", $0) }.joined()
        syncPush()
    }

    /// Bringt den Server auf den Stand der App, ein Abgleich nach dem anderen.
    private func syncPush() {
        pushSync = Task { [previous = pushSync] in
            await previous?.value
            if let server = push.server { await sync(with: PushServerClient(baseURL: server)) }
        }
    }

    func setPushServer(_ url: URL?) {
        pushSync = Task { [previous = pushSync] in
            await previous?.value
            guard url != push.server else { return }
            if let old = push.server, push.mayBeRegistered {
                try? await PushServerClient(baseURL: old).unregister(id: push.id)
            }
            push = PushState(server: url)
            pushFile.save(push)
            if let url { await sync(with: PushServerClient(baseURL: url)) }
        }
    }

    private func sync(with server: PushServerClient) async {
        do {
            if let journey = tracked {
                guard let deviceToken else {
                    // Der Abgleich läuft weiter, sobald iOS die Gerätekennung liefert.
                    return UIApplication.shared.registerForRemoteNotifications()
                }
                // Auch wenn die Antwort ausbleibt, kann der Auftrag angekommen sein.
                push.mayBeRegistered = true
                pushFile.save(push)
                try await server.register(
                    PushRegistration(deviceToken: deviceToken, sandbox: Self.usesSandbox, journey: journey),
                    id: push.id)
                // Ohne Apple-Schlüssel verschickt der Server nichts, dann meldet weiter die App.
                push.isActive = try await server.check()
            } else if push.mayBeRegistered {
                push.isActive = false
                try await server.unregister(id: push.id)
                push.mayBeRegistered = false
            }
        } catch {
            // Beim nächsten Öffnen der App folgt ein neuer Versuch.
            push.isActive = false
        }
        pushFile.save(push)
    }

    private static var usesSandbox: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    func refresh() async {
        guard let journey = tracked, journey.itinerary.isWorthRefreshing(),
              let new = try? await client.refresh(journey.itinerary)
        else { return }
        apply(new)
    }

    private func stopIfOver() {
        if tracked?.isOver() == true { stop() }
    }

    private func store(_ journey: TrackedJourney) {
        tracked = journey
        file.save(journey)
        center.removeAllPendingNotificationRequests()
        for reminder in journey.reminders() {
            let delay = max(1, reminder.date.timeIntervalSinceNow)
            send(reminder.message, id: reminder.id, trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false))
        }
    }

    private func send(_ message: JourneyMessage, id: String, trigger: UNNotificationTrigger?) {
        let content = UNMutableNotificationContent()
        content.title = message.title
        content.body = message.body
        content.sound = .default
        content.threadIdentifier = "begleitung"
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}

private struct PushState: Codable {
    var server: URL?
    var id = UUID()
    var mayBeRegistered = false
    var isActive = false
}

/// Zeigt Mitteilungen auch an, während die App offen ist.
private final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
