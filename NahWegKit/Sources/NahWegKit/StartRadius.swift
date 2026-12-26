import Foundation

/// Einstellung: wie weit man vom Start aus zur ersten Haltestelle laufen würde.
public struct StartRadius: Codable, Hashable, Sendable {
    /// Länge des Fußwegs, nicht Luftlinie. 0 heißt: nur die gewählte Haltestelle.
    public let meters: Int

    public init(meters: Int) { self.meters = meters }

    public static let standard = StartRadius(meters: 1000)
    public static let choices = [0, 500, 1000, 2000, 3000, 5000].map(StartRadius.init)

    /// Der Fahrplandienst begrenzt den Fußweg nach Zeit und rechnet mit gut 4 km/h.
    /// Von einer Adresse aus geht es nie ohne Fußweg, dort gelten mindestens 500 m.
    func maximumWalk(from start: Location) -> Int {
        (start.isStop ? meters : max(meters, 500)) * 9 / 10
    }
}

public extension Itinerary {
    /// Erste Haltestelle und Dauer des Fußwegs dorthin, falls man nicht direkt am Start einsteigt.
    var walkToFirstStop: (stop: String, seconds: Int)? {
        guard let first = transitLegs.first else { return nil }
        let seconds = legs.prefix { $0.isWalk }.reduce(0) { $0 + $1.duration }
        return seconds >= 60 ? (first.from.name, seconds) : nil
    }
}
