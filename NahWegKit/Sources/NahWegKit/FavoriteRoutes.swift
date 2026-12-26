import Foundation
import Observation

public struct FavoriteRoute: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public internal(set) var from: Endpoint
    public internal(set) var to: Endpoint
}

/// Lieblingsstrecken, als Datei auf dem Gerät gespeichert.
@MainActor
@Observable
public final class FavoriteRoutes {
    public private(set) var routes: [FavoriteRoute]
    private let file: URL

    public nonisolated static var defaultFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Lieblingsstrecken.json")
    }

    public init(file: URL = FavoriteRoutes.defaultFile) {
        self.file = file
        routes = (try? JSONDecoder().decode([FavoriteRoute].self, from: Data(contentsOf: file))) ?? []
    }

    public func contains(from: Endpoint, to: Endpoint) -> Bool {
        routes.contains { $0.from.isSamePlace(as: from) && $0.to.isSamePlace(as: to) }
    }

    /// Speichert die Strecke oder entfernt sie, wenn sie schon gespeichert ist.
    public func toggle(from: Endpoint, to: Endpoint) {
        if contains(from: from, to: to) {
            routes.removeAll { $0.from.isSamePlace(as: from) && $0.to.isSamePlace(as: to) }
        } else {
            routes.append(FavoriteRoute(id: UUID(), from: from, to: to))
        }
        save()
    }

    public func remove(_ route: FavoriteRoute) {
        routes.removeAll { $0.id == route.id }
        save()
    }

    public func move(from source: Int, to destination: Int) {
        // SwiftUI nennt die Zielposition vor dem Entfernen.
        let route = routes.remove(at: source)
        routes.insert(route, at: destination > source ? destination - 1 : destination)
        save()
    }

    /// Übernimmt die neue Kennung einer Haltestelle in alle Strecken.
    public func replace(_ old: Location, with new: Location) {
        guard old != new else { return }
        for index in routes.indices {
            if routes[index].from == .place(old) { routes[index].from = .place(new) }
            if routes[index].to == .place(old) { routes[index].to = .place(new) }
        }
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(routes).write(to: file, options: .atomic)
        } catch {
            print("Lieblingsstrecken konnten nicht gespeichert werden: \(error)")
        }
    }
}
