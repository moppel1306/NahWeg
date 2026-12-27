import Foundation

/// Was sich an einer Verbindung seit der Planung geändert hat.
public enum JourneyProblem: Hashable, Sendable {
    case cancelled(line: String)
    case missedConnection(line: String, station: String)
    case tightConnection(line: String, station: String, minutes: Int)

    /// Die Verbindung ist so nicht mehr fahrbar.
    public var isSevere: Bool {
        if case .tightConnection = self { false } else { true }
    }

    public var text: String {
        switch self {
        case .cancelled(let line):
            "\(line) fällt ganz oder an deinem Halt aus."
        case .missedConnection(let line, let station):
            "Anschluss an \(line) in \(station) wird voraussichtlich verpasst."
        case .tightConnection(let line, let station, let minutes):
            "Knapper Umstieg in \(station): nur \(minutes) Min. bis \(line)."
        }
    }
}

public struct ServiceAlert: Codable, Hashable, Sendable {
    let headerText: String
    let descriptionText: String

    public var title: String { headerText.isEmpty ? "Störungsmeldung" : headerText }
    public var details: String? {
        descriptionText.isEmpty || descriptionText == headerText ? nil : descriptionText
    }
}

public extension Itinerary {
    var problems: [JourneyProblem] {
        var problems = transitLegs.filter(\.isCancelled).map { JourneyProblem.cancelled(line: $0.shortLineName) }

        var previous: Leg?
        var walkSeconds = 0
        for leg in legs {
            if leg.isOwnWay {
                walkSeconds += leg.duration
                continue
            }
            // Ohne Echtzeitdaten hat sich gegenüber der Planung nichts geändert.
            if let previous, previous.realTime || leg.realTime, !previous.isCancelled, !leg.isCancelled {
                let gap = Int(leg.startTime.timeIntervalSince(previous.endTime))
                if gap < 0 {
                    problems.append(.missedConnection(line: leg.shortLineName, station: leg.from.name))
                } else if gap < walkSeconds {
                    problems.append(.tightConnection(
                        line: leg.shortLineName, station: leg.from.name, minutes: gap / 60))
                }
            }
            previous = leg
            walkSeconds = 0
        }
        return problems
    }

    /// Störungsmeldungen aller Züge und Halte, ohne Wiederholungen.
    var alerts: [ServiceAlert] {
        var seen = Set<ServiceAlert>()
        return transitLegs
            .flatMap { ($0.alerts ?? []) + ($0.from.alerts ?? []) + ($0.to.alerts ?? []) }
            .filter { seen.insert($0).inserted }
    }

    /// Verspätung bei Abfahrt und Ankunft in Minuten; `nil` ohne Echtzeitdaten.
    var departureDelay: Int? { transitLegs.first.flatMap { $0.realTime ? $0.departureDelayMinutes : nil } }
    var arrivalDelay: Int? { transitLegs.last.flatMap { $0.realTime ? $0.arrivalDelayMinutes : nil } }

    /// Echtzeitdaten gibt es erst kurz vor der Fahrt und danach nicht mehr.
    func isWorthRefreshing(at now: Date = .now) -> Bool {
        reference != nil && !isWalkOnly
            && startTime.timeIntervalSince(now) < 3 * 3600
            && now.timeIntervalSince(endTime) < 15 * 60
    }
}

public extension Place {
    /// Zeit an einem Zwischenhalt: Abfahrt, am Endpunkt einer Linie Ankunft.
    var expectedTime: Date? { departure ?? arrival }
    var plannedTime: Date? { departure == nil ? scheduledArrival : scheduledDeparture }

    /// Gleis, wie es am Bahnsteig steht.
    var displayTrack: String? { signposted(track ?? scheduledTrack) }

    /// Ursprüngliches Gleis, falls es gewechselt hat.
    var formerTrack: String? {
        guard let planned = signposted(scheduledTrack), let now = signposted(track), planned != now else { return nil }
        // Plan "88", Echtzeit "8": dasselbe Gleis in zwei Schreibweisen, kein Wechsel.
        if planned == "8" + now || planned == "9" + now { return nil }
        return planned
    }

    private func signposted(_ track: String?) -> String? {
        // Manche Datensätze stellen "Gl.", "Gleis" oder "G" voran.
        let text = (track ?? "")
            .replacingOccurrences(
                of: #"^(Gleis|Gl|G)\.?\s*(?=\d)"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return nil }

        // In Ostwestfalen-Lippe (Gemeindeschlüssel 057…) stehen Gleise als
        // 91–99 in den Daten, vor Ort als 1–9. 71–79 (Bus) und 81–89
        // (Stadtbahn) sind interne Kennungen; ob die zweite Ziffer dem Schild
        // entspricht, ist nicht belegt, deshalb lieber keine Angabe. Andere
        // Regionen liefern echte Nummern.
        if stopId?.contains("de:057") == true, text.count == 2, text.last != "0" {
            switch text.first {
            case "9": return String(text.suffix(1))
            case "7", "8": return nil
            default: break
            }
        }
        return text
    }
}

public extension TransitClient {
    /// Holt die aktuellen Zeiten für genau diese Verbindung.
    func refresh(_ itinerary: Itinerary) async throws -> Itinerary {
        guard let reference = itinerary.reference else { return itinerary }
        let fresh: Itinerary = try await get("v6/refresh-itinerary", [
            ("itineraryId", reference),
            ("detailedLegs", "false"),
            ("language", "de"),
        ])
        return try await addingLiveICs(to: fresh)
    }
}
