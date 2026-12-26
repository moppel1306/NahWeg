import Foundation

public extension Itinerary {
    /// Längste Wartezeit an einem Umstieg, die noch angezeigt wird.
    static let maximumWait: TimeInterval = 60 * 60

    /// Längste Wartezeit an einem Umstieg, ohne den Fußweg zum Anschluss.
    var longestWait: TimeInterval {
        var longest: TimeInterval = 0
        var arrival: Date?
        var walk = 0
        for leg in legs {
            if leg.isWalk {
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
