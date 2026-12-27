import Foundation

// Der Regionalzug-Eintrag eines freigegebenen IC enthält nur Planzeiten.
// Verspätung, Ausfall und Gleis stehen am regulären Eintrag desselben Zuges.

private struct Departures: Decodable {
    struct Entry: Decodable {
        struct Stop: Decodable { let scheduledDeparture: Date? }
        let place: Stop
        let displayName: String?
        let tripId: String
        let realTime: Bool
    }
    let stopTimes: [Entry]
}

extension TransitClient {
    /// Ergänzt freigegebene IC um die Live-Daten des regulären Zuges.
    /// Schlägt eine Anfrage fehl, gilt das für die ganze Aktualisierung: Mit
    /// Planzeiten sähe ein verspäteter Zug sonst plötzlich pünktlich aus.
    func addingLiveICs(to itinerary: Itinerary) async throws -> Itinerary {
        var result = itinerary
        for (index, leg) in itinerary.legs.enumerated() where leg.isReleasedIC {
            if let live = try await liveIC(for: leg) {
                result = result.replacingLeg(at: index, with: live)
            }
        }
        return result
    }

    private func liveIC(for leg: Leg) async throws -> Leg? {
        let departures: Departures = try await get("v5/stoptimes", [
            ("center", "\(leg.from.lat),\(leg.from.lon)"),
            ("radius", "300"),
            ("time", ISO8601DateFormatter().string(from: leg.scheduledStartTime)),
            ("mode", Mode.longDistance.rawValue),
            ("n", "20"),
        ])
        // Derselbe Zug kann mehrfach eingetragen sein, dann zählt der mit Live-Daten.
        let matches = departures.stopTimes.filter {
            $0.displayName == leg.lineName && $0.place.scheduledDeparture == leg.scheduledStartTime
        }
        guard let match = matches.first(where: \.realTime) ?? matches.first else { return nil }

        let trip: Itinerary = try await get("v5/trip", [
            ("tripId", match.tripId), ("detailedLegs", "false"), ("language", "de"),
        ])
        return trip.legs.first.flatMap(leg.withLiveData)
    }
}

extension Leg {
    /// Dieselbe Fahrt mit den Zeiten, Gleisen und Meldungen von `train`, der
    /// meist weiter fährt als der freigegebene Abschnitt.
    func withLiveData(of train: Leg) -> Leg? {
        let stops = [train.from] + (train.intermediateStops ?? []) + [train.to]
        guard let first = stops.firstIndex(where: { $0.scheduledDeparture == scheduledStartTime }),
              let last = stops[first...].firstIndex(where: { $0.scheduledArrival == scheduledEndTime }), last > first,
              let start = stops[first].departure, let end = stops[last].arrival
        else { return nil }
        return Leg(
            mode: mode, from: stops[first], to: stops[last], duration: Int(end.timeIntervalSince(start)),
            startTime: start, endTime: end, scheduledStartTime: scheduledStartTime, scheduledEndTime: scheduledEndTime,
            realTime: train.realTime, cancelled: train.cancelled, headsign: headsign, displayName: displayName,
            routeShortName: routeShortName, tripShortName: tripShortName, agencyName: agencyName,
            intermediateStops: Array(stops[(first + 1)..<last]), alerts: (alerts ?? []) + (train.alerts ?? []))
    }

    func shifted(by seconds: TimeInterval) -> Leg {
        Leg(
            mode: mode, from: from, to: to, duration: duration,
            startTime: startTime + seconds, endTime: endTime + seconds,
            scheduledStartTime: scheduledStartTime, scheduledEndTime: scheduledEndTime,
            realTime: realTime, cancelled: cancelled, headsign: headsign, displayName: displayName,
            routeShortName: routeShortName, tripShortName: tripShortName, agencyName: agencyName,
            intermediateStops: intermediateStops, alerts: alerts)
    }
}

extension Itinerary {
    /// Verschiebt auch die Wege danach und, beim ersten Zug, die Wege davor.
    func replacingLeg(at index: Int, with new: Leg) -> Itinerary {
        let old = legs[index]
        var legs = legs
        legs[index] = new
        for next in legs.indices[(index + 1)...].prefix(while: { legs[$0].isOwnWay }) {
            legs[next] = legs[next].shifted(by: new.endTime.timeIntervalSince(old.endTime))
        }
        if legs[..<index].allSatisfy(\.isOwnWay) {
            for previous in 0..<index {
                legs[previous] = legs[previous].shifted(by: new.startTime.timeIntervalSince(old.startTime))
            }
        }
        let start = legs[0].startTime, end = legs[legs.count - 1].endTime
        return Itinerary(
            duration: Int(end.timeIntervalSince(start)), startTime: start, endTime: end,
            transfers: transfers, legs: legs, reference: reference)
    }
}
