import Foundation
import Observation

/// Merkt sich, welche Orte oft gewählt werden. Bleibt auf dem Gerät.
@MainActor
@Observable
public final class FrequentPlaces {
    private struct Entry: Codable {
        var location: Location
        /// Zahl der Auswahlen, wobei ältere nach und nach an Gewicht verlieren
        var weight: Double
        var lastUsed: Date

        /// Halbiert sich alle 30 Tage, damit alte Gewohnheiten nach hinten rutschen.
        func score(at now: Date) -> Double {
            weight * pow(0.5, now.timeIntervalSince(lastUsed) / (30 * 86_400))
        }
    }

    private static let limit = 50

    private var entries: [Entry]
    private let file: LocalFile<[Entry]>

    public nonisolated static var defaultFile: URL { LocalFile<Int>.defaultURL("HaeufigeOrte.json") }

    public init(file: URL = FrequentPlaces.defaultFile) {
        self.file = LocalFile(url: file)
        entries = self.file.load() ?? []
    }

    /// Häufigste zuerst
    public func top(_ count: Int, at now: Date = .now) -> [Location] {
        entries
            .sorted { $0.score(at: now) > $1.score(at: now) }
            .prefix(count)
            .map(\.location)
    }

    public func record(_ location: Location, at now: Date = .now) {
        // Kartenpunkte ohne Adresse wären in der Liste nicht zu unterscheiden.
        guard location.title != Location.unnamedPoint else { return }
        if let index = index(of: location) {
            entries[index] = Entry(location: location, weight: entries[index].score(at: now) + 1, lastUsed: now)
        } else {
            entries.append(Entry(location: location, weight: 1, lastUsed: now))
            if entries.count > Self.limit,
               let weakest = entries.indices.dropLast().min(by: { entries[$0].score(at: now) < entries[$1].score(at: now) }) {
                entries.remove(at: weakest)
            }
        }
        file.save(entries)
    }

    public func remove(_ location: Location) {
        guard let index = index(of: location) else { return }
        entries.remove(at: index)
        file.save(entries)
    }

    /// Übernimmt die neue Kennung einer Haltestelle.
    public func replace(_ old: Location, with new: Location) {
        guard old != new, let index = entries.firstIndex(where: { $0.location == old }) else { return }
        entries[index].location = new
        file.save(entries)
    }

    private func index(of location: Location) -> Int? {
        entries.firstIndex { Endpoint.place($0.location).isSamePlace(as: .place(location)) }
    }
}
