import Foundation

/// Start oder Ziel einer Suche.
public enum Endpoint: Codable, Hashable, Sendable {
    case place(Location)
    /// Wird erst bei der Suche bestimmt, damit er dann aktuell ist.
    case currentPosition

    public var title: String {
        switch self {
        case .place(let location): location.title
        case .currentPosition: "Aktueller Standort"
        }
    }

    /// Vergleicht auch Name und Lage, denn die ID einer Haltestelle
    /// kann sich mit jedem Fahrplandatensatz ändern.
    func isSamePlace(as other: Endpoint) -> Bool {
        switch (self, other) {
        case (.currentPosition, .currentPosition): true
        case (.place(let a), .place(let b)):
            a.queryValue == b.queryValue
                || a.title == b.title && distanceInMeters(a.lat, a.lon, b.lat, b.lon) < 200
        default: false
        }
    }
}

func distanceInMeters(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
    let metersPerDegree = 111_200.0
    return hypot((lat1 - lat2) * metersPerDegree, (lon1 - lon2) * metersPerDegree * cos(lat1 * .pi / 180))
}
