import Foundation
import NahWegKit
import Observation

/// Eingaben und Ergebnisse der aktuellen Suche.
@MainActor
@Observable
final class JourneySearch {
    enum TimeChoice: String, CaseIterable {
        case now = "Jetzt", departure = "Abfahrt", arrival = "Ankunft"
    }

    enum Phase: Equatable {
        case locating, loading, loaded
        case failed(String, fixInSettings: Bool)
    }

    var from: Endpoint?
    var to: Endpoint?
    var timeChoice = TimeChoice.now
    var date = Date.now
    var sort = JourneySort.fastest
    /// Bleibt gespeichert und wirkt sofort, ohne neue Suche.
    var waitLimit: WaitLimit {
        didSet { waitLimitFile.save(waitLimit) }
    }
    /// Bleibt gespeichert und gilt ab der nächsten Suche.
    var startAccess: StopAccess {
        didSet { startAccessFile.save(startAccess) }
    }
    /// Wie `startAccess`, aber von der letzten Haltestelle zum Ziel
    var destinationAccess: StopAccess {
        didSet { destinationAccessFile.save(destinationAccess) }
    }
    /// Blendet lange Wartezeiten nur für die aktuelle Suche ein.
    var showsLongWaits = false

    private(set) var phase = Phase.loading
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: String?
    private var found: [Itinerary] = []
    private var cursor: String?
    /// Start und Ziel der laufenden Suche, auch für weitere Seiten
    private var activePlaces: (from: Location, to: Location)?
    private var activeTime = TravelTime.departure(.now)
    /// Verhindert, dass eine überholte Antwort neuere Ergebnisse überschreibt.
    private var generation = 0

    private let waitLimitFile = LocalFile<WaitLimit>(url: LocalFile<WaitLimit>.defaultURL("Wartezeit.json"))
    private let startAccessFile = LocalFile<StopAccess>(url: LocalFile<StopAccess>.defaultURL("Startweg.json"))
    private let destinationAccessFile = LocalFile<StopAccess>(url: LocalFile<StopAccess>.defaultURL("Zielweg.json"))
    let favorites = FavoriteRoutes()
    let frequentPlaces = FrequentPlaces()
    let client = TransitClient(userAgent: AppConfig.userAgent)

    var canSearch: Bool { from != nil && to != nil && from != to }
    var arriveBy: Bool { timeChoice == .arrival }
    var canLoadMore: Bool { cursor != nil }
    var results: [Itinerary] {
        found.filter { showsLongWaits || waitLimit.allows($0) }.ranked(by: sort, arriveBy: arriveBy)
    }
    var hiddenLongWaits: Int {
        showsLongWaits ? 0 : found.filter { !waitLimit.allows($0) }.count
    }

    init() {
        waitLimit = waitLimitFile.load() ?? .standard
        startAccess = startAccessFile.load() ?? StopAccess()
        destinationAccess = destinationAccessFile.load() ?? StopAccess()
    }

    /// Tauscht auch die Wege: Ein Rad am heimischen Bahnhof steht auf der Rückfahrt am Ziel.
    func swapPlaces() {
        (from, to) = (to, from)
        (startAccess, destinationAccess) = (destinationAccess, startAccess)
    }

    func search() async {
        guard let from, let to else { return }
        generation += 1
        let current = generation
        phase = from == .currentPosition || to == .currentPosition ? .locating : .loading
        found = []
        showsLongWaits = false
        cursor = nil
        loadMoreError = nil
        activePlaces = nil

        do {
            let places = (from: try await locate(from), to: try await locate(to))
            guard current == generation else { return }
            activeTime = chosenTime()
            phase = .loading

            let page = try await client.journeys(
                from: places.from, to: places.to, time: activeTime,
                access: startAccess, egress: destinationAccess)
            guard current == generation else { return }
            found = page.itineraries
            cursor = page.cursor
            activePlaces = (page.from, page.to)
            adoptRefreshedStops(old: places, new: (page.from, page.to))
            phase = .loaded
        } catch is CancellationError {
            return
        } catch {
            guard current == generation else { return }
            let fixInSettings = (error as? PositionError)?.isFixedInSettings ?? false
            phase = .failed(error.localizedDescription, fixInSettings: fixInSettings)
        }
    }

    /// Merkt sich neu ermittelte Haltestellen, damit die nächste Suche direkt klappt.
    private func adoptRefreshedStops(old: (from: Location, to: Location), new: (from: Location, to: Location)) {
        if from == .place(old.from) { from = .place(new.from) }
        if to == .place(old.to) { to = .place(new.to) }
        favorites.replace(old.from, with: new.from)
        favorites.replace(old.to, with: new.to)
        frequentPlaces.replace(old.from, with: new.from)
        frequentPlaces.replace(old.to, with: new.to)
    }

    private func locate(_ endpoint: Endpoint) async throws -> Location {
        switch endpoint {
        case .place(let location): location
        case .currentPosition: try await CurrentPosition.locate()
        }
    }

    private func chosenTime() -> TravelTime {
        switch timeChoice {
        case .now: .departure(.now)
        case .departure: .departure(date)
        case .arrival: .arrival(date)
        }
    }

    func loadMore() async {
        guard let places = activePlaces, let cursor, !isLoadingMore else { return }
        let current = generation
        isLoadingMore = true
        loadMoreError = nil
        defer { isLoadingMore = false }
        do {
            let page = try await client.journeys(
                from: places.from, to: places.to, time: activeTime,
                access: startAccess, egress: destinationAccess, cursor: cursor)
            guard current == generation else { return }
            found = (found + page.itineraries).removingDuplicates()
            self.cursor = page.cursor
        } catch is CancellationError {
            return
        } catch {
            guard current == generation else { return }
            loadMoreError = error.localizedDescription
        }
    }
}
