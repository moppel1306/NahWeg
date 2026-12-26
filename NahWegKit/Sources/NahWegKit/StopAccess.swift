import Foundation

/// Wie weit der Weg zwischen Start oder Ziel und einer Haltestelle höchstens sein darf.
public struct StopRadius: Codable, Hashable, Sendable {
    /// Länge des Wegs, nicht Luftlinie. 0 heißt: nur die gewählte Haltestelle.
    public let meters: Int

    public init(meters: Int) { self.meters = meters }
}

/// Einstellung: wie man vom Start zur ersten oder von der letzten Haltestelle
/// zum Ziel kommt.
/// Der Umkreis wird für Fußweg und Rad getrennt gemerkt.
public struct StopAccess: Codable, Hashable, Sendable {
    public var byBike: Bool
    private var walkRadius: StopRadius
    private var bikeRadius: StopRadius

    public init(
        byBike: Bool = false, walkRadius: StopRadius = StopRadius(meters: 1000),
        bikeRadius: StopRadius = StopRadius(meters: 3000)
    ) {
        self.byBike = byBike
        self.walkRadius = walkRadius
        self.bikeRadius = bikeRadius
    }

    public var radius: StopRadius {
        get { byBike ? bikeRadius : walkRadius }
        set { if byBike { bikeRadius = newValue } else { walkRadius = newValue } }
    }

    public var choices: [StopRadius] {
        (byBike ? [1000, 2000, 3000, 5000, 10000] : [0, 500, 1000, 2000, 3000, 5000]).map(StopRadius.init)
    }

    var mode: Mode { byBike ? .bike : .walk }

    /// Der Fahrplandienst begrenzt den Weg nach Zeit, hier in Sekunden: zu Fuß
    /// mit gut 4 km/h, mit dem Rad mit gut 14 km/h.
    /// An einer Adresse geht es nie ohne Weg, dort gelten mindestens 500 m.
    func maximumDuration(at place: Location) -> Int {
        let meters = place.isStop ? radius.meters : max(radius.meters, 500)
        return byBike ? meters / 4 : meters * 9 / 10
    }
}

/// Weg zwischen Start oder Ziel und einer Haltestelle innerhalb einer Verbindung.
public struct StopWay: Hashable, Sendable {
    public let stop: String
    public let seconds: Int
    public let byBike: Bool

    init?(_ legs: some Collection<Leg>, stop: String?) {
        let seconds = legs.reduce(0) { $0 + $1.duration }
        guard let stop, seconds >= 60 else { return nil }
        self.stop = stop
        self.seconds = seconds
        byBike = legs.contains { $0.mode == .bike }
    }
}

public extension Itinerary {
    /// `nil`, wenn man direkt am Start einsteigt.
    var wayToFirstStop: StopWay? {
        StopWay(legs.prefix { $0.isOwnWay }, stop: transitLegs.first?.from.name)
    }

    /// `nil`, wenn man direkt am Ziel aussteigt.
    var wayFromLastStop: StopWay? {
        StopWay(legs.reversed().prefix { $0.isOwnWay }, stop: transitLegs.last?.to.name)
    }
}
