import Foundation

/// Einstellung: wie lange man an einem Umstieg höchstens warten möchte.
public struct WaitLimit: Codable, Hashable, Sendable {
    /// `nil` heißt unbegrenzt.
    public let minutes: Int?

    public init(minutes: Int?) { self.minutes = minutes }

    public static let standard = WaitLimit(minutes: 60)
    public static let choices = [15, 30, 45, 60, 90, 120, nil].map(WaitLimit.init)

    public func allows(_ itinerary: Itinerary) -> Bool {
        minutes.map { itinerary.longestWait <= Double($0) * 60 } ?? true
    }
}

public extension Itinerary {
    /// Längste Wartezeit an einem Umstieg, ohne den Fußweg zum Anschluss.
    var longestWait: TimeInterval {
        var longest: TimeInterval = 0
        var arrival: Date?
        var walk = 0
        for leg in legs {
            if leg.isOwnWay {
                walk += leg.duration
            } else {
                if let arrival {
                    longest = max(longest, leg.startTime.timeIntervalSince(arrival) - Double(walk))
                }
                arrival = leg.endTime
                walk = 0
            }
        }
        return longest
    }
}
