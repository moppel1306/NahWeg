import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum TravelTime: Hashable, Sendable {
    case departure(Date)
    case arrival(Date)
}

public struct JourneyPage: Sendable {
    public let itineraries: [Itinerary]
    /// Für spätere Abfahrten bzw. frühere Ankünfte; `nil`, wenn es nichts mehr gibt.
    public let cursor: String?
}

public enum TransitError: Error, Equatable, LocalizedError {
    case offline
    case rateLimited
    case server(status: Int)
    case unreadableResponse

    public var errorDescription: String? {
        switch self {
        case .offline: "Keine Verbindung zum Fahrplandienst. Prüfe deine Internetverbindung."
        case .rateLimited: "Der Fahrplandienst ist gerade ausgelastet. Versuche es in einer Minute erneut."
        case .server(let status): "Der Fahrplandienst meldet einen Fehler (\(status)). Versuche es später erneut."
        case .unreadableResponse: "Die Antwort des Fahrplandienstes war nicht lesbar."
        }
    }
}

/// Zugriff auf Transitous (MOTIS-Schnittstelle).
public struct TransitClient: Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    private let baseURL: URL
    private let userAgent: String
    private let transport: Transport

    /// - Parameter userAgent: Transitous verlangt Name, Version und Kontakt der App.
    public init(
        userAgent: String,
        baseURL: URL = URL(string: "https://api.transitous.org/api")!,
        transport: @escaping Transport = TransitClient.urlSession
    ) {
        self.userAgent = userAgent
        self.baseURL = baseURL
        self.transport = transport
    }

    public func searchLocations(_ text: String) async throws -> [Location] {
        let matches: [Location] = try await get("v1/geocode", [
            ("text", text),
            ("language", "de"),
            ("place", "51.2,10.4"), // Mitte Deutschlands
        ])
        // `country` fehlt bei manchen Haltestellen; dann entscheidet die Lage.
        // Dieselbe Adresse kommt oft mehrfach (je Hauseingang); für den Nutzer ist das ein Treffer.
        var seen = Set<[String?]>()
        return matches.filter {
            let inGermany = $0.country.map { $0.uppercased() == "DE" }
                ?? GermanyBorder.contains(lat: $0.lat, lon: $0.lon)
            return inGermany && seen.insert([$0.type, $0.title, $0.subtitle]).inserted
        }
    }

    /// Verbindungen, die vollständig mit dem Deutschlandticket fahrbar sind.
    public func journeys(
        from: Location, to: Location, time: TravelTime, cursor: String? = nil
    ) async throws -> JourneyPage {
        let date: Date
        let arriveBy: Bool
        switch time {
        case .departure(let d): (date, arriveBy) = (d, false)
        case .arrival(let d): (date, arriveBy) = (d, true)
        }

        var query = [
            ("fromPlace", from.queryValue),
            ("toPlace", to.queryValue),
            ("time", ISO8601DateFormatter().string(from: date)),
            ("arriveBy", String(arriveBy)),
            ("transitModes", TicketRules.allowedModes.map(\.rawValue).joined(separator: ",")),
            ("numItineraries", "8"),
            ("searchWindow", "7200"),
            ("detailedLegs", "false"),
            ("language", "de"),
        ]
        if let cursor { query.append(("pageCursor", cursor)) }

        let response: PlanResponse = try await get("v6/plan", query)
        // Reine Fußwege kommen auf jeder Seite wieder, daher nur beim ersten Abruf.
        let direct = cursor == nil ? (response.direct ?? []) : []
        let usable = (response.itineraries + direct).filter { itinerary in
            TicketRules.isCovered(itinerary)
                && !itinerary.legs.contains(where: \.isCancelled)
                && (!arriveBy || itinerary.endTime <= date)
        }
        let next = arriveBy ? response.previousPageCursor : response.nextPageCursor
        return JourneyPage(
            itineraries: usable.removingDuplicates(),
            cursor: next.flatMap { $0.isEmpty ? nil : $0 }
        )
    }

    private func get<T: Decodable>(_ path: String, _ query: [(String, String)]) async throws -> T {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        // URLComponents lässt "+" stehen, Server lesen es als Leerzeichen.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")

        var request = URLRequest(url: components.url!, timeoutInterval: 30)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let status: Int
        do {
            (data, status) = try await transport(request)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw TransitError.offline
        }

        switch status {
        case 200: break
        case 429: throw TransitError.rateLimited
        default: throw TransitError.server(status: status)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw TransitError.unreadableResponse
        }
    }

    public static let urlSession: Transport = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
