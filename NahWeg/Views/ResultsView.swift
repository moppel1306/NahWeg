import NahWegKit
import SwiftUI

struct ResultsView: View {
    @Environment(JourneySearch.self) private var search
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var search = search

        List {
            if !search.results.isEmpty {
                Picker("Sortierung", selection: $search.sort) {
                    ForEach(JourneySort.allCases, id: \.self) { Text($0.label(arriveBy: search.arriveBy)) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            ForEach(search.results) { itinerary in
                NavigationLink {
                    JourneyDetailView(itinerary: itinerary)
                } label: {
                    JourneyRow(itinerary: itinerary)
                }
            }

            if search.hiddenLongWaits > 0, !search.results.isEmpty {
                Section {
                    showHiddenButton
                } footer: {
                    Text(hiddenText)
                }
            }

            if search.phase == .loaded, search.canLoadMore {
                Section {
                    Button {
                        Task { await search.loadMore() }
                    } label: {
                        if search.isLoadingMore {
                            ProgressView()
                        } else {
                            Text(search.arriveBy ? "Frühere Verbindungen" : "Spätere Verbindungen")
                        }
                    }
                    .disabled(search.isLoadingMore)
                } footer: {
                    if let error = search.loadMoreError { Text(error) }
                }
            }
        }
        .overlay {
            switch search.phase {
            case .locating:
                ProgressView("Bestimme Standort …")
            case .loading:
                ProgressView("Suche Verbindungen …")
            case .failed(let message, let fixInSettings):
                ContentUnavailableView {
                    Label("Suche fehlgeschlagen", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    if fixInSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                        Button("Einstellungen öffnen") { openURL(url) }
                    }
                    Button("Erneut versuchen") { Task { await search.search() } }
                }
            case .loaded where search.results.isEmpty:
                ContentUnavailableView {
                    Label("Keine Verbindung gefunden", systemImage: "tram")
                } description: {
                    Text(search.hiddenLongWaits > 0
                        ? hiddenText
                        : "In diesem Zeitraum gibt es keine Verbindung nur mit Nah- und Regionalverkehr.")
                } actions: {
                    if search.hiddenLongWaits > 0 { showHiddenButton }
                }
            case .loaded:
                EmptyView()
            }
        }
        .navigationTitle(search.to.map { "Nach \($0.title)" } ?? "Verbindungen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let from = search.from, let to = search.to {
                let isFavorite = search.favorites.contains(from: from, to: to)
                Button(
                    isFavorite ? "Aus Lieblingsstrecken entfernen" : "Als Lieblingsstrecke speichern",
                    systemImage: isFavorite ? "star.fill" : "star"
                ) {
                    search.favorites.toggle(from: from, to: to)
                }
            }
        }
        .refreshable { await search.search() }
        // Nicht `.task`: das liefe bei der Rückkehr aus den Details erneut.
        .onFirstAppear { await search.search() }
    }

    private var showHiddenButton: some View {
        Button("Trotzdem anzeigen") { search.showsLongWaits = true }
    }

    private var hiddenText: String {
        let count = search.hiddenLongWaits == 1 ? "1 Verbindung" : "\(search.hiddenLongWaits) Verbindungen"
        return "\(count) mit mehr als \(search.waitLimit.label) Wartezeit beim Umsteigen ausgeblendet."
    }
}

private struct FirstAppear: ViewModifier {
    let action: () async -> Void
    @State private var didAppear = false

    func body(content: Content) -> some View {
        content.onAppear {
            guard !didAppear else { return }
            didAppear = true
            Task { await action() }
        }
    }
}

private extension View {
    func onFirstAppear(_ action: @escaping () async -> Void) -> some View {
        modifier(FirstAppear(action: action))
    }
}

private struct JourneyRow: View {
    let itinerary: Itinerary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(itinerary.startTime.clock) – \(itinerary.endTime.clock)")
                    .font(.headline)
                    .monospacedDigit()
                Spacer()
                Text(itinerary.duration.durationText)
                    .font(.headline)
            }
            Text(itinerary.isWalkOnly
                ? "Nur Fußweg"
                : itinerary.transitLegs.map(\.shortLineName).joined(separator: " › "))
                .font(.subheadline)
            if let way = itinerary.wayToFirstStop { wayLabel(way, "bis") }
            if let way = itinerary.wayFromLastStop { wayLabel(way, "ab") }
            HStack {
                if !itinerary.isWalkOnly {
                    Text(itinerary.transfers.transferText)
                }
                if let delay = itinerary.departureDelay {
                    Text(delay > 0 ? "\(delay) Min. später als geplant" : "Abfahrt pünktlich")
                        .foregroundStyle(delay > 0 ? .red : .green)
                }
                if let delay = itinerary.arrivalDelay, delay > 0, (itinerary.departureDelay ?? 0) <= 0 {
                    Text("Ankunft \(delay) Min. später")
                        .foregroundStyle(.red)
                }
                if !Calendar.current.isDateInToday(itinerary.startTime) {
                    Text(itinerary.startTime.formatted(.dateTime.weekday().day().month()))
                }
                Spacer()
                if !TicketRules.hints(for: itinerary).isEmpty {
                    Label("Ticket prüfen", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func wayLabel(_ way: StopWay, _ direction: String) -> some View {
        Label(
            "\(way.seconds.durationText) \(way.byBike ? "mit dem Rad" : "zu Fuß") \(direction) \(way.stop)",
            systemImage: way.byBike ? "bicycle" : "figure.walk")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
