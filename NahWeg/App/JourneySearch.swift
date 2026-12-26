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
        case loading, loaded, failed(String)
    }

    var from: Location?
    var to: Location?
    var timeChoice = TimeChoice.now
    var date = Date.now
    var sort = JourneySort.fastest

    private(set) var phase = Phase.loading
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: String?
    private var found: [Itinerary] = []
    private var cursor: String?
    private var activeTime = TravelTime.departure(.now)
    /// Verhindert, dass eine überholte Antwort neuere Ergebnisse überschreibt.
    private var generation = 0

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
        phase = .loading
        found = []
        cursor = nil
        loadMoreError = nil
        activeTime = switch timeChoice {
        case .now: .departure(.now)
        case .departure: .departure(date)
        case .arrival: .arrival(date)
        }

        do {
            let page = try await client.journeys(from: from, to: to, time: activeTime)
            guard current == generation else { return }
            found = page.itineraries
            cursor = page.cursor
            phase = .loaded
        } catch is CancellationError {
            return
        } catch {
            guard current == generation else { return }
            phase = .failed(error.localizedDescription)
        }
    }

    func loadMore() async {
        guard let from, let to, let cursor, !isLoadingMore else { return }
        let current = generation
        isLoadingMore = true
        loadMoreError = nil
        defer { isLoadingMore = false }
        do {
            let page = try await client.journeys(from: from, to: to, time: activeTime, cursor: cursor)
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
