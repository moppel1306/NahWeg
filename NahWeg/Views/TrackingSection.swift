import NahWegKit
import SwiftUI

/// Mitteilungen zur angezeigten Verbindung ein- und ausschalten.
struct TrackingSection: View {
    let itinerary: Itinerary

    @Environment(JourneyTracker.self) private var tracker
    @Environment(\.openURL) private var openURL
    @State private var isDenied = false

    var body: some View {
        let journey = tracker.isTracking(itinerary) ? tracker.tracked : nil

        Section {
            Toggle(isOn: Binding(get: { journey != nil }, set: toggle)) {
                Label("Mitteilungen", systemImage: "bell")
            }
            if let journey {
                Picker("Erinnern", selection: Binding(get: { journey.leadMinutes }, set: tracker.setLeadMinutes)) {
                    ForEach([0, 5, 10, 15, 20, 30, 45, 60], id: \.self) { minutes in
                        Text(minutes == 0 ? "beim Aufbruch" : "\(minutes) Min. vorher")
                    }
                }
                LabeledContent("Aufbruch", value: "\(journey.itinerary.leaveTime.clock) Uhr")
            }
        } footer: {
            if journey != nil {
                Text(explanation)
            }
        }
        .alert("Mitteilungen sind ausgeschaltet", isPresented: $isDenied) {
            Button("Einstellungen öffnen") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Erlaube D-TicketPlaner Mitteilungen, um an den Aufbruch erinnert zu werden.")
        }
    }

    private var explanation: String {
        let start = itinerary.firstStopWithoutWalk == nil
            ? ""
            : "Der Weg zur ersten Haltestelle ist nicht eingerechnet. "
        if tracker.isPushActive {
            return start + "Änderungen meldet dir der NahWeg-Server, auch bei geschlossener App. Er erhält dafür diese Verbindung und die Kennung deines Geräts für Mitteilungen und löscht beides nach der Reise."
        }
        return start + "Änderungen prüft die App jede Minute, solange sie offen ist. Im Hintergrund entscheidet iOS, wann sie nachsehen darf; Verspätungen können dann später gemeldet werden."
    }

    private func toggle(_ isOn: Bool) {
        guard isOn else { return tracker.stop() }
        Task { isDenied = await !tracker.start(itinerary) }
    }
}
