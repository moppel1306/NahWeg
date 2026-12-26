import Foundation
import Logging
import NahWegKit

/// Überwacht die angemeldeten Verbindungen und verschickt Änderungen.
actor JourneyWatcher {
    enum RegistrationError: Error {
        case invalid, full
    }

    private var registrations: [UUID: PushRegistration]
    private var nextCheck: [UUID: Date] = [:]

    private let file: LocalFile<[UUID: PushRegistration]>
    private let transit: TransitClient
    private let sender: any PushSender
    private let limit: Int
    private let logger: Logger

    init(file: URL, transit: TransitClient, sender: any PushSender, limit: Int, logger: Logger) {
        self.file = LocalFile(url: file)
        self.transit = transit
        self.sender = sender
        self.limit = limit
        self.logger = logger
        registrations = self.file.load() ?? [:]
    }

    var count: Int { registrations.count }

    func register(_ new: PushRegistration, id: UUID, at now: Date = .now) async throws {
        guard new.isValid(at: now) else { throw RegistrationError.invalid }
        guard registrations[id] != nil || registrations.count < limit else { throw RegistrationError.full }
        // Erfundene Geräte lehnt Apple hier ab, sie belegen also keinen Platz.
        if registrations[id]?.deviceToken != new.deviceToken {
            do { try await sender.wake(new) } catch PushError.deviceGone { throw RegistrationError.invalid }
        }

        var registration = new
        if let known = registrations[id], known.journey.itinerary.id == new.journey.itinerary.id {
            // Der Server weiß, was er schon gemeldet hat; sonst käme es doppelt.
            registration.journey = known.journey
            registration.journey.leadMinutes = new.journey.leadMinutes
        }
        for (other, existing) in registrations where other != id && existing.deviceToken == new.deviceToken {
            forget(other)
        }
        registrations[id] = registration
        nextCheck[id] = nil
        save()
    }

    func unregister(_ id: UUID) {
        forget(id)
        save()
    }

    func checkAll(at now: Date = .now) async {
        for (id, registration) in registrations {
            if registration.journey.isOver(at: now) {
                forget(id)
            } else if now >= nextCheck[id] ?? .distantPast {
                await check(id, registration, at: now)
            }
        }
        save()
    }

    private func check(_ id: UUID, _ registration: PushRegistration, at now: Date) async {
        nextCheck[id] = now.addingTimeInterval(Self.interval(for: registration.journey, at: now))
        guard registration.journey.itinerary.isWorthRefreshing(at: now) else { return }
        do {
            let fresh = try await transit.refresh(registration.journey.itinerary)
            // Während der Abfrage kann der Auftrag geändert oder gelöscht worden sein.
            guard var current = registrations[id],
                  current.journey.itinerary.id == registration.journey.itinerary.id
            else { return }

            let messages = current.journey.update(with: fresh, at: now)
            for message in messages { try await sender.send(message, to: current) }
            if !messages.isEmpty { try? await sender.wake(current) }

            // Erst nach dem Versand merken: Schlägt er fehl, folgt ein neuer Versuch.
            guard let latest = registrations[id],
                  latest.journey.itinerary.id == current.journey.itinerary.id else { return }
            current.deviceToken = latest.deviceToken
            current.sandbox = latest.sandbox
            current.journey.leadMinutes = latest.journey.leadMinutes
            registrations[id] = current
        } catch PushError.deviceGone {
            forget(id)
        } catch {
            logger.warning("Prüfung fehlgeschlagen: \(error)")
        }
    }

    /// Ab einer Stunde vor dem Aufbruch jede Minute, vorher seltener, um
    /// Transitous nicht unnötig zu belasten.
    static func interval(for journey: TrackedJourney, at now: Date) -> TimeInterval {
        let untilLeaving = journey.itinerary.leaveTime.timeIntervalSince(now)
        if untilLeaving > 3 * 3600 { return min(untilLeaving - 3 * 3600, 3600) }
        // Etwas unter einer Minute, damit kein Durchlauf knapp verpasst wird.
        return untilLeaving > 3600 ? 295 : 55
    }

    private func forget(_ id: UUID) {
        registrations[id] = nil
        nextCheck[id] = nil
    }

    private func save() { file.save(registrations) }
}
