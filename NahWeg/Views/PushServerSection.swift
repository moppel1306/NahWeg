import NahWegKit
import SwiftUI

/// Adresse des eigenen Push-Servers.
struct PushServerSection: View {
    @Environment(JourneyTracker.self) private var tracker
    @State private var address = ""
    @State private var status = "Meldet Verspätungen auch bei geschlossener App. Ohne eigenen Server leer lassen."

    var body: some View {
        Section {
            TextField("https://…", text: $address)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { Task { await save() } }
        } header: {
            Text("Eigener Push-Server")
        } footer: {
            Text(status)
        }
        .onAppear { address = tracker.pushServer?.absoluteString ?? "" }
    }

    private func save() async {
        guard !address.trimmingCharacters(in: .whitespaces).isEmpty else {
            tracker.setPushServer(nil)
            status = "Push-Server ausgeschaltet."
            return
        }
        guard let url = PushServerClient.address(from: address) else {
            status = "Die Adresse ist ungültig. Sie muss mit https:// beginnen."
            return
        }
        status = "Prüfe Verbindung …"
        do {
            let isReady = try await PushServerClient(baseURL: url).check()
            address = url.absoluteString
            tracker.setPushServer(url)
            status = isReady
                ? "Server verbunden."
                : "Server verbunden. Ihm fehlt noch der Apple-Schlüssel, bis dahin verschickt er nichts."
        } catch {
            status = "Unter dieser Adresse antwortet kein NahWeg-Server. Nicht gespeichert."
        }
    }
}
