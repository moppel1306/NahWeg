import Foundation

/// Kleine JSON-Datei im privaten Speicher der App.
public struct LocalFile<Content: Codable> {
    let url: URL

    public init(url: URL) { self.url = url }

    public static func defaultURL(_ name: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(name)
    }

    public func load() -> Content? {
        try? JSONDecoder().decode(Content.self, from: Data(contentsOf: url))
    }

    public func save(_ content: Content) {
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(content).write(to: url, options: .atomic)
        } catch {
            print("\(url.lastPathComponent) konnte nicht gespeichert werden: \(error)")
        }
    }

    public func delete() {
        try? FileManager.default.removeItem(at: url)
    }
}
