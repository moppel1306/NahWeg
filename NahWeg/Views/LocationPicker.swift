import NahWegKit
import SwiftUI

/// Sucht Haltestellen, Adressen und Orte während der Eingabe.
struct LocationPicker: View {
    let title: String
    let offersCurrentPosition: Bool
    /// Bisherige Auswahl, dort öffnet sich die Karte.
    let current: Endpoint?
    let onSelect: (Endpoint) -> Void

    @Environment(JourneySearch.self) private var search
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Location] = []
    @State private var searchedTerm: String?
    @State private var errorMessage: String?
    @State private var isPresented = true

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                if offersCurrentPosition, term.isEmpty {
                    Button("Aktueller Standort", systemImage: "location.fill") {
                        select(.currentPosition)
                    }
                }
                if term.isEmpty {
                    NavigationLink {
                        MapPicker(title: title, start: current) { select(.place($0)) }
                    } label: {
                        Label("Auf der Karte wählen", systemImage: "map")
                    }
                    frequentSection
                }
                ForEach(results) { location in
                    Button {
                        select(.place(location))
                    } label: {
                        row(for: location)
                    }
                    .tint(.primary)
                }
            }
            .overlay {
                if let errorMessage {
                    ContentUnavailableView(
                        "Suche nicht möglich", systemImage: "wifi.exclamationmark", description: Text(errorMessage))
                } else if results.isEmpty, let searchedTerm, searchedTerm == term {
                    ContentUnavailableView.search(text: searchedTerm)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
            .searchable(
                text: $query, isPresented: $isPresented,
                placement: .navigationBarDrawer(displayMode: .always), prompt: "Haltestelle oder Adresse")
            .autocorrectionDisabled()
            .task(id: term) { await update() }
        }
    }

    @ViewBuilder
    private var frequentSection: some View {
        let places = search.frequentPlaces.top(8)
        if !places.isEmpty {
            Section("Häufig gewählt") {
                ForEach(places) { location in
                    Button {
                        select(.place(location))
                    } label: {
                        row(for: location)
                    }
                    .tint(.primary)
                    .swipeActions {
                        Button("Löschen", systemImage: "trash", role: .destructive) {
                            search.frequentPlaces.remove(location)
                        }
                    }
                }
            }
        }
    }

    private func select(_ endpoint: Endpoint) {
        if case .place(let location) = endpoint { search.frequentPlaces.record(location) }
        onSelect(endpoint)
        dismiss()
    }

    private func row(for location: Location) -> some View {
        Label {
            VStack(alignment: .leading) {
                Text(location.title)
                    .foregroundStyle(.primary)
                if let subtitle = location.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: location.isStop ? "tram.fill" : "mappin.and.ellipse")
        }
    }

    /// `task(id:)` bricht den vorigen Lauf bei jeder Eingabe ab; die kurze
    /// Pause sorgt dafür, dass nicht jeder Buchstabe eine Anfrage auslöst.
    private func update() async {
        let term = self.term
        errorMessage = nil
        guard term.count >= 2 else {
            results = []
            searchedTerm = nil
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(350))
            let found = try await search.client.searchLocations(term)
            try Task.checkCancellation()
            results = found
            searchedTerm = term
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            errorMessage = error.localizedDescription
        }
    }
}
