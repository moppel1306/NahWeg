import Foundation

/// Fußweg innerhalb einer Verbindung, aufbereitet für die Anzeige.
public enum Walk: Hashable, Sendable {
    /// Umstieg am selben Bahnhof; dafür ist eine Kartennavigation nutzlos.
    case transfer(at: String)
    case toStop(Place)
    case toDestination(Place)

    public var title: String {
        switch self {
        case .transfer(let station): "Umstieg in \(station)"
        case .toStop(let stop): "Zu Fuß zu \(stop.name)"
        case .toDestination: "Zu Fuß zum Ziel"
        }
    }

    /// Ziel für die Navigation, falls sie sinnvoll ist.
    public var navigationTarget: Place? {
        switch self {
        case .transfer: nil
        case .toStop(let place), .toDestination(let place): place
        }
    }
}

public extension Itinerary {
    func walk(at index: Int) -> Walk {
        let leg = legs[index]
        if index == legs.count - 1 { return .toDestination(leg.to) }
        let isSameStation = leg.from.name == leg.to.name || leg.from.meters(to: leg.to) < 100
        return index > 0 && isSameStation ? .transfer(at: leg.to.name) : .toStop(leg.to)
    }

    /// Einstiegshaltestelle, wenn die Verbindung direkt dort beginnt und
    /// deshalb keinen eigenen Fußweg enthält.
    var firstStopWithoutWalk: Place? {
        legs.first.flatMap { $0.isWalk ? nil : $0.from }
    }
}

public extension Place {
    /// Öffnet in Apple Karten den Fußweg vom aktuellen Standort hierher.
    var walkingDirectionsURL: URL {
        URL(string: "https://maps.apple.com/?daddr=\(lat),\(lon)&dirflg=w")!
    }

    internal func meters(to other: Place) -> Double {
        let metersPerDegree = 111_200.0
        return hypot(
            (lat - other.lat) * metersPerDegree,
            (lon - other.lon) * metersPerDegree * cos(lat * .pi / 180))
    }
}
