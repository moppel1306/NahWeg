import Foundation

/// Verkehrsmittel, wie MOTIS sie benennt. Ein String-Wrapper statt eines Enums,
/// damit neue Werte der Schnittstelle das Einlesen nicht scheitern lassen.
public struct Mode: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let walk = Mode(rawValue: "WALK")
    public static let bike = Mode(rawValue: "BIKE")
    public static let regionalRail = Mode(rawValue: "REGIONAL_RAIL")
    public static let regionalFastRail = Mode(rawValue: "REGIONAL_FAST_RAIL")
    public static let suburban = Mode(rawValue: "SUBURBAN")
    public static let subway = Mode(rawValue: "SUBWAY")
    public static let tram = Mode(rawValue: "TRAM")
    public static let bus = Mode(rawValue: "BUS")
    public static let ferry = Mode(rawValue: "FERRY")
    public static let funicular = Mode(rawValue: "FUNICULAR")
    public static let highspeedRail = Mode(rawValue: "HIGHSPEED_RAIL")
    public static let longDistance = Mode(rawValue: "LONG_DISTANCE")
    public static let nightRail = Mode(rawValue: "NIGHT_RAIL")
    public static let coach = Mode(rawValue: "COACH")
}

/// Treffer der Ortssuche.
public struct Location: Codable, Hashable, Identifiable, Sendable {
    public struct Area: Codable, Hashable, Sendable {
        public let name: String
        public let isDefault: Bool?
        enum CodingKeys: String, CodingKey { case name, isDefault = "default" }
    }

    public let type: String
    /// Kennung der Schnittstelle; bei Adressen leer.
    let placeID: String
    public let name: String
    public let lat: Double
    public let lon: Double
    public let street: String?
    public let houseNumber: String?
    public let country: String?
    public let areas: [Area]?
    /// Nur bei Haltestellen: was dort fährt
    var modes: [Mode]?

    enum CodingKeys: String, CodingKey {
        case type, placeID = "id", name, lat, lon, street, houseNumber, country, areas, modes
    }

    /// Punkt ohne Namen, etwa der aktuelle Standort. Auf rund zehn Meter
    /// gerundet: genauer muss der Fahrplandienst ihn nicht kennen.
    public static func coordinate(lat: Double, lon: Double) -> Location {
        func rounded(_ value: Double) -> Double { (value * 10_000).rounded() / 10_000 }
        return Location(
            type: "COORDINATE", placeID: "", name: "", lat: rounded(lat), lon: rounded(lon),
            street: nil, houseNumber: nil, country: nil, areas: nil)
    }

    /// Dieselbe Stelle, aber per Koordinate statt per Haltestellen-ID gesucht.
    var asPoint: Location {
        Location(
            type: "PLACE", placeID: "", name: name, lat: lat, lon: lon,
            street: street, houseNumber: houseNumber, country: country, areas: areas)
    }

    public var id: String { "\(type)|\(placeID)|\(lat),\(lon)" }

    public var isStop: Bool { type == "STOP" }

    /// Haltestellen werden per ID gesucht, Adressen und Orte per Koordinate.
    public var queryValue: String { isStop ? placeID : "\(lat),\(lon)" }

    public var title: String {
        guard type == "ADDRESS", let street, !street.isEmpty else { return name }
        return [street, houseNumber].compactMap { $0 }.joined(separator: " ")
    }

    public var subtitle: String? {
        let area = areas?.first { $0.isDefault == true }?.name
        return area == title ? nil : area
    }
}

public struct Place: Codable, Hashable, Sendable {
    public let name: String
    public let lat: Double
    public let lon: Double
    public let track: String?
    public let scheduledTrack: String?
    let stopId: String?
    public let arrival: Date?
    public let departure: Date?
    let scheduledArrival: Date?
    let scheduledDeparture: Date?
    public let cancelled: Bool?
    let alerts: [ServiceAlert]?
}

public struct Leg: Codable, Hashable, Sendable {
    public let mode: Mode
    public let from: Place
    public let to: Place
    /// Sekunden
    public let duration: Int
    public let startTime: Date
    public let endTime: Date
    public let scheduledStartTime: Date
    public let scheduledEndTime: Date
    public let realTime: Bool
    public let cancelled: Bool?
    public let headsign: String?
    public let displayName: String?
    public let routeShortName: String?
    public let tripShortName: String?
    public let agencyName: String?
    public let intermediateStops: [Place]?
    let alerts: [ServiceAlert]?

    /// Zu Fuß oder mit dem Rad, also ohne Bus und Bahn
    public var isOwnWay: Bool { mode == .walk || mode == .bike }

    /// IC auf einem Abschnitt, der für Nahverkehrstickets freigegeben ist.
    /// Die Fahrplandaten führen ihn dort zusätzlich als Regionalzug, mit eigenem
    /// Betreibernamen und um 50000 erhöhter Zugnummer ("IC56 (52432)" für IC 2432).
    /// Endet eine Freigabe, verschwindet mit dem Fahrplanwechsel auch dieser Eintrag.
    var isReleasedIC: Bool {
        mode == .regionalRail && agencyName == "DB Fernverkehr (Codesharing)"
            && [displayName, routeShortName].contains { $0?.hasPrefix("IC") == true && $0?.hasPrefix("ICE") == false }
    }

    public var lineName: String {
        // So steht der Zug auf der Anzeige am Bahnhof.
        if isReleasedIC, let number = tripShortName.flatMap({ Int($0) }), (50_001..<60_000).contains(number) {
            return "IC \(number - 50_000)"
        }
        return [displayName, routeShortName, tripShortName]
            .compactMap { $0 }
            .first { !$0.isEmpty } ?? "Linie"
    }

    /// "RE1 (4307)" -> "RE1", für die kompakte Übersicht
    public var shortLineName: String {
        lineName.replacingOccurrences(of: #"\s*\(\d+\)$"#, with: "", options: .regularExpression)
    }

    public var isCancelled: Bool {
        cancelled == true || from.cancelled == true || to.cancelled == true
    }

    public var departureDelayMinutes: Int {
        Int((startTime.timeIntervalSince(scheduledStartTime) / 60).rounded())
    }

    public var arrivalDelayMinutes: Int {
        Int((endTime.timeIntervalSince(scheduledEndTime) / 60).rounded())
    }
}

public struct Itinerary: Codable, Hashable, Identifiable, Sendable {
    /// Sekunden
    public let duration: Int
    public let startTime: Date
    public let endTime: Date
    public let transfers: Int
    public let legs: [Leg]
    /// Kennung der Schnittstelle, um genau diese Verbindung zu aktualisieren
    let reference: String?

    enum CodingKeys: String, CodingKey {
        case duration, startTime, endTime, transfers, legs, reference = "id"
    }

    /// Aus den Planzeiten gebildet, damit sie bei Verspätungen gleich bleibt.
    public var id: String {
        if isWalkOnly { return "\(startTime.timeIntervalSince1970)|\(endTime.timeIntervalSince1970)" }
        return transitLegs
            .map { "\($0.lineName)@\($0.scheduledStartTime.timeIntervalSince1970),\($0.from.name),\($0.to.name)" }
            .joined(separator: "|")
    }

    public var transitLegs: [Leg] { legs.filter { !$0.isOwnWay } }
    public var isWalkOnly: Bool { transitLegs.isEmpty }
}

struct PlanResponse: Decodable {
    let itineraries: [Itinerary]
    let direct: [Itinerary]?
    let previousPageCursor: String?
    let nextPageCursor: String?
}
