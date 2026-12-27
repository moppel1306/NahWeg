import NahWegKit
import SwiftUI

/// Startbildschirm: Start, Ziel und Zeit wählen.
struct SearchView: View {
    private enum Field: String, Identifiable {
        case from = "Start", to = "Ziel"
        var id: String { rawValue }
    }

    @Environment(JourneySearch.self) private var search
    @Environment(JourneyTracker.self) private var tracker
    @State private var editing: Field?
    @State private var showsResults = false
    @State private var showsInfo = false
    @State private var showsOptions = false

    var body: some View {
        @Bindable var search = search

        NavigationStack {
            Form {
                if let journey = tracker.tracked {
                    Section("Aktuelle Reise") {
                        NavigationLink {
                            JourneyDetailView(itinerary: journey.itinerary)
                        } label: {
                            trackedRow(journey.itinerary)
                        }
                    }
                }

                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 0) {
                            placeButton(.from, place: search.from)
                            Divider()
                            placeButton(.to, place: search.to)
                        }
                        Button("Start und Ziel tauschen", systemImage: "arrow.up.arrow.down") {
                            search.swapPlaces()
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.circle)
                    }
                }

                Section {
                    Picker("Zeit", selection: $search.timeChoice) {
                        ForEach(JourneySearch.TimeChoice.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    if search.timeChoice != .now {
                        DatePicker(search.timeChoice.rawValue, selection: $search.date)
                    }
                }

                Section {
                    DisclosureGroup(isExpanded: $showsOptions) {
                        accessPickers("Vom Start zur Haltestelle", $search.startAccess)
                        accessPickers("Von der Haltestelle zum Ziel", $search.destinationAccess)
                        Picker("Wartezeit je Umstieg bis", selection: $search.waitLimit) {
                            ForEach(WaitLimit.choices, id: \.self) { Text($0.label) }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Wege und Wartezeit")
                            Text("Start: \(search.startAccess.label)\nZiel: \(search.destinationAccess.label)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    if showsOptions { Text(accessNote) }
                }

                Section {
                    Button {
                        showsResults = true
                    } label: {
                        Text("Verbindung suchen")
                            .bold()
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(!search.canSearch)
                } footer: {
                    Text("Nur Nah- und Regionalverkehr sowie IC auf freigegebenen Abschnitten, ohne ICE, EC, FlixTrain und Fernbus.")
                }

                if !search.favorites.routes.isEmpty {
                    favoritesSection
                }
            }
            .navigationTitle("D-TicketPlaner")
            .toolbar {
                Button("Info", systemImage: "info.circle") { showsInfo = true }
            }
            .navigationDestination(isPresented: $showsResults) { ResultsView() }
            .sheet(item: $editing) { field in
                LocationPicker(
                    title: field.rawValue,
                    offersCurrentPosition: field == .from,
                    current: field == .from ? search.from : search.to
                ) { endpoint in
                    if field == .from { search.from = endpoint } else { search.to = endpoint }
                }
            }
            .sheet(isPresented: $showsInfo) { InfoView() }
        }
    }

    @ViewBuilder
    private func accessPickers(_ title: String, _ access: Binding<StopAccess>) -> some View {
        Picker(title, selection: access.byBike) {
            Label("Zu Fuß", systemImage: "figure.walk").tag(false)
            Label("Mit dem Rad", systemImage: "bicycle").tag(true)
        }
        Picker("Umkreis", selection: access.radius) {
            ForEach(access.wrappedValue.choices, id: \.self) { Text($0.label) }
        }
    }

    private var accessNote: String {
        let note = "Haltestellen im Umkreis werden einbezogen, die Wege zählen zur Reisezeit."
        return switch (search.startAccess.byBike, search.destinationAccess.byBike) {
        case (false, false): note
        case (true, false): note + " Das Rad bleibt an der ersten Haltestelle."
        case (false, true): note + " Das Rad muss an der letzten Haltestelle bereitstehen."
        case (true, true): note + " Nimmst du dein Rad mit, brauchst du dafür meist ein eigenes Ticket."
        }
    }

    @ViewBuilder
    private func trackedRow(_ itinerary: Itinerary) -> some View {
        if let first = itinerary.transitLegs.first, let last = itinerary.transitLegs.last {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(first.startTime.clock) \(first.from.name)")
                Text("\(last.endTime.clock) \(last.to.name)")
                if let problem = itinerary.problems.first {
                    Text(problem.text)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .monospacedDigit()
        }
    }

    private var favoritesSection: some View {
        Section("Lieblingsstrecken") {
            ForEach(search.favorites.routes) { route in
                Button {
                    open(from: route.from, to: route.to)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(route.from.title)
                        Label(route.to.title, systemImage: "arrow.turn.down.right")
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .leading) {
                    Button("Rückweg", systemImage: "arrow.uturn.backward") {
                        open(from: route.to, to: route.from)
                    }
                    .tint(.accentColor)
                }
                .swipeActions(edge: .trailing) {
                    Button("Löschen", systemImage: "trash", role: .destructive) {
                        search.favorites.remove(route)
                    }
                }
            }
            .onMove { source, destination in
                if let index = source.first { search.favorites.move(from: index, to: destination) }
            }
        }
    }

    private func open(from: Endpoint, to: Endpoint) {
        search.from = from
        search.to = to
        showsResults = true
    }

    private func placeButton(_ field: Field, place: Endpoint?) -> some View {
        Button {
            editing = field
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(field.rawValue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(place?.title ?? "Haltestelle oder Adresse")
                    .foregroundStyle(place == nil ? .secondary : .primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
