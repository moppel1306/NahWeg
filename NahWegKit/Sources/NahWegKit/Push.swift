import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Auftrag an den Push-Server, eine Verbindung zu überwachen.
public struct PushRegistration: Codable, Sendable {
    public var deviceToken: String
    /// Direkt aus Xcode installierte Apps nutzen Apples Testumgebung.
    public var sandbox: Bool
    public var journey: TrackedJourney

    public init(deviceToken: String, sandbox: Bool, journey: TrackedJourney) {
        self.deviceToken = deviceToken
        self.sandbox = sandbox
        self.journey = journey
    }

    public func isValid(at now: Date = .now) -> Bool {
        let itinerary = journey.itinerary
        return (64...200).contains(deviceToken.count)
            && deviceToken.allSatisfy { $0.isASCII && $0.isHexDigit }
            && (0...120).contains(journey.leadMinutes)
            && (1...40).contains(itinerary.legs.count)
            && !itinerary.isWalkOnly
            && itinerary.reference.map { $0.count < 8000 } == true
            && !journey.isOver(at: now)
            && itinerary.endTime.timeIntervalSince(now) < 60 * 86_400
    }

    public static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// Meldet Verbindungen beim Push-Server an und ab.
public struct PushServerClient: Sendable {
    private let baseURL: URL
    private let transport: TransitClient.Transport

    public init(baseURL: URL, transport: @escaping TransitClient.Transport = TransitClient.urlSession) {
        self.baseURL = baseURL
        self.transport = transport
    }

    /// - Parameter id: zufällige Kennung dieser Installation; nur wer sie kennt, kann den Auftrag ändern.
    public func register(_ registration: PushRegistration, id: UUID) async throws {
        try await send("PUT", id: id, body: PushRegistration.encoder.encode(registration))
    }

    public func unregister(id: UUID) async throws {
        try await send("DELETE", id: id, body: nil)
    }

    /// Prüft die Adresse. Liefert, ob der Server schon über Apple verschicken kann.
    public func check() async throws -> Bool {
        let request = URLRequest(url: baseURL.appendingPathComponent("health"), timeoutInterval: 15)
        let (data, status) = try await transport(request)
        guard status == 200 else { throw TransitError.server(status: status) }
        let text = String(decoding: data, as: UTF8.self)
        guard text.hasPrefix("ok") else { throw TransitError.unreadableResponse }
        return text == "ok"
    }

    /// Ergänzt "https://" und lehnt unverschlüsselte Adressen ab.
    public static func address(from text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), url.scheme?.lowercased() == "https", url.host?.contains(".") == true
        else { return nil }
        return url
    }

    private func send(_ method: String, id: UUID, body: Data?) async throws {
        var request = URLRequest(
            url: baseURL.appendingPathComponent("v1/journeys/\(id.uuidString)"), timeoutInterval: 20)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (_, status) = try await transport(request)
        guard (200..<300).contains(status) else { throw TransitError.server(status: status) }
    }
}
