import APNS
import APNSCore
import Crypto
import Foundation
import Logging
import NahWegKit

enum PushError: Error {
    /// Apple kennt das Gerät nicht (mehr): Auftrag löschen, nicht wiederholen.
    case deviceGone
}

protocol PushSender: Sendable {
    func send(_ message: JourneyMessage, to device: PushRegistration) async throws
    /// Stille Mitteilung: Die App lädt neue Zeiten und passt ihre Erinnerungen an.
    func wake(_ device: PushRegistration) async throws
}

/// Versand über Apple.
struct AppleSender: PushSender {
    let production: APNSClient<JSONDecoder, JSONEncoder>
    let sandbox: APNSClient<JSONDecoder, JSONEncoder>
    let topic: String

    init(
        key: P256.Signing.PrivateKey, keyID: String, teamID: String, topic: String,
        production: APNSEnvironment = .production, sandbox: APNSEnvironment = .development
    ) {
        func client(_ environment: APNSEnvironment) -> APNSClient<JSONDecoder, JSONEncoder> {
            APNSClient(
                configuration: .init(
                    authenticationMethod: .jwt(privateKey: key, keyIdentifier: keyID, teamIdentifier: teamID),
                    environment: environment),
                responseDecoder: JSONDecoder(),
                requestEncoder: JSONEncoder())
        }
        self.production = client(production)
        self.sandbox = client(sandbox)
        self.topic = topic
    }

    func send(_ message: JourneyMessage, to device: PushRegistration) async throws {
        try await detectingGoneDevice {
            _ = try await client(for: device).sendAlertNotification(
                APNSAlertNotification(
                    alert: .init(title: .raw(message.title), body: .raw(message.body)),
                    // Nach einer halben Stunde ist die Meldung überholt.
                    expiration: .timeIntervalSince1970InSeconds(Int(Date.now.timeIntervalSince1970) + 1800),
                    priority: .immediately,
                    topic: topic,
                    payload: EmptyPayload(),
                    sound: .default,
                    threadID: "begleitung"),
                deviceToken: device.deviceToken)
        }
    }

    func wake(_ device: PushRegistration) async throws {
        try await detectingGoneDevice {
            _ = try await client(for: device).sendBackgroundNotification(
                APNSBackgroundNotification(expiration: .immediately, topic: topic),
                deviceToken: device.deviceToken)
        }
    }

    private func client(for device: PushRegistration) -> APNSClient<JSONDecoder, JSONEncoder> {
        device.sandbox ? sandbox : production
    }

    private func detectingGoneDevice(_ body: () async throws -> Void) async throws {
        do {
            try await body()
        } catch let error as APNSError {
            switch error.reason {
            case .unregistered, .badDeviceToken, .expiredToken, .deviceTokenNotForTopic: throw PushError.deviceGone
            default: throw error
            }
        }
    }
}

/// Ohne Apple-Schlüssel: schreibt nur ins Protokoll, zum Ausprobieren.
struct LogSender: PushSender {
    let logger: Logger

    func send(_ message: JourneyMessage, to device: PushRegistration) async throws {
        logger.info("Push (nicht versendet): \(message.title) – \(message.body)")
    }

    func wake(_ device: PushRegistration) async throws {}
}
