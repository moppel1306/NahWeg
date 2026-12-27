import CoreLocation
import NahWegKit

enum PositionError: Error, LocalizedError {
    case denied, imprecise, unavailable

    /// Lässt sich in den iOS-Einstellungen beheben.
    var isFixedInSettings: Bool { self != .unavailable }

    var errorDescription: String? {
        switch self {
        case .denied:
            "D-TicketPlaner darf deinen Standort nicht verwenden. Erlaube den Zugriff in den Einstellungen oder gib den Startort ein."
        case .imprecise:
            "Für die Suche braucht D-TicketPlaner den genauen Standort. Schalte ihn in den Einstellungen ein oder gib den Startort ein."
        case .unavailable:
            "Dein Standort ließ sich nicht bestimmen. Versuche es erneut oder gib den Startort ein."
        }
    }
}

/// Bestimmt einmalig den Standort und fragt beim ersten Mal nach der Erlaubnis.
@MainActor
final class CurrentPosition {
    private static let goodAccuracy: CLLocationAccuracy = 65
    private static let usableAccuracy: CLLocationAccuracy = 500

    private var best: CLLocation?
    private var isAskingPermission = false

    static func locate() async throws -> Location {
        let position = try await CurrentPosition().find()
        return .coordinate(lat: position.coordinate.latitude, lon: position.coordinate.longitude)
    }

    /// Nimmt die erste gute Messung, nach zehn Sekunden sonst die beste brauchbare.
    private func find() async throws -> CLLocation {
        // Solange die Sitzung lebt, übernimmt iOS die Abfrage der Erlaubnis.
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await self.readUpdates() }
            group.addTask { try await self.waitForTimeout() }
            defer { group.cancelAll() }
            try await group.next()
        }
        try Task.checkCancellation()
        guard let best else { throw PositionError.unavailable }
        return best
    }

    private func readUpdates() async throws {
        for try await update in CLLocationUpdate.liveUpdates() {
            isAskingPermission = update.authorizationRequestInProgress
            if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted {
                throw PositionError.denied
            }
            if update.accuracyLimited { throw PositionError.imprecise }

            guard let location = update.location,
                  location.horizontalAccuracy >= 0,
                  location.horizontalAccuracy <= Self.usableAccuracy,
                  abs(location.timestamp.timeIntervalSinceNow) < 60
            else { continue }
            if location.horizontalAccuracy <= (best?.horizontalAccuracy ?? .infinity) { best = location }
            if location.horizontalAccuracy <= Self.goodAccuracy { return }
        }
    }

    /// Die Zeit, in der die Erlaubnisabfrage offen ist, zählt nicht mit.
    private func waitForTimeout() async throws {
        var remaining = 20
        while remaining > 0 {
            try await Task.sleep(for: .milliseconds(500))
            if !isAskingPermission { remaining -= 1 }
        }
    }
}
