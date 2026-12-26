import Foundation

public enum JourneySort: String, CaseIterable, Sendable {
    /// `time`: früheste Ankunft, bei der Suche nach Ankunftszeit späteste Abfahrt
    case fastest, time, fewestTransfers

    public func label(arriveBy: Bool) -> String {
        switch self {
        case .fastest: "Schnellste"
        case .time: arriveBy ? "Spät los" : "Früh da"
        case .fewestTransfers: "Umstiege"
        }
    }
}

public extension Array where Element == Itinerary {
    func ranked(by order: JourneySort, arriveBy: Bool = false) -> [Itinerary] {
        sorted { a, b in
            switch order {
            case .fastest:
                (a.duration, a.transfers, a.endTime) < (b.duration, b.transfers, b.endTime)
            case .time where arriveBy:
                (b.startTime, a.duration, a.transfers) < (a.startTime, b.duration, b.transfers)
            case .time:
                (a.endTime, a.duration, a.transfers) < (b.endTime, b.duration, b.transfers)
            case .fewestTransfers:
                (a.transfers, a.duration, a.endTime) < (b.transfers, b.duration, b.endTime)
            }
        }
    }

    func removingDuplicates() -> [Itinerary] {
        var seen = Set<String>()
        return filter { seen.insert($0.id).inserted }
    }
}
