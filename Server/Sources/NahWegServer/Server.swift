import Crypto
import Foundation
import Hummingbird
import Logging
import NahWegKit
import ServiceLifecycle

@main
struct Server {
    static func main() async throws {
        let environment = settings(ProcessInfo.processInfo.environment)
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

    /// Als Home-Assistant-App stehen die Einstellungen aus der Oberfläche in `options.json`.
    static func settings(_ environment: [String: String]) -> [String: String] {
        let file = URL(fileURLWithPath: environment["DATA_DIR"] ?? "data").appendingPathComponent("options.json")
        guard let data = try? Data(contentsOf: file),
              let options = try? JSONDecoder().decode([String: String].self, from: data)
        else { return environment }
        return options.reduce(into: environment) { $0[$1.key.uppercased()] = $1.value }
    }

    /// Der Schlüssel kommt als Datei oder als Text, in dem Zeilenumbrüche fehlen dürfen.
    static func signingKey(_ text: String) throws -> P256.Signing.PrivateKey {
        let base64 = text
            .replacingOccurrences(of: "-----(BEGIN|END) PRIVATE KEY-----", with: "", options: .regularExpression)
            .filter { !$0.isWhitespace }
        guard let data = Data(base64Encoded: base64), let key = try? P256.Signing.PrivateKey(derRepresentation: data)
        else { throw ConfigurationError(description: "Der Apple-Schlüssel ist unvollständig oder beschädigt.") }
        return key
    }

    /// `nil`, solange kein Schlüssel hinterlegt ist. Unvollständige Angaben sind ein Fehler.
    static func appleSender(_ environment: [String: String]) throws -> AppleSender? {
        func value(_ name: String) -> String? { environment[name].flatMap { $0.isEmpty ? nil : $0 } }

        guard let keyID = value("APNS_KEY_ID") else { return nil }
        let key = try value("APNS_KEY") ?? value("APNS_KEY_FILE").map { try String(contentsOfFile: $0, encoding: .utf8) }
        guard let teamID = value("APNS_TEAM_ID"), let key else {
            throw ConfigurationError(description: "Zur Schlüssel-ID fehlt die Team-ID oder der Schlüssel.")
        }
        return AppleSender(
            key: try signingKey(key),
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
