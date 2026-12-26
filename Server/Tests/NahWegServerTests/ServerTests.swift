import APNSCore
import APNSTestServer
import Crypto
import Foundation
import Hummingbird
import HummingbirdTesting
import Logging
import NahWegKit
import XCTest
@testable import NahWegServer

private let token = String(repeating: "ab", count: 32)
private let start = Date(timeIntervalSince1970: (Date.now.timeIntervalSince1970 / 60).rounded() * 60 + 1800)

/// Zug in einer halben Stunde, Fahrzeit 20 Minuten.
private func trip(delay: Int = 0, line: String = "RE1") throws -> Data {
    func t(_ minutes: Int) -> String {
        ISO8601DateFormatter().string(from: start.addingTimeInterval(Double(minutes) * 60))
    }
    return Data("""
    {"id":"ref","duration":1200,"startTime":"\(t(delay))","endTime":"\(t(20 + delay))","transfers":0,"legs":[
     {"mode":"REGIONAL_RAIL","displayName":"\(line)","duration":1200,"realTime":true,
      "scheduledStartTime":"\(t(0))","scheduledEndTime":"\(t(20))","startTime":"\(t(delay))","endTime":"\(t(20 + delay))",
      "from":{"name":"Herford","lat":52.1,"lon":8.6},"to":{"name":"Bielefeld","lat":52,"lon":8.5}}]}
    """.utf8)
}

private func registration(lead: Int = 5, line: String = "RE1", token device: String = token) throws -> PushRegistration {
    let itinerary = try PushRegistration.decoder.decode(Itinerary.self, from: trip(line: line))
    return PushRegistration(deviceToken: device, sandbox: true, journey: TrackedJourney(itinerary, leadMinutes: lead))
}

/// Fahrplandienst und Versand als Attrappe.
private actor Fake: PushSender {
    var delay = 0
    var requests = 0
    var titles: [String] = []
    var failure: (any Error)?

    func set(delay: Int) { self.delay = delay }
    func set(failure: (any Error)?) { self.failure = failure }

    func answer() throws -> (Data, Int) {
        requests += 1
        return (try trip(delay: delay), 200)
    }

    func send(_ message: JourneyMessage, to device: PushRegistration) throws {
        if let failure { throw failure }
        titles.append(message.title)
    }

    func wake(_ device: PushRegistration) throws {
        if let failure { throw failure }
    }
}

final class ServerTests: XCTestCase {
    private var folder: URL!

