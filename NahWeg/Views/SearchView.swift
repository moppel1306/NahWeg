import NahWegKit
import SwiftUI

/// Startbildschirm: Start, Ziel und Zeit wählen.
struct SearchView: View {
    private enum Field: String, Identifiable {
        case from = "Start", to = "Ziel"
        var id: String { rawValue }
    }

    @Environment(JourneySearch.self) private var search
    @State private var editing: Field?
    @State private var showsResults = false
    @State private var showsInfo = false

    var body: some View {
        @Bindable var search = search

        NavigationStack {
            Form {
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
                    Button {
                        showsResults = true
                    } label: {
                        Text("Verbindung suchen")
                            .bold()
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(!search.canSearch)
                } footer: {
                    Text("Nur Nah- und Regionalverkehr, ohne ICE, IC, EC, FlixTrain und Fernbus.")
                }
            }
            .navigationTitle("NahWeg")
            .toolbar {
                Button("Info", systemImage: "info.circle") { showsInfo = true }
            }
            .navigationDestination(isPresented: $showsResults) { ResultsView() }
            .sheet(item: $editing) { field in
                LocationPicker(title: field.rawValue, offersCurrentPosition: field == .from) { endpoint in
                    if field == .from { search.from = endpoint } else { search.to = endpoint }
                }
            }
            .sheet(isPresented: $showsInfo) { InfoView() }
        }
    }

    private func placeButton(_ field: Field, place: JourneySearch.Endpoint?) -> some View {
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
