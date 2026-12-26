import NahWegKit
import SwiftUI

/// Einzelne Verbindung. Aktualisiert sich jede Minute, solange sie sichtbar ist.
struct JourneyDetailView: View {
    @State private var itinerary: Itinerary
    @State private var updatedAt: Date?
    @State private var updateFailed = false

    @Environment(JourneySearch.self) private var search
    @Environment(JourneyTracker.self) private var tracker
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(itinerary: Itinerary) {
        _itinerary = State(initialValue: itinerary)
    }

    var body: some View {
        let hints = TicketRules.hints(for: itinerary)
        let problems = itinerary.problems

        List {
            if !problems.isEmpty {
                Section {
                    ForEach(problems, id: \.self) { problem in
                        Label(problem.text, systemImage: problem.isSevere ? "xmark.octagon.fill" : "clock.badge.exclamationmark")
                            .foregroundStyle(problem.isSevere ? .red : .orange)
                    }
                    if problems.contains(where: \.isSevere) {
                        Button("Neue Verbindung suchen", systemImage: "magnifyingglass") {
                            dismiss()
                            Task { await search.search() }
                        }
                    }
                }
            }

            Section {
                if let departure = itinerary.transitLegs.first?.startTime {
                    TimelineView(.everyMinute) { context in
                        LabeledContent("Abfahrt", value: departure.departureText(at: context.date))
                            .bold()
                    }
                }
                LabeledContent("Reisezeit", value: itinerary.duration.durationText)
                if !itinerary.isWalkOnly {
                    LabeledContent("Umstiege", value: String(itinerary.transfers))
                }
            } footer: {
                if updateFailed {
                    Text("Aktualisierung fehlgeschlagen. Die Zeiten können veraltet sein.")
                } else if let updatedAt {
                    Text("Aktualisiert um \(updatedAt.clock)")
                }
            }

            if !itinerary.isWalkOnly, itinerary.endTime > .now {
                TrackingSection(itinerary: itinerary)
            }

            if !itinerary.alerts.isEmpty {
                Section("Meldungen") {
                    ForEach(itinerary.alerts, id: \.self) { alert in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(alert.title).bold()
                            if let details = alert.details { Text(details) }
                        }
                        .font(.subheadline)
                    }
                }
            }

            if !hints.isEmpty {
                Section("Ticket prüfen") {
                    ForEach(hints, id: \.self) { hint in
                        Label(hint.text, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                    }
                }
            }

            if let stop = itinerary.firstStopWithoutWalk {
                WalkRow(walk: .toStop(stop), duration: nil)
            }

            ForEach(Array(itinerary.legs.enumerated()), id: \.offset) { index, leg in
                if leg.isOwnWay {
                    if leg.duration >= 60 {
                        WalkRow(walk: itinerary.walk(at: index), duration: leg.duration)
                    }
                } else {
                    TransitLegSection(leg: leg)
                }
            }
        }
        .navigationTitle(itinerary.startTime.formatted(date: .abbreviated, time: .omitted))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await update() }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled, itinerary.isWorthRefreshing() {
                await update()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private func update() async {
        do {
            itinerary = try await search.client.refresh(itinerary)
            tracker.apply(itinerary)
            updatedAt = .now
            updateFailed = false
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            updateFailed = true
        }
    }
}

/// Fußweg, Radweg oder Umstieg. Ein Tipp auf einen Weg öffnet die Navigation in Apple Karten.
private struct WalkRow: View {
    let walk: Walk
    /// Sekunden
    let duration: Int?

    var body: some View {
        if let url = walk.directionsURL {
            Link(destination: url) {
                HStack {
                    label(systemImage: walk.isByBike ? "bicycle" : "figure.walk")
                    Spacer()
                    Image(systemName: "arrow.triangle.turn.up.right.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.tint)
                }
            }
            .accessibilityHint("Öffnet die Navigation in Apple Karten")
        } else {
            label(systemImage: "arrow.left.arrow.right")
        }
    }

    private func label(systemImage: String) -> some View {
        Label {
            VStack(alignment: .leading) {
                Text(walk.title)
                    .foregroundStyle(Color.primary)
                if let duration {
                    Text(duration.durationText)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
            }
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(Color.secondary)
        }
    }
}

private struct TransitLegSection: View {
    let leg: Leg

    var body: some View {
        Section {
            stopRow(leg.from, time: leg.startTime, planned: leg.scheduledStartTime)
            if let stops = leg.intermediateStops, !stops.isEmpty {
                DisclosureGroup("\(stops.count == 1 ? "1 Zwischenhalt" : "\(stops.count) Zwischenhalte") · \(leg.duration.durationText)") {
                    ForEach(Array(stops.enumerated()), id: \.offset) { _, stop in
                        if let time = stop.expectedTime {
                            stopRow(stop, time: time, planned: stop.plannedTime ?? time)
                        }
                    }
                }
                .font(.subheadline)
            }
            stopRow(leg.to, time: leg.endTime, planned: leg.scheduledEndTime)
        } header: {
            HStack {
                Text(leg.lineName).bold()
                if let headsign = leg.headsign, !headsign.isEmpty {
                    Text("Richtung \(headsign)")
                }
            }
            .textCase(nil)
        } footer: {
            VStack(alignment: .leading) {
                if !leg.realTime { Text("Planzeiten, noch keine Echtzeitdaten") }
                if isTrackMissing { Text("Gleis unbekannt, bitte auf die Anzeige am Bahnhof achten") }
            }
        }
    }

    /// Manche Verkehrsunternehmen liefern für ihre Züge keine Gleise.
    private var isTrackMissing: Bool {
        [.regionalRail, .regionalFastRail, .suburban].contains(leg.mode) && leg.from.displayTrack == nil
    }

    private func stopRow(_ place: Place, time: Date, planned: Date) -> some View {
        let delay = Int((time.timeIntervalSince(planned) / 60).rounded())
        let isCancelled = leg.cancelled == true || place.cancelled == true

        return HStack(alignment: .firstTextBaseline) {
            // Groß die tatsächliche Zeit; die Planzeit nur durchgestrichen darunter.
            VStack(alignment: .leading) {
                Text(time.clock)
                    .bold()
                    .foregroundStyle(timeColor(delay))
                if delay != 0 {
                    Text(planned.clock)
                        .font(.caption)
                        .strikethrough()
                        .foregroundStyle(Color.secondary)
                }
            }
            .monospacedDigit()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(delay == 0 ? time.clock : "\(time.clock), geplant \(planned.clock)")
            VStack(alignment: .leading) {
                Text(place.name)
                    .strikethrough(isCancelled)
                if isCancelled {
                    Text("Halt entfällt")
                        .font(.caption)
                        .foregroundStyle(Color.red)
                }
            }
            Spacer()
            if let track = place.displayTrack {
                VStack(alignment: .trailing) {
                    Text("Gl. \(track)")
                        .foregroundStyle(place.formerTrack == nil ? Color.secondary : Color.red)
                    if let former = place.formerTrack {
                        Text("statt \(former)")
                            .foregroundStyle(Color.secondary)
                    }
                }
                .font(.caption)
            }
        }
    }

    private func timeColor(_ delay: Int) -> Color {
        guard leg.realTime else { return .primary }
        return delay > 0 ? .red : .green
    }
}