    override func setUp() { folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString) }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func watcher(_ fake: Fake, sender: (any PushSender)? = nil, limit: Int = 10) -> JourneyWatcher {
        JourneyWatcher(
            file: folder.appending(path: "a.json"),
            transit: TransitClient(userAgent: "t") { _ in try await fake.answer() },
            sender: sender ?? fake, limit: limit, logger: Logger(label: "test"))
    }

    func testDelayIsSentOnceAndSurvivesRestart() async throws {
        let fake = Fake(), id = UUID()
        let first = watcher(fake)
        try await first.register(registration(), id: id)
        await first.checkAll()
        await fake.set(delay: 12)
        await first.checkAll(at: .now.addingTimeInterval(10)) // noch nicht fällig
        var titles = await fake.titles
        XCTAssertEqual(titles, [])
        await first.checkAll(at: .now.addingTimeInterval(60))

        let restarted = watcher(fake)
        await restarted.checkAll(at: .now.addingTimeInterval(120))
        // Die App meldet sich nach einem Neustart mit ihrem alten Stand erneut an.
        try await restarted.register(registration(lead: 20), id: id)
        await restarted.checkAll(at: .now.addingTimeInterval(180))
        titles = await fake.titles
        XCTAssertEqual(titles, ["RE1: 12 Min. später"])
    }

    func testFailedPushIsRetried() async throws {
        let fake = Fake()
        let watcher = watcher(fake)
        try await watcher.register(registration(), id: UUID())
        await fake.set(delay: 5)
        await fake.set(failure: URLError(.timedOut))
        await watcher.checkAll()
        await fake.set(failure: nil)
        await watcher.checkAll(at: .now.addingTimeInterval(60))
        let titles = await fake.titles
        XCTAssertEqual(titles, ["RE1: 5 Min. später"])
    }

    func testRegistrationsAreCleanedUp() async throws {
        let fake = Fake()
        let watcher = watcher(fake, limit: 2)
        func expect(_ expected: Int, line: UInt = #line) async {
            let count = await watcher.count
            XCTAssertEqual(count, expected, line: line)
        }
        try await watcher.register(registration(), id: UUID())
        try await watcher.register(registration(line: "RE2"), id: UUID()) // gleiches Gerät ersetzt
        await expect(1)
        try await watcher.register(registration(token: String(repeating: "cd", count: 32)), id: UUID())
        do {
            try await watcher.register(registration(token: String(repeating: "ef", count: 32)), id: UUID())
            XCTFail("Grenze missachtet")
        } catch { XCTAssertEqual(error as? JourneyWatcher.RegistrationError, .full) }

        await fake.set(delay: 9)
        await fake.set(failure: PushError.deviceGone)
        await watcher.checkAll()
        await expect(0)

        await fake.set(failure: nil)
        try await watcher.register(registration(), id: UUID())
        await watcher.checkAll(at: start.addingTimeInterval(3 * 3600))
        await expect(0)
    }

    func testSettingsFromHomeAssistant() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let key = P256.Signing.PrivateKey()
        for pem in [key.pemRepresentation, key.pemRepresentation.replacingOccurrences(of: "\n", with: " ")] {
            XCTAssertEqual(try Server.signingKey(pem).rawRepresentation, key.rawRepresentation)
        }
        XCTAssertThrowsError(try Server.signingKey("kaputt"))

        let file = folder.appending(path: "options.json")
        try Data(#"{"apns_team_id":"","apns_key_id":"","apns_key":""}"#.utf8).write(to: file)
        XCTAssertNil(try Server.appleSender(Server.settings(["DATA_DIR": folder.path])))
        try Data(#"{"apns_team_id":"","apns_key_id":"K","apns_key":"x"}"#.utf8).write(to: file)
        XCTAssertThrowsError(try Server.appleSender(Server.settings(["DATA_DIR": folder.path])))
    }

    func testPollingInterval() throws {
        let journey = try registration().journey
        func interval(hoursBefore hours: Double) -> TimeInterval {
            JourneyWatcher.interval(for: journey, at: start.addingTimeInterval(-hours * 3600))
        }
        XCTAssertEqual(interval(hoursBefore: 48), 3600)
        XCTAssertEqual(interval(hoursBefore: 3.5), 1800)
        XCTAssertEqual(interval(hoursBefore: 2), 295)
        XCTAssertEqual(interval(hoursBefore: 0.5), 55)
        XCTAssertEqual(interval(hoursBefore: -0.1), 55)
    }

    func testRoutes() async throws {
        let fake = Fake()
        let watcher = watcher(fake)
        let app = Application(router: makeRouter(watcher, pushEnabled: false))
        let body = try PushRegistration.encoder.encode(registration())
        let path = "/v1/journeys/\(UUID())"
        try await app.test(.router) { client in
            try await client.execute(uri: "/health", method: .get) { XCTAssertEqual($0.status, .ok) }
            try await client.execute(uri: path, method: .put, body: ByteBuffer(bytes: body)) {
                XCTAssertEqual($0.status, .noContent)
            }
            var count = await watcher.count
            XCTAssertEqual(count, 1)
            try await client.execute(uri: path, method: .put, body: ByteBuffer(string: "{}")) {
                XCTAssertEqual($0.status, .badRequest)
            }
            try await client.execute(uri: "/v1/journeys/1", method: .delete) { XCTAssertEqual($0.status, .badRequest) }
            try await client.execute(uri: path, method: .delete) { XCTAssertEqual($0.status, .noContent) }
            count = await watcher.count
            XCTAssertEqual(count, 0)
        }
    }

    /// Echter HTTP/2-Versand gegen einen nachgebauten Apple-Server.
    func testAppleSender() async throws {
        let apple = APNSTestServer()
        try await apple.start()
        let environment = APNSEnvironment.custom(url: "http://127.0.0.1", port: apple.port)
        let sender = AppleSender(
            key: P256.Signing.PrivateKey(), keyID: "KEY1234567", teamID: "TEAM123456", topic: "app.test",
            production: environment, sandbox: environment)

        let watcher = watcher(Fake(), sender: sender)
        do {
            try await watcher.register(registration(token: APNSTestServer.unregisteredDeviceToken), id: UUID())
            XCTFail("Unbekanntes Gerät angenommen")
        } catch { XCTAssertEqual(error as? JourneyWatcher.RegistrationError, .invalid) }

        try await sender.send(JourneyMessage(title: "Verspätung", body: "+5"), to: registration())
        let sent = try XCTUnwrap(apple.getSentNotifications().last)
        XCTAssertEqual(sent.deviceToken, token)
        XCTAssertEqual(sent.topic, "app.test")
        XCTAssertEqual(sent.pushType, "alert")
        XCTAssertTrue(String(decoding: sent.payload, as: UTF8.self).contains("Verspätung"))

        try await sender.production.shutdown()
        try await sender.sandbox.shutdown()
        try await apple.shutdown()
    }
}
