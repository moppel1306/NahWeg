import Crypto
import Foundation
import Hummingbird
import Logging
import NahWegKit
import ServiceLifecycle

@main
struct Server {
    static func main() async throws {
        let environment = ProcessInfo.processInfo.environment
        let logger = Logger(label: "nahweg")

        let apple = try appleSender(environment)
        if apple == nil {
            logger.warning("Kein Apple-Schlüssel eingerichtet, Mitteilungen landen nur im Protokoll.")
        }

        let watcher = JourneyWatcher(
            file: URL(fileURLWithPath: environment["DATA_DIR"] ?? "data").appendingPathComponent("auftraege.json"),
            transit: TransitClient(userAgent: "NahWeg-Server/0.1 (+https://github.com/moppel1306/NahWeg)"),
            sender: apple ?? LogSender(logger: logger),
            limit: environment["MAX_JOURNEYS"].flatMap(Int.init) ?? 100,
            logger: logger)

        var app = Application(
            router: makeRouter(watcher, pushEnabled: apple != nil),
            configuration: .init(
                address: .hostname("0.0.0.0", port: environment["PORT"].flatMap(Int.init) ?? 8080)),
            logger: logger)
        if let apple { app.addServices(apple.production, apple.sandbox) }
        app.addServices(WatchLoop(watcher: watcher))
        try await app.runService()
    }

    /// `nil`, solange kein Schlüssel hinterlegt ist. Unvollständige Angaben sind ein Fehler.
    static func appleSender(_ environment: [String: String]) throws -> AppleSender? {
        func value(_ name: String) -> String? { environment[name].flatMap { $0.isEmpty ? nil : $0 } }

        guard let keyID = value("APNS_KEY_ID") else { return nil }
        guard let teamID = value("APNS_TEAM_ID"), let keyFile = value("APNS_KEY_FILE") else {
            throw ConfigurationError(description: "Zu APNS_KEY_ID fehlen APNS_TEAM_ID oder APNS_KEY_FILE.")
        }
        return AppleSender(
            key: try .init(pemRepresentation: String(contentsOfFile: keyFile, encoding: .utf8)),
            keyID: keyID, teamID: teamID,
            topic: value("APNS_TOPIC") ?? "io.github.moppel1306.NahWeg")
    }

    struct ConfigurationError: Error, CustomStringConvertible {
        let description: String
    }
}

func makeRouter(_ watcher: JourneyWatcher, pushEnabled: Bool) -> Router<BasicRequestContext> {
    let router = Router()

    router.get("health") { _, _ in
        pushEnabled ? "ok" : "ok, ohne Apple-Schlüssel"
    }

    router.put("v1/journeys/:id") { request, context -> HTTPResponse.Status in
        let id = try context.parameters.require("id", as: UUID.self)
        let body = try await request.body.collect(upTo: 512 * 1024)
        guard let registration = try? PushRegistration.decoder.decode(
            PushRegistration.self, from: Data(body.readableBytesView))
        else { throw HTTPError(.badRequest) }
        do {
            try await watcher.register(registration, id: id)
        } catch JourneyWatcher.RegistrationError.invalid {
            throw HTTPError(.badRequest)
        } catch JourneyWatcher.RegistrationError.full {
            throw HTTPError(.serviceUnavailable)
        }
        return .noContent
    }

    router.delete("v1/journeys/:id") { _, context -> HTTPResponse.Status in
        await watcher.unregister(try context.parameters.require("id", as: UUID.self))
        return .noContent
    }
    return router
}

private struct WatchLoop: Service {
    let watcher: JourneyWatcher

    func run() async throws {
        try? await cancelWhenGracefulShutdown {
            while true {
                await watcher.checkAll()
                try await Task.sleep(for: .seconds(15))
            }
        }
    }
}
