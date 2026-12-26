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

    private(set) var phase = Phase.loading
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: String?
    /// Wegen zu langer Wartezeit beim Umsteigen ausgeblendet
    private(set) var hiddenLongWaits = 0
    private var found: [Itinerary] = []
    private var cursor: String?
    /// Start und Ziel der laufenden Suche, auch für weitere Seiten
    private var activePlaces: (from: Location, to: Location)?
    private var activeTime = TravelTime.departure(.now)
    /// Verhindert, dass eine überholte Antwort neuere Ergebnisse überschreibt.
    private var generation = 0

    let favorites = FavoriteRoutes()
    let frequentPlaces = FrequentPlaces()
    let client = TransitClient(userAgent: AppConfig.userAgent)

    var canSearch: Bool { from != nil && to != nil && from != to }
    var arriveBy: Bool { timeChoice == .arrival }
    var canLoadMore: Bool { cursor != nil }
    var results: [Itinerary] { found.ranked(by: sort, arriveBy: arriveBy) }

    func swapPlaces() { (from, to) = (to, from) }

    func search() async {
        guard let from, let to else { return }
        generation += 1
        let current = generation
        phase = from == .currentPosition || to == .currentPosition ? .locating : .loading
        found = []
        hiddenLongWaits = 0
        cursor = nil
        loadMoreError = nil
        activePlaces = nil

        do {
            let places = (from: try await locate(from), to: try await locate(to))
            guard current == generation else { return }
            activeTime = chosenTime()
            phase = .loading

            let page = try await client.journeys(from: places.from, to: places.to, time: activeTime)
            guard current == generation else { return }
            found = page.itineraries
            hiddenLongWaits = page.hiddenLongWaits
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
                from: places.from, to: places.to, time: activeTime, cursor: cursor)
            guard current == generation else { return }
            found = (found + page.itineraries).removingDuplicates()
            hiddenLongWaits += page.hiddenLongWaits
            self.cursor = page.cursor
        } catch is CancellationError {
            return
        } catch {
            guard current == generation else { return }
            loadMoreError = error.localizedDescription
        }
    }
}
