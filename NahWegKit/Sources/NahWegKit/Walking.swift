import Foundation

/// Fuß- oder Radweg innerhalb einer Verbindung, aufbereitet für die Anzeige.
public enum Walk: Hashable, Sendable {
    /// Umstieg am selben Bahnhof; dafür ist eine Kartennavigation nutzlos.
    case transfer(at: String)
    case toStop(Place)
    case bikeToStop(Place)
    case toDestination(Place)

    public var title: String {
        switch self {
        case .transfer(let station): "Umstieg in \(station)"
        case .toStop(let stop): "Zu Fuß zu \(stop.name)"
        case .bikeToStop(let stop): "Mit dem Rad zu \(stop.name)"
        case .toDestination: "Zu Fuß zum Ziel"
        }
    }

    /// Ziel für die Navigation, falls sie sinnvoll ist.
    public var navigationTarget: Place? {
        switch self {
        case .transfer: nil
        case .toStop(let place), .bikeToStop(let place), .toDestination(let place): place
        }
    }

    /// Öffnet in Apple Karten den Weg vom aktuellen Standort dorthin.
    public var directionsURL: URL? {
        if case .bikeToStop(let place) = self { return place.cyclingDirectionsURL }
        return navigationTarget?.walkingDirectionsURL
    }

    public var isByBike: Bool {
        if case .bikeToStop = self { true } else { false }
    }
}

public extension Itinerary {
    func walk(at index: Int) -> Walk {
        let leg = legs[index]
        if leg.mode == .bike { return .bikeToStop(leg.to) }
        if index == legs.count - 1 { return .toDestination(leg.to) }
        let isSameStation = leg.from.name == leg.to.name || leg.from.meters(to: leg.to) < 100
        return index > 0 && isSameStation ? .transfer(at: leg.to.name) : .toStop(leg.to)
    }

    /// Einstiegshaltestelle, wenn die Verbindung direkt dort beginnt und
    /// deshalb keinen eigenen Fußweg enthält.
    var firstStopWithoutWalk: Place? {
        legs.first.flatMap { $0.isOwnWay ? nil : $0.from }
    }
}

public extension Place {
    /// Öffnet in Apple Karten den Fußweg vom aktuellen Standort hierher.
    var walkingDirectionsURL: URL {
        URL(string: "https://maps.apple.com/?daddr=\(lat),\(lon)&dirflg=w")!
    }

    var cyclingDirectionsURL: URL {
        URL(string: "https://maps.apple.com/directions?destination=\(lat),\(lon)&mode=cycling")!
    }

    internal func meters(to other: Place) -> Double {
        distanceInMeters(lat, lon, other.lat, other.lon)
    }
}
