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

            ForEach(Array(itinerary.legs.enumerated()), id: \.offset) { _, leg in
                if leg.isWalk {
                    if leg.duration >= 60 {
                        Label("\(leg.duration.durationText) Fußweg", systemImage: "figure.walk")
                            .foregroundStyle(.secondary)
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
