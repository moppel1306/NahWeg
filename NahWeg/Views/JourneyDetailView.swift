import NahWegKit
import SwiftUI

struct JourneyDetailView: View {
    let itinerary: Itinerary

    var body: some View {
        let hints = TicketRules.hints(for: itinerary)

        List {
            Section {
                LabeledContent("Reisezeit", value: itinerary.duration.durationText)
                if !itinerary.isWalkOnly {
                    LabeledContent("Umstiege", value: String(itinerary.transfers))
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
                if leg.isWalk {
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
    }
}

/// Fußweg oder Umstieg. Ein Tipp auf einen Fußweg öffnet die Navigation in Apple Karten.
private struct WalkRow: View {
    let walk: Walk
    /// Sekunden
    let duration: Int?

    var body: some View {
        if let target = walk.navigationTarget {
            Link(destination: target.walkingDirectionsURL) {
                HStack {
                    label(systemImage: "figure.walk")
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
            stopRow(leg.from, time: leg.scheduledStartTime, delay: leg.departureDelayMinutes)
            if let stops = leg.intermediateStops, !stops.isEmpty {
                DisclosureGroup("\(stops.count) Zwischenhalte · \(leg.duration.durationText)") {
                    ForEach(Array(stops.enumerated()), id: \.offset) { _, stop in
                        HStack {
                            Text((stop.departure ?? stop.arrival)?.clock ?? "")
                                .monospacedDigit()
                            Text(stop.name)
                        }
                        .font(.subheadline)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            stopRow(leg.to, time: leg.scheduledEndTime, delay: leg.arrivalDelayMinutes)
        } header: {
            HStack {
                Text(leg.lineName).bold()
                if let headsign = leg.headsign, !headsign.isEmpty {
                    Text("Richtung \(headsign)")
                }
            }
            .textCase(nil)
        } footer: {
            if !leg.realTime { Text("Planzeiten, keine Echtzeitdaten") }
        }
    }

    private func stopRow(_ place: Place, time: Date, delay: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(time.clock)
                .monospacedDigit()
                .bold()
            if delay != 0 {
                Text(delay > 0 ? "+\(delay)" : "\(delay)")
                    .monospacedDigit()
                    .foregroundStyle(delay > 0 ? .red : .green)
                    .accessibilityLabel(delay > 0 ? "\(delay) Minuten später" : "\(-delay) Minuten früher")
            }
            Text(place.name)
            Spacer()
            if let track = place.displayTrack, !track.isEmpty {
                Text("Gl. \(track)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
