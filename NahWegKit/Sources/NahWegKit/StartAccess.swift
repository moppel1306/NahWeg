import Foundation

/// Wie weit man bis zur ersten Haltestelle höchstens unterwegs sein möchte.
public struct StartRadius: Codable, Hashable, Sendable {
    /// Länge des Wegs, nicht Luftlinie. 0 heißt: nur die gewählte Haltestelle.
    public let meters: Int

    public init(meters: Int) { self.meters = meters }
}

/// Einstellung: wie man vom Start zur ersten Haltestelle kommt.
/// Der Umkreis wird für Fußweg und Rad getrennt gemerkt.
public struct StartAccess: Codable, Hashable, Sendable {
    public var byBike: Bool
    private var walkRadius: StartRadius
    private var bikeRadius: StartRadius

    public init(
        byBike: Bool = false, walkRadius: StartRadius = StartRadius(meters: 1000),
        bikeRadius: StartRadius = StartRadius(meters: 3000)
    ) {
        self.byBike = byBike
        self.walkRadius = walkRadius
        self.bikeRadius = bikeRadius
    }

    public var radius: StartRadius {
        get { byBike ? bikeRadius : walkRadius }
        set { if byBike { bikeRadius = newValue } else { walkRadius = newValue } }
    }

    public var choices: [StartRadius] {
        (byBike ? [1000, 2000, 3000, 5000, 10000] : [0, 500, 1000, 2000, 3000, 5000]).map(StartRadius.init)
    }

    var mode: Mode { byBike ? .bike : .walk }

    /// Der Fahrplandienst begrenzt den Weg nach Zeit, hier in Sekunden: zu Fuß
    /// mit gut 4 km/h, mit dem Rad mit gut 14 km/h.
    /// Von einer Adresse aus geht es nie ohne Weg, dort gelten mindestens 500 m.
    func maximumDuration(from start: Location) -> Int {
        let meters = start.isStop ? radius.meters : max(radius.meters, 500)
        return byBike ? meters / 4 : meters * 9 / 10
    }
}

public extension Itinerary {
    /// Weg zur ersten Haltestelle, falls man nicht direkt am Start einsteigt.
    var wayToFirstStop: (stop: String, seconds: Int, byBike: Bool)? {
        guard let first = transitLegs.first else { return nil }
        let way = legs.prefix { $0.isOwnWay }
        let seconds = way.reduce(0) { $0 + $1.duration }
        return seconds >= 60 ? (first.from.name, seconds, way.contains { $0.mode == .bike }) : nil
    }
}
