import SwiftUI

/// Quellenangaben (von Transitous und OpenStreetMap verlangt) und Hinweise.
struct InfoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(JourneyTracker.self) private var tracker

    var body: some View {
        NavigationStack {
            List {
                Section("Gültigkeit") {
                    Text("D-TicketPlaner zeigt nur Verbindungen mit Nah- und Regionalverkehr. IC erscheinen nur auf Abschnitten, die laut Fahrplandaten für Nahverkehrstickets freigegeben sind. Alle Angaben ohne Gewähr; maßgeblich sind die Bedingungen der Verkehrsunternehmen.")
                    Text("D-TicketPlaner ist ein unabhängiges Projekt und kein Angebot der Deutschen Bahn oder der Verkehrsverbünde.")
                }
                Section("Daten") {
                    Link("Fahrplandaten: Transitous und Quellen", destination: URL(string: "https://transitous.org/sources/")!)
                    Link("Kartendaten: © OpenStreetMap-Mitwirkende", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                    Link("Transitous unterstützen", destination: URL(string: "https://transitous.org/donate/")!)
                }
                Section("Datenschutz") {
                    Text("Suchbegriffe, gewählte Kartenpunkte, Start, Ziel und Zeit gehen zur Berechnung an Transitous. Deinen Standort fragt D-TicketPlaner nur ab, wenn du ihn als Start oder Ziel oder auf der Karte verwendest, und sendet ihn auf etwa zehn Meter gerundet. Lieblingsstrecken, häufig gewählte Orte und die aktuelle Reise bleiben auf deinem Gerät und in dessen Backup. D-TicketPlaner enthält weder Werbung noch Tracking.")
                    if tracker.pushServer != nil {
                        Text("Schaltest du Mitteilungen ein, erhält der NahWeg-Server die gewählte Verbindung samt Start und Ziel sowie die Kennung deines Geräts für Mitteilungen. Er löscht beides, wenn du sie ausschaltest, spätestens kurz nach der Ankunft. Die Mitteilungen stellt Apple zu.")
                    }
                    Link("Datenschutz bei Transitous", destination: URL(string: "https://transitous.org/privacy/")!)
                }
                PushServerSection()
                Section {
                    LabeledContent("Version", value: AppConfig.version)
                }
            }
            .navigationTitle("Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
    }
}
