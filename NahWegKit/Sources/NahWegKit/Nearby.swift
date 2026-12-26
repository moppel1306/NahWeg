import Foundation

/// Was sich an einem Kartenpunkt als Start oder Ziel anbietet.
public struct NearbyPlaces: Sendable {
    public struct Stop: Identifiable, Sendable {
        public let location: Location
        public let meters: Int
        public var id: String { location.id }
    }

    /// Der Punkt selbst, benannt nach der nächsten Adresse.
    public let point: Location
    /// Nächste zuerst
    public let stops: [Stop]
}

public extension Location {
    internal static let unnamedPoint = "Punkt auf der Karte"

    /// Kartenpunkt; ohne Adresse in der Nähe mit allgemeinem Namen.
    static func mapPoint(lat: Double, lon: Double, address: Location? = nil) -> Location {
        let point = coordinate(lat: lat, lon: lon)
        let nearby = address.flatMap { distanceInMeters(lat, lon, $0.lat, $0.lon) < 150 ? $0 : nil }
        return Location(
            type: "PLACE", placeID: "", name: nearby?.title ?? unnamedPoint,
            lat: point.lat, lon: point.lon,
            street: nil, houseNumber: nil, country: nearby?.country, areas: nearby?.areas)
    }
}

public extension TransitClient {
    func nearbyPlaces(lat: Double, lon: Double) async throws -> NearbyPlaces {
        let center = Location.coordinate(lat: lat, lon: lon)
        async let addresses = reverseGeocode(center, type: "ADDRESS", limit: 1)
        async let candidates = reverseGeocode(center, type: "STOP", limit: 10)

        var seen = Set<String>()
        let usable = try await candidates
            .map { NearbyPlaces.Stop(location: $0, meters: Int(distanceInMeters(lat, lon, $0.lat, $0.lon))) }
            .filter { $0.location.isServedByLocalTransport && $0.meters <= 1500 }
            .sorted { $0.meters < $1.meters }
            .filter { seen.insert($0.location.title).inserted }
        return NearbyPlaces(
            point: .mapPoint(lat: lat, lon: lon, address: try await addresses.first),
            stops: Array(usable.prefix(3)))
    }

    private func reverseGeocode(_ center: Location, type: String, limit: Int) async throws -> [Location] {
        try await get("v1/reverse-geocode", [
            ("place", center.queryValue),
            ("type", type),
            ("numResults", String(limit)),
            ("language", "de"),
        ])
    }
}

private extension Location {
    var isServedByLocalTransport: Bool {
        guard let modes else { return true }
        return !Set(modes).isDisjoint(with: TicketRules.allowedModes)
    }
}
