import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import NahWegKit

final class NahWegKitTests: XCTestCase {
    private let hamburg = (53.553, 10.006)
    private let berlin = (52.525, 13.369)

    // MARK: Hilfen

    private func leg(
        _ mode: String, _ name: String, start: String = "2026-12-27T08:00:00Z", end: String = "2026-12-27T09:00:00Z",
        agency: String = "DB Regio", to: (Double, Double)? = nil, cancelled: Bool = false
    ) -> String {
        let target = to ?? berlin
        return """
        {"mode":"\(mode)","displayName":"\(name)","agencyName":"\(agency)","duration":3600,"cancelled":\(cancelled),
         "startTime":"\(start)","endTime":"\(end)","scheduledStartTime":"\(start)","scheduledEndTime":"\(end)",
         "realTime":true,"scheduled":true,"legGeometry":{"points":"","precision":6,"length":0},
         "from":{"name":"A","lat":\(hamburg.0),"lon":\(hamburg.1),"track":"5"},
         "to":{"name":"Ziel","lat":\(target.0),"lon":\(target.1)}}
        """
    }

    private func itinerary(
        _ legs: [String], duration: Int = 3600, transfers: Int = 0,
        start: String = "2026-12-27T08:00:00Z", end: String = "2026-12-27T09:00:00Z"
    ) -> String {
        """
        {"id":"x","duration":\(duration),"startTime":"\(start)","endTime":"\(end)","transfers":\(transfers),
         "legs":[\(legs.joined(separator: ","))]}
        """
    }

    private func plan(_ itineraries: [String], direct: [String] = []) -> String {
        """
        {"itineraries":[\(itineraries.joined(separator: ","))],"direct":[\(direct.joined(separator: ","))],
         "previousPageCursor":"zurueck","nextPageCursor":"weiter"}
        """
    }

    private func client(_ body: String, status: Int = 200, onRequest: @escaping @Sendable (URLRequest) -> Void = { _ in }) -> TransitClient {
        TransitClient(userAgent: "Test/1 (x)") { request in
            onRequest(request)
            return (Data(body.utf8), status)
        }
    }

    private func location(type: String = "STOP", id: String = "de_1+2", lat: Double = 53.5, lon: Double = 10) throws -> Location {
        try JSONDecoder().decode(Location.self, from: Data(
            #"{"type":"\#(type)","id":"\#(id)","name":"N","lat":\#(lat),"lon":\#(lon),"tokens":[],"areas":[],"score":1}"#.utf8))
    }

    private func search(_ body: String, time: TravelTime? = nil) async throws -> JourneyPage {
        try await client(body).journeys(
            from: location(), to: location(), time: time ?? .departure(Date(timeIntervalSince1970: 0)))
    }

    private func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    // MARK: Ticketregeln

    func testLongDistanceIsRemovedEvenIfMislabelled() async throws {
        let page = try await search(plan([
            itinerary([leg("HIGHSPEED_RAIL", "ICE 703")]),
            itinerary([leg("LONG_DISTANCE", "IC 2075")]),
            itinerary([leg("COACH", "FlixBus 76")]),
            itinerary([leg("REGIONAL_RAIL", "ICE703")]),
            itinerary([leg("REGIONAL_RAIL", "X", agency: "FlixTrain-de")]),
            itinerary([leg("REGIONAL_RAIL", "475", agency: "European Sleeper")]),
            itinerary([leg("REGIONAL_RAIL", "RE 1"), leg("NIGHT_RAIL", "NJ 40")]),
            itinerary([leg("EIN_NEUES_VERKEHRSMITTEL", "Z")]),
        ]))
        XCTAssertEqual(page.itineraries, [])
    }

    func testLocalTransportIsKept() async throws {
        let names = [("REGIONAL_RAIL", "RE1"), ("REGIONAL_RAIL", "ME RB31"), ("SUBURBAN", "S1"),
                     ("SUBWAY", "U3"), ("TRAM", "M10"), ("BUS", "EN 1")]
        let page = try await search(plan(names.map { itinerary([leg($0.0, $0.1)]) }))
        XCTAssertEqual(page.itineraries.count, names.count)
    }

    func testCancelledTripsAreRemoved() async throws {
        let page = try await search(plan([itinerary([leg("REGIONAL_RAIL", "RE1", cancelled: true)])]))
        XCTAssertTrue(page.itineraries.isEmpty)
    }

    func testHints() async throws {
        let page = try await search(plan([
            itinerary([leg("REGIONAL_RAIL", "S6", to: (47.378, 8.540))]), // Zürich
            itinerary([leg("FERRY", "62")]),
            itinerary([leg("REGIONAL_RAIL", "XYZ 1")]),
            itinerary([leg("REGIONAL_RAIL", "RE1 (4307)")]),
        ]))
        XCTAssertEqual(page.itineraries.map { TicketRules.hints(for: $0) }, [[.abroad(stop: "Ziel")], [.ferry], [.unknownTrain(line: "XYZ 1")], []])
        XCTAssertEqual(page.itineraries.last?.legs[0].shortLineName, "RE1")
    }

    func testBorder() {
        let inside = [
            "Hamburg": (53.553, 10.006), "Konstanz": (47.658, 9.177), "Westerland": (54.907, 8.311),
            "Norderney": (53.705, 7.150), "Görlitz": (51.147, 14.979), "Aachen": (50.768, 6.091),
            "Basel Bad": (47.567, 7.607), "Passau": (48.574, 13.451), "Garmisch": (47.491, 11.097),
            "Binz": (54.403, 13.603), "Lindau-Insel": (47.544, 9.681), "Helgoland": (54.182, 7.889),
        ]
        for (name, p) in inside { XCTAssertTrue(GermanyBorder.contains(lat: p.0, lon: p.1), name) }
        let outside = [
            "Zürich": (47.378, 8.540), "Strasbourg": (48.585, 7.734), "Venlo": (51.364, 6.172),
            "Innsbruck": (47.263, 11.401), "Schaffhausen": (47.698, 8.633), "Szczecin": (53.419, 14.550),
        ]
        for (name, p) in outside { XCTAssertFalse(GermanyBorder.contains(lat: p.0, lon: p.1), name) }
    }

    // MARK: Sortierung

    func testRanking() async throws {
        let page = try await search(plan([
            itinerary([leg("BUS", "langsam")], duration: 9000, transfers: 0, end: "2026-12-27T10:00:00Z"),
            itinerary([leg("BUS", "schnell")], duration: 5000, transfers: 3, end: "2026-12-27T12:00:00Z"),
            itinerary([leg("BUS", "gleichschnell")], duration: 5000, transfers: 1, end: "2026-12-27T13:00:00Z"),
        ]))
        func names(_ o: JourneySort) -> [String] { page.itineraries.ranked(by: o).map { $0.legs[0].lineName } }
        XCTAssertEqual(names(.fastest), ["gleichschnell", "schnell", "langsam"])
        XCTAssertEqual(names(.time), ["langsam", "schnell", "gleichschnell"])
        XCTAssertEqual(names(.fewestTransfers), ["langsam", "gleichschnell", "schnell"])
    }

    func testLatestDepartureFirstWhenSearchingByArrival() async throws {
        let page = try await search(plan([
            itinerary([leg("BUS", "früh")], start: "2026-12-27T06:00:00Z"),
            itinerary([leg("BUS", "spät")], start: "2026-12-27T08:00:00Z"),
        ]))
        XCTAssertEqual(
            page.itineraries.ranked(by: .time, arriveBy: true).map { $0.legs[0].lineName }, ["spät", "früh"])
    }

    // MARK: Schnittstelle

    func testRequest() async throws {
        let done = expectation(description: "Anfrage")
        let api = client(plan([])) { request in
            let url = request.url!.absoluteString
            XCTAssertTrue(url.hasPrefix("https://api.transitous.org/api/v6/plan?"), url)
            XCTAssertTrue(url.contains("fromPlace=de_1%2B2"), url)
            XCTAssertTrue(url.contains("toPlace=50.5,8.25"), url)
            XCTAssertTrue(url.contains("time=1970-01-01T00:00:00Z"), url)
            XCTAssertTrue(url.contains("transitModes=REGIONAL_RAIL,SUBURBAN,SUBWAY,TRAM,BUS,FERRY,FUNICULAR"), url)
            XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "Test/1 (x)")
            done.fulfill()
        }
        let page = try await api.journeys(
            from: location(), to: location(type: "ADDRESS", lat: 50.5, lon: 8.25),
            time: .departure(Date(timeIntervalSince1970: 0)))
        XCTAssertEqual(page.cursor, "weiter")
        await fulfillment(of: [done], timeout: 1)
    }

    func testArrivalSearchDropsLateArrivalsAndPagesBackwards() async throws {
        let page = try await search(plan([
            itinerary([leg("BUS", "ok")], end: "2026-12-27T09:00:00Z"),
            itinerary([leg("BUS", "zu spät")], end: "2026-12-27T09:01:00Z"),
        ]), time: .arrival(date("2026-12-27T09:00:00Z")))
        XCTAssertEqual(page.itineraries.map { $0.legs[0].lineName }, ["ok"])
        XCTAssertEqual(page.cursor, "zurueck")
    }

    func testWalkOnlyAppearsOnFirstPageOnly() async throws {
        let api = client(plan([], direct: [itinerary([leg("WALK", "")])]))
        let first = try await api.journeys(from: location(), to: location(), time: .departure(.now))
        let second = try await api.journeys(from: location(), to: location(), time: .departure(.now), cursor: "c")
        XCTAssertEqual(first.itineraries.count, 1)
        XCTAssertTrue(first.itineraries[0].isWalkOnly)
        XCTAssertTrue(second.itineraries.isEmpty)
    }

    func testCoordinateIsRounded() {
        XCTAssertEqual(Location.coordinate(lat: 53.5530678, lon: 10.0067321).queryValue, "53.5531,10.0067")
    }

    func testWalks() async throws {
        func walk(_ from: String, _ to: String, meters: Double) -> String {
            let time = #""startTime":"2026-12-27T08:00:00Z","endTime":"2026-12-27T08:05:00Z","scheduledStartTime":"2026-12-27T08:00:00Z","scheduledEndTime":"2026-12-27T08:05:00Z""#
            return """
            {"mode":"WALK","duration":300,\(time),"realTime":false,
             "from":{"name":"\(from)","lat":50,"lon":10},"to":{"name":"\(to)","lat":\(50 + meters / 111_200),"lon":10}}
            """
        }
        let bus = leg("BUS", "1")
        let page = try await search(plan([
            itinerary([
                walk("START", "Rathaus", meters: 30), bus,
                walk("Dessau Hbf", "Dessau Hbf", meters: 0), bus,
                walk("München Hbf", "Hauptbahnhof (Tram)", meters: 320), bus,
                walk("Marienplatz", "END", meters: 60),
            ]),
            itinerary([bus]),
        ]))
        let journey = page.itineraries[0]
        XCTAssertEqual([0, 2, 4, 6].map { journey.walk(at: $0).title }, [
            "Zu Fuß zu Rathaus", "Umstieg in Dessau Hbf", "Zu Fuß zu Hauptbahnhof (Tram)", "Zu Fuß zum Ziel",
        ])
        XCTAssertEqual([0, 2, 4, 6].map { journey.walk(at: $0).navigationTarget != nil }, [true, false, true, true])
        XCTAssertNil(journey.firstStopWithoutWalk)
        XCTAssertEqual(
            page.itineraries[1].firstStopWithoutWalk?.walkingDirectionsURL.absoluteString,
            "https://maps.apple.com/?daddr=53.553,10.006&dirflg=w")
    }

    // MARK: Echtzeit

    private func live(
        _ name: String, _ planned: (String, String), _ actual: (String, String), realTime: Bool = true, extra: String = ""
    ) -> String {
        func t(_ s: String) -> String { "\"2026-12-27T\(s):00Z\"" }
        return """
        {"mode":"REGIONAL_RAIL","displayName":"\(name)","duration":600,"realTime":\(realTime),
         "scheduledStartTime":\(t(planned.0)),"scheduledEndTime":\(t(planned.1)),
         "startTime":\(t(actual.0)),"endTime":\(t(actual.1)),\(extra)
         "from":{"name":"Umstieg","lat":50,"lon":10,"scheduledTrack":"Gl.12","track":"16"},
         "to":{"name":"Z","lat":50,"lon":10,"scheduledTrack":"Gl2","track":"Gl2"}}
        """
    }

    private var transferWalk: String {
        live("", ("08:10", "08:15"), ("08:10", "08:15"), realTime: false)
            .replacingOccurrences(of: "REGIONAL_RAIL", with: "WALK")
            .replacingOccurrences(of: #""duration":600"#, with: #""duration":300"#)
    }

    private func journey(_ legs: [String], end: String = "2026-12-27T09:00:00Z") async throws -> Itinerary {
        try await client(itinerary(legs, end: end)).refresh(search(plan([itinerary([leg("BUS", "1")])])).itineraries[0])
    }

    func testConnections() async throws {
        let onTime = live("RE2 (5)", ("08:20", "09:00"), ("08:20", "09:00"))
        func problems(arrival: String, realTime: Bool = true) async throws -> [JourneyProblem] {
            try await journey([
                live("RE1", ("08:00", "08:10"), ("08:00", arrival), realTime: realTime), transferWalk, onTime,
            ]).problems
        }
        let punctual = try await problems(arrival: "08:12")
        let tight = try await problems(arrival: "08:17")
        let missed = try await problems(arrival: "08:21")
        XCTAssertEqual(punctual, [])
        XCTAssertEqual(tight, [.tightConnection(line: "RE2", station: "Umstieg", minutes: 3)])
        XCTAssertEqual(missed, [.missedConnection(line: "RE2", station: "Umstieg")])
    }

    func testCancellationAlertsAndTracks() async throws {
        let extra = #""cancelled":true,"alerts":[{"headerText":"Bauarbeiten","descriptionText":"Bis März"},{"headerText":"Bauarbeiten","descriptionText":"Bis März"}],"#
        let result = try await journey([live("RE1", ("08:00", "08:10"), ("08:03", "08:14"), extra: extra)])
        XCTAssertEqual(result.problems, [.cancelled(line: "RE1")])
        XCTAssertEqual(result.alerts.map(\.title), ["Bauarbeiten"])
        XCTAssertEqual(result.departureDelay, 3)
        XCTAssertEqual(result.arrivalDelay, 4)
        XCTAssertEqual(result.legs[0].from.displayTrack, "16")
        XCTAssertEqual(result.legs[0].from.formerTrack, "12")
        XCTAssertEqual(result.legs[0].to.displayTrack, "2")
        XCTAssertNil(result.legs[0].to.formerTrack)
    }

    // MARK: Mitteilungen

    func testReleasedIC() async throws {
        func ic(_ name: String, number: String, agency: String, mode: String = "REGIONAL_RAIL") -> String {
            leg(mode, name, agency: agency)
                .replacingOccurrences(of: "\"duration\"", with: "\"tripShortName\":\"\(number)\",\"duration\"")
        }
        let released = "DB Fernverkehr (Codesharing)"
        let page = try await search(plan([
            itinerary([ic("IC56 (52432)", number: "052432", agency: released)]),
            itinerary([ic("IC 2432", number: "IC 2432", agency: "DB Fernverkehr AG", mode: "LONG_DISTANCE")]),
            itinerary([ic("IC56 (52432)", number: "052432", agency: "DB Fernverkehr AG")]),
            itinerary([ic("ICE33 (51033)", number: "051033", agency: released)]),
            itinerary([ic("IC 2432", number: "052432", agency: released, mode: "LONG_DISTANCE")]),
        ]))
        XCTAssertEqual(page.itineraries.map { $0.legs[0].lineName }, ["IC 2432"])
        XCTAssertEqual(TicketRules.hints(for: page.itineraries[0]), [.releasedIC(line: "IC 2432")])

        let unnumbered = try await search(plan([itinerary([ic("IC87 (x)", number: "x", agency: released)])]))
        XCTAssertEqual(unnumbered.itineraries.map { $0.legs[0].lineName }, ["IC87 (x)"])
    }

    func testReleasedICGetsLiveData() async throws {
        func t(_ s: String) -> String { "\"2026-12-27T\(s):00Z\"" }
        func stop(_ name: String, _ arrival: (String, String)?, _ departure: (String, String)?, track: String) -> String {
            var fields = ["\"name\":\"\(name)\",\"lat\":53,\"lon\":8,\"track\":\"\(track)\""]
            if let arrival { fields.append("\"scheduledArrival\":\(t(arrival.0)),\"arrival\":\(t(arrival.1))") }
            if let departure { fields.append("\"scheduledDeparture\":\(t(departure.0)),\"departure\":\(t(departure.1))") }
            return "{" + fields.joined(separator: ",") + "}"
        }
        // Freigegeben ist nur Bremen–Emden, der Zug kommt aus Hannover und fährt weiter.
        let train = """
        {"mode":"LONG_DISTANCE","displayName":"IC 2432","tripShortName":"IC 2432","agencyName":"DB Fernverkehr AG",
         "duration":1,"realTime":true,"cancelled":false,
         "startTime":\(t("07:00")),"endTime":\(t("10:00")),"scheduledStartTime":\(t("07:00")),"scheduledEndTime":\(t("10:00")),
         "from":\(stop("Hannover", nil, ("07:00", "07:00"), track: "12")),
         "intermediateStops":[\(stop("Bremen", ("08:15", "08:25"), ("08:20", "08:30"), track: "3")),
           \(stop("Oldenburg", ("08:40", "08:52"), ("08:41", "08:53"), track: "7")),
           \(stop("Emden", ("09:00", "09:12"), ("09:05", "09:15"), track: "5"))],
         "to":\(stop("Norddeich", ("10:00", "10:10"), nil, track: "1"))}
        """
        let trip = itinerary([train])
        let ic = live("IC56 (52432)", ("08:20", "09:00"), ("08:20", "09:00"), realTime: false,
                      extra: "\"tripShortName\":\"052432\",\"agencyName\":\"DB Fernverkehr (Codesharing)\",")
        let walkBefore = live("", ("08:15", "08:20"), ("08:15", "08:20"), realTime: false)
            .replacingOccurrences(of: "REGIONAL_RAIL", with: "WALK")
        let walkAfter = live("", ("09:00", "09:10"), ("09:00", "09:10"), realTime: false)
            .replacingOccurrences(of: "REGIONAL_RAIL", with: "WALK")
        let planned = itinerary([walkBefore, ic, walkAfter], start: "2026-12-27T08:15:00Z", end: "2026-12-27T09:10:00Z")
        func entry(_ name: String, _ time: String, _ id: String, live: Bool) -> String {
            "{\"displayName\":\"\(name)\",\"tripId\":\"\(id)\",\"realTime\":\(live),\"place\":{\"scheduledDeparture\":\(t(time))}}"
        }
        let base = try await search(plan([planned])).itineraries[0]

        func refresh(_ entries: [String], tripStatus: Int = 200) async throws -> Itinerary {
            let api = TransitClient(userAgent: "Test/1 (x)") { request in
                let url = request.url!.absoluteString
                if url.contains("v5/stoptimes") {
                    XCTAssertTrue(url.contains("time=2026-12-27T08:20:00Z") && url.contains("mode=LONG_DISTANCE"), url)
                    return (Data("{\"stopTimes\":[\(entries.joined(separator: ","))]}".utf8), 200)
                }
                if url.contains("v5/trip") {
                    XCTAssertTrue(url.contains("tripId=richtig&"), url)
                    return (Data(trip.utf8), tripStatus)
                }
                return (Data(planned.utf8), 200)
            }
            return try await api.refresh(base)
        }

        let entries = [
            entry("IC 2432", "08:20", "ohne-live", live: false), entry("IC 2430", "08:20", "anderer", live: true),
            entry("IC 2432", "10:20", "später", live: true), entry("IC 2432", "08:20", "richtig", live: true),
        ]
        let fresh = try await refresh(entries)
        let leg = fresh.legs[1]
        XCTAssertEqual([leg.departureDelayMinutes, leg.arrivalDelayMinutes], [10, 12])
        XCTAssertEqual([leg.from.name, leg.to.name, leg.from.track, leg.to.track], ["Bremen", "Emden", "3", "5"])
        XCTAssertEqual(leg.intermediateStops?.map(\.name), ["Oldenburg"])
        XCTAssertTrue(leg.realTime)
        XCTAssertTrue(TicketRules.isCovered(fresh))
        XCTAssertEqual(leg.lineName, "IC 2432")
        XCTAssertEqual(fresh.startTime, date("2026-12-27T08:25:00Z"))
        XCTAssertEqual(fresh.endTime, date("2026-12-27T09:22:00Z"))
        XCTAssertEqual(fresh.leaveTime, date("2026-12-27T08:20:00Z"))
        XCTAssertEqual(fresh.problems, [])

        // Ohne passenden Zug bleibt der Plan, bei einem Fehler gilt die Aktualisierung als gescheitert.
        let unmatched = try await refresh([entries[1], entries[2]])
        XCTAssertEqual(unmatched.legs[1].startTime, date("2026-12-27T08:20:00Z"))
        do {
            _ = try await refresh(entries, tripStatus: 500)
            XCTFail("Fehler erwartet")
        } catch { XCTAssertEqual(error as? TransitError, .server(status: 500)) }
    }

    func testStopAccess() async throws {
        func check(
            _ start: Location, _ access: StopAccess, egress: StopAccess = StopAccess(),
            to end: Location? = nil, cursor: String? = nil, expected: String
        ) async throws {
            let done = expectation(description: "Anfrage")
            let api = client(plan([])) { request in
                let url = request.url!.absoluteString
                XCTAssertTrue(url.contains(expected + "&"), url)
                done.fulfill()
            }
            _ = try await api.journeys(
                from: start, to: end ?? location(), time: .departure(.now),
                access: access, egress: egress, cursor: cursor)
            await fulfillment(of: [done], timeout: 1)
        }
        func walk(_ meters: Int) -> StopAccess { StopAccess(walkRadius: StopRadius(meters: meters)) }
        let bike = StopAccess(byBike: true, bikeRadius: StopRadius(meters: 10_000))
        try await check(location(), walk(0), expected: "preTransitModes=WALK&maxPreTransitTime=0")
        try await check(location(type: "ADDRESS"), walk(0), expected: "maxPreTransitTime=450")
        try await check(location(), walk(3000), cursor: "c", expected: "maxPreTransitTime=2700")
        try await check(location(), bike, cursor: "c", expected: "preTransitModes=BIKE&maxPreTransitTime=2500")

        try await check(location(), bike, expected: "postTransitModes=WALK&maxPostTransitTime=900")
        try await check(
            location(), walk(0), egress: bike, cursor: "c",
            expected: "maxPreTransitTime=0&postTransitModes=BIKE&maxPostTransitTime=2500")
        try await check(
            location(), walk(0), egress: walk(0), to: location(type: "ADDRESS"), expected: "maxPostTransitTime=450")
    }

    func testRadiusIsKeptPerMode() throws {
        var access = StopAccess()
        XCTAssertTrue(access.choices.contains(access.radius))
        access.radius = StopRadius(meters: 500)
        access.byBike = true
        XCTAssertTrue(access.choices.contains(access.radius))
        access.radius = StopRadius(meters: 10_000)
        let saved = try JSONDecoder().decode(StopAccess.self, from: JSONEncoder().encode(access))
        XCTAssertEqual(saved.radius.meters, 10_000)
        access.byBike = false
        XCTAssertEqual(access.radius.meters, 500)
    }

    func testWayToFirstStop() async throws {
        let train = live("RE1", ("08:20", "09:00"), ("08:20", "09:00"))
        let ride = transferWalk.replacingOccurrences(of: "WALK", with: "BIKE")
        let near = try await search(plan([itinerary([transferWalk, train])])).itineraries[0]
        let direct = try await search(plan([itinerary([train])])).itineraries[0]
        let bike = try await search(plan([itinerary([ride, train])])).itineraries[0]
        XCTAssertEqual(near.wayToFirstStop?.stop, "Umstieg")
        XCTAssertEqual(near.wayToFirstStop?.seconds, 300)
        XCTAssertEqual(near.wayToFirstStop?.byBike, false)
        XCTAssertNil(direct.wayToFirstStop)

        XCTAssertEqual(bike.wayToFirstStop?.byBike, true)
        XCTAssertEqual(bike.transitLegs.map(\.lineName), ["RE1"])
        XCTAssertEqual(bike.leaveTime, date("2026-12-27T08:15:00Z"))
        XCTAssertEqual(bike.walk(at: 0).title, "Mit dem Rad zu Z")
        XCTAssertEqual(
            bike.walk(at: 0).directionsURL?.absoluteString,
            "https://maps.apple.com/directions?destination=50.0,10.0&mode=cycling")
    }

    func testWayFromLastStop() async throws {
        let train = live("RE1", ("08:00", "08:10"), ("08:00", "08:10"))
        let ride = transferWalk.replacingOccurrences(of: "WALK", with: "BIKE")
        var trips: [Itinerary] = []
        for legs in [[train, ride], [train, transferWalk], [ride, train]] {
            trips += try await search(plan([itinerary(legs)])).itineraries
        }
        XCTAssertEqual(trips.map { $0.wayFromLastStop?.byBike }, [true, false, nil])
        XCTAssertEqual(trips[0].wayFromLastStop?.seconds, 300)
        XCTAssertEqual(trips[0].wayFromLastStop?.stop, "Z")
        XCTAssertNil(trips[0].wayToFirstStop)
        XCTAssertEqual(trips[0].walk(at: 1).title, "Mit dem Rad zum Ziel")
        XCTAssertTrue(trips[0].walk(at: 1).directionsURL!.absoluteString.hasSuffix("&mode=cycling"))
        XCTAssertEqual(trips[1].walk(at: 1).title, "Zu Fuß zum Ziel")
        XCTAssertEqual(trips[0].longestWait, 0)
        XCTAssertEqual(trips[0].problems, [])
    }

    func testWaitLimit() async throws {
        func trip(_ departure: String, walk: Bool = false) -> String {
            let first = live("RE1", ("08:00", "08:10"), ("08:00", "08:10"))
            let second = live("RE2", (departure, "11:00"), (departure, "11:00"))
            return itinerary([first] + (walk ? [transferWalk] : []) + [second], end: "2026-12-27T11:00:00Z")
        }
        // Ankunft 08:10; genau 60 Minuten sind noch erlaubt, der Fußweg (5 Min.) zählt nicht als Warten.
        let page = try await search(plan([trip("09:10"), trip("09:11"), trip("09:15", walk: true), trip("09:16", walk: true)]))
        XCTAssertEqual(page.itineraries.map { $0.longestWait / 60 }, [60, 61, 60, 61])
        XCTAssertEqual(page.itineraries.map(WaitLimit.standard.allows), [true, false, true, false])
        XCTAssertTrue(page.itineraries.allSatisfy(WaitLimit(minutes: nil).allows))
        XCTAssertTrue(WaitLimit.choices.contains(.standard))

        for limit in WaitLimit.choices {
            XCTAssertEqual(try JSONDecoder().decode(WaitLimit.self, from: JSONEncoder().encode(limit)), limit)
        }
    }

    func testClockIsGermanTime() {
        XCTAssertEqual(date("2026-12-27T08:05:00Z").clock, "09:05")
        XCTAssertEqual(date("2026-07-01T22:30:00Z").clock, "00:30")
    }

    func testPushServerAddress() async throws {
        func address(_ text: String) -> String? { PushServerClient.address(from: text)?.absoluteString }
        XCTAssertEqual(address(" ha.example.org/api/nahweg/ "), "https://ha.example.org/api/nahweg")
        XCTAssertEqual(address("https://push.example.org"), "https://push.example.org")
        XCTAssertNil(address("http://push.example.org"))
        XCTAssertNil(address(""))

        func check(_ text: String, status: Int = 200) async throws -> Bool {
            try await PushServerClient(baseURL: URL(string: "https://x.y")!) { _ in (Data(text.utf8), status) }.check()
        }
        let ready = try await check("ok"), waiting = try await check("ok, ohne Apple-Schlüssel")
        XCTAssertTrue(ready)
        XCTAssertFalse(waiting)
        for (text, status) in [("<html>", 200), ("", 502)] {
            do { _ = try await check(text, status: status); XCTFail("Fehler erwartet") } catch {}
        }
    }

    func testPushRegistration() async throws {
        let trip = try await journey([live("RE1", ("08:20", "08:40"), ("08:20", "08:40"))])
        let now = date("2026-12-27T07:00:00Z")
        var registration = PushRegistration(
            deviceToken: String(repeating: "a1", count: 32), sandbox: true,
            journey: TrackedJourney(trip, leadMinutes: 5, at: now))
        XCTAssertTrue(registration.isValid(at: now))
        XCTAssertFalse(registration.isValid(at: date("2026-12-28T07:00:00Z")))

        let id = UUID()
        let sent = registration
        let client = PushServerClient(baseURL: URL(string: "https://push.example/x")!) { request in
            XCTAssertEqual(request.url?.absoluteString, "https://push.example/x/v1/journeys/\(id.uuidString)")
            if request.httpMethod == "PUT" {
                let decoded = try PushRegistration.decoder.decode(PushRegistration.self, from: request.httpBody ?? Data())
                XCTAssertEqual(decoded.journey, sent.journey)
            }
            return (Data(), request.httpMethod == "PUT" ? 204 : 500)
        }
        try await client.register(registration, id: id)
        do {
            try await client.unregister(id: id)
            XCTFail("Fehler erwartet")
        } catch { XCTAssertEqual(error as? TransitError, .server(status: 500)) }

        registration.deviceToken = "../../x"
        XCTAssertFalse(registration.isValid(at: now))
    }

    func testReminders() async throws {
        let walk = transferWalk // 5 Minuten
        let trip = try await journey([
            walk, live("RE1 (5)", ("08:20", "08:40"), ("08:22", "08:42")),
            walk, live("RE2", ("08:50", "09:30"), ("08:50", "09:30")),
        ], end: "2026-12-27T09:30:00Z")
        var tracked = TrackedJourney(trip, leadMinutes: 10, at: date("2026-12-27T07:00:00Z"))
        let all = tracked.reminders(at: date("2026-12-27T07:00:00Z"))
        XCTAssertEqual(all.map(\.id), ["aufbruch", "ausstieg-0", "ausstieg-1"])
        XCTAssertEqual(all.map(\.date), [
            date("2026-12-27T08:07:00Z"), date("2026-12-27T08:39:00Z"), date("2026-12-27T09:27:00Z"),
        ])
        XCTAssertEqual(all[0].message.title, "In 10 Min. aufbrechen")
        XCTAssertTrue(all[0].message.body.hasPrefix("RE1 um "), all[0].message.body)
        XCTAssertEqual(tracked.reminders(at: date("2026-12-27T08:30:00Z")).map(\.id), ["ausstieg-0", "ausstieg-1"])
        tracked.leadMinutes = 0
        XCTAssertEqual(tracked.reminders(at: date("2026-12-27T07:00:00Z"))[0].date, date("2026-12-27T08:17:00Z"))

        let stored = try JSONDecoder().decode(TrackedJourney.self, from: JSONEncoder().encode(tracked))
        XCTAssertEqual(stored, tracked)
        XCTAssertFalse(tracked.isOver(at: date("2026-12-27T09:40:00Z")))
        XCTAssertTrue(tracked.isOver(at: date("2026-12-27T09:46:00Z")))
    }

    func testChangeMessages() async throws {
        func trip(_ start: String, _ end: String, extra: String = "", track: String = "16") async throws -> Itinerary {
            try await journey([live("RE1", ("08:20", "08:40"), (start, end), extra: extra)
                .replacingOccurrences(of: #""track":"16""#, with: "\"track\":\"\(track)\"")])
        }
        let now = date("2026-12-27T08:00:00Z")
        var tracked = TrackedJourney(try await trip("08:20", "08:40"), leadMinutes: 5, at: now)
        func check(_ new: Itinerary, at time: Date? = nil, _ expected: [String], line: UInt = #line) {
            XCTAssertEqual(tracked.update(with: new, at: time ?? now).map(\.title), expected, line: line)
        }

        // Kleine Schritte summieren sich, gemeldet wird einmal.
        check(try await trip("08:22", "08:42"), [])
        check(try await trip("08:24", "08:44"), ["RE1: 4 Min. später"])
        check(try await trip("08:25", "08:45"), [])
        check(try await trip("08:25", "08:45", track: "3"), ["Gleiswechsel: Gleis 3"])
        check(try await trip("08:25", "08:45", track: "3"), [])
        check(try await trip("08:20", "08:40", track: "3"), ["RE1 wieder pünktlich"])
        // Nach der Abfahrt zählt nur noch die Ankunft.
        let riding = date("2026-12-27T08:30:00Z")
        check(try await trip("08:20", "08:46", track: "4"), at: riding, ["Neue Ankunftszeit"])
        let cancelled = try await trip("08:20", "08:46", extra: #""cancelled":true,"#)
        check(cancelled, at: riding, ["Verbindung gefährdet"])
        check(cancelled, at: riding, [])
        XCTAssertEqual(tracked.reminders(at: riding), [])
    }

    func testReminderIsNotLostWhenDelayShrinks() async throws {
        let late = try await journey([live("RE1", ("08:20", "08:40"), ("08:40", "09:00"))])
        let onTime = try await journey([live("RE1", ("08:20", "08:40"), ("08:20", "08:40"))])
        var tracked = TrackedJourney(late, leadMinutes: 10, at: date("2026-12-27T08:00:00Z"))
        let messages = tracked.update(with: onTime, at: date("2026-12-27T08:12:00Z"))
        XCTAssertEqual(messages.map(\.title), ["RE1 wieder pünktlich", "Zeit zum Aufbrechen"])
    }

    func testIntermediateStopTimes() async throws {
        let stop = #"""
        "intermediateStops":[{"name":"Brake","lat":52,"lon":8.6,
         "scheduledArrival":"2026-12-27T08:04:00Z","arrival":"2026-12-27T08:34:00Z",
         "scheduledDeparture":"2026-12-27T08:05:00Z","departure":"2026-12-27T08:35:00Z"}],
        """#
        let result = try await journey([live("RE78", ("08:00", "08:10"), ("08:30", "08:40"), extra: stop)])
        let brake = try XCTUnwrap(result.legs[0].intermediateStops?.first)
        XCTAssertEqual(brake.expectedTime, date("2026-12-27T08:35:00Z"))
        XCTAssertEqual(brake.plannedTime, date("2026-12-27T08:05:00Z"))
    }

    func testTrackNumbers() throws {
        func place(_ stop: String, planned: String, now: String? = nil) throws -> Place {
            try JSONDecoder().decode(Place.self, from: Data(
                #"{"name":"X","lat":50,"lon":10,"stopId":"\#(stop)","scheduledTrack":"\#(planned)","track":"\#(now ?? planned)"}"#.utf8))
        }
        let herford = "de-DELFI_de:05758:1380:94:96"
        XCTAssertEqual(try place(herford, planned: "96").displayTrack, "6")
        XCTAssertEqual(try place(herford, planned: "96", now: "94").formerTrack, "6")
        XCTAssertNil(try place(herford, planned: "96", now: "6").formerTrack)
        XCTAssertEqual(try place("de-DELFI_de:05774:1:92:G2", planned: "G2").displayTrack, "2")
        // Außerhalb der Region bleiben die Nummern unverändert.
        XCTAssertEqual(try place("de-DELFI_de:05913:10:93:16", planned: "16").displayTrack, "16")
        XCTAssertEqual(try place("de-DELFI_de:08111:6115:1:101", planned: "101").displayTrack, "101")
        XCTAssertNil(try place("de-DELFI_de:05711:5500:82:82", planned: "82", now: "82").displayTrack)
        XCTAssertNil(try place("de-DELFI_de:05758:1380:71:76", planned: "76").displayTrack)
        XCTAssertEqual(try place("de-DELFI_de:09162:6:40:82", planned: "82").displayTrack, "82")
        XCTAssertEqual(try place("de-DELFI_de:09162:1:1:91", planned: "91").displayTrack, "91")
        XCTAssertNil(try place("de-DELFI_de:09162:5:47:88", planned: "88", now: "8").formerTrack)
    }

    func testRefreshWindowAndStableIdentity() async throws {
        let planned = try await journey([live("RE1", ("08:00", "08:10"), ("08:00", "08:10"))])
        let late = try await journey([live("RE1", ("08:00", "08:10"), ("08:09", "08:20"))])
        XCTAssertEqual(planned.id, late.id)
        XCTAssertTrue(planned.isWorthRefreshing(at: date("2026-12-27T07:00:00Z")))
        XCTAssertFalse(planned.isWorthRefreshing(at: date("2026-12-27T03:00:00Z")))
        XCTAssertFalse(planned.isWorthRefreshing(at: date("2026-12-27T10:00:00Z")))
    }

    // MARK: Karte

    func testNearbyPlaces() async throws {
        func stop(_ name: String, lat: Double, _ modes: String) -> String {
            #"{"type":"STOP","id":"\#(name)\#(lat)","name":"\#(name)","lat":\#(lat),"lon":10,"modes":[\#(modes)]}"#
        }
        let stops = "[" + [
            stop("Weiter weg", lat: 50.003, #""TRAM""#), stop("Nah", lat: 50.001, #""BUS""#),
            stop("Nah", lat: 50.0011, #""BUS""#), stop("Mitfahrbank", lat: 50, #""RIDE_SHARING""#),
            stop("Zu weit", lat: 50.1, #""BUS""#),
        ].joined(separator: ",") + "]"
        let address = #"[{"type":"ADDRESS","id":"","name":"Weg","street":"Weg","houseNumber":"7","lat":50.0005,"lon":10}]"#
        let api = TransitClient(userAgent: "t") { request in
            (Data((request.url!.absoluteString.contains("type=STOP") ? stops : address).utf8), 200)
        }

        let near = try await api.nearbyPlaces(lat: 50, lon: 10)
        XCTAssertEqual(near.stops.map(\.location.title), ["Nah", "Weiter weg"])
        XCTAssertEqual(near.stops[0].meters, 111)
        XCTAssertEqual(near.point.title, "Weg 7")
        XCTAssertEqual(near.point.queryValue, "50.0,10.0") // der Punkt selbst, nicht die Adresse

        let remote = try await api.nearbyPlaces(lat: 50.01, lon: 10)
        XCTAssertEqual(remote.point.title, "Punkt auf der Karte")
    }

    // MARK: Lieblingsstrecken

    private func stop(_ id: String, _ name: String, lat: Double = 53.5) -> String {
        #"{"type":"STOP","id":"\#(id)","name":"\#(name)","lat":\#(lat),"lon":10,"country":"DE"}"#
    }

    private func decodeStop(_ id: String, _ name: String, lat: Double = 53.5) throws -> Location {
        try JSONDecoder().decode(Location.self, from: Data(stop(id, name, lat: lat).utf8))
    }

    @MainActor
    func testFavoritesArePersisted() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID())/f.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let a = Endpoint.place(try decodeStop("1", "A")), b = Endpoint.place(try decodeStop("2", "B"))

        let store = FavoriteRoutes(file: file)
        store.toggle(from: .currentPosition, to: a)
        store.toggle(from: a, to: b)
        store.toggle(from: b, to: a)
        store.move(from: 0, to: 3)
        XCTAssertEqual(FavoriteRoutes(file: file).routes, store.routes)
        XCTAssertEqual(store.routes.map(\.from.title), ["A", "B", "Aktueller Standort"])

        // Gleiche Haltestelle mit neuer ID gilt als gespeichert, der Rückweg ist eigenständig.
        let newA = try decodeStop("neu", "A", lat: 53.5005)
        XCTAssertTrue(store.contains(from: .place(newA), to: b))
        XCTAssertFalse(store.contains(from: a, to: .currentPosition))
        store.toggle(from: .place(newA), to: b)
        XCTAssertEqual(store.routes.count, 2)

        store.replace(try decodeStop("1", "A"), with: newA)
        XCTAssertEqual(FavoriteRoutes(file: file).routes.map(\.to), [.place(newA), .place(newA)])
        store.remove(store.routes[0])
        XCTAssertEqual(FavoriteRoutes(file: file).routes.count, 1)
    }

    @MainActor
    func testFrequentPlaces() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID())/o.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let start = date("2026-12-01T08:00:00Z")
        func day(_ n: Double) -> Date { start.addingTimeInterval(n * 86_400) }
        let a = try decodeStop("1", "A"), b = try decodeStop("2", "B")

        let places = FrequentPlaces(file: file)
        for n in 0..<4 { places.record(a, at: day(Double(n))) }
        places.record(b, at: day(4))
        places.record(.mapPoint(lat: 50, lon: 10), at: day(4))
        XCTAssertEqual(places.top(8, at: day(4)).map(\.title), ["A", "B"])
        XCTAssertEqual(places.top(1, at: day(4)).map(\.title), ["A"])

        // Wer umzieht, sieht nach einer Weile die neuen Orte zuerst.
        for n in 0..<3 { places.record(b, at: day(90 + Double(n))) }
        XCTAssertEqual(places.top(8, at: day(93)).map(\.title), ["B", "A"])

        // Neue ID derselben Haltestelle: kein doppelter Eintrag, neue ID gilt.
        places.record(try decodeStop("neu", "A"), at: day(94))
        let reloaded = FrequentPlaces(file: file)
        XCTAssertEqual(reloaded.top(8, at: day(94)).map(\.queryValue), ["2", "neu"])
        reloaded.remove(b)
        XCTAssertEqual(FrequentPlaces(file: file).top(8).map(\.title), ["A"])

        for n in 0..<60 { places.record(try decodeStop("x\(n)", "X\(n)"), at: day(95)) }
        XCTAssertEqual(places.top(100, at: day(95)).count, 50)
        XCTAssertTrue(places.top(100, at: day(95)).contains { $0.title == "X59" })
    }

    func testOutdatedStopIsLookedUpAgain() async throws {
        let empty = plan([])
        let found = "[" + [stop("falsch", "A", lat: 48), stop("neu", "A", lat: 53.501)].joined(separator: ",") + "]"
        let api = TransitClient(userAgent: "t") { request in
            let url = request.url!.absoluteString
            if url.contains("geocode") { return (Data((url.contains("text=A") ? found : "[]").utf8), 200) }
            return url.contains("=alt") ? (Data(), 404) : (Data(empty.utf8), 200)
        }
        let page = try await api.journeys(
            from: decodeStop("alt1", "A"), to: decodeStop("alt2", "Weg"), time: .departure(.now))
        XCTAssertEqual(page.from.queryValue, "neu")
        XCTAssertEqual(page.to.queryValue, "53.5,10.0") // nicht mehr auffindbar: per Koordinate
        XCTAssertEqual(page.to.title, "Weg")

        let renamed = try await api.journeys(
            from: decodeStop("alt1", "A Hauptbahnhof"), to: decodeStop("2", "B"), time: .departure(.now))
        XCTAssertEqual(renamed.from.queryValue, "neu")
    }

    func testErrors() async throws {
        for (body, status, expected) in [
            ("", 429, TransitError.rateLimited), ("", 500, .server(status: 500)), ("<html>", 200, .unreadableResponse),
        ] {
            do {
                _ = try await client(body, status: status).searchLocations("x")
                XCTFail("Fehler erwartet")
            } catch { XCTAssertEqual(error as? TransitError, expected) }
        }
        let offline = TransitClient(userAgent: "t") { _ in throw URLError(.notConnectedToInternet) }
        do {
            _ = try await offline.searchLocations("x")
            XCTFail("Fehler erwartet")
        } catch { XCTAssertEqual(error as? TransitError, .offline) }
    }

    func testLocationSearchKeepsGermanResults() async throws {
        let body = """
        [{"type":"STOP","id":"1","name":"Freiburg Hbf","lat":47.997,"lon":7.841,"tokens":[],"score":1,
          "areas":[{"name":"Freiburg","adminLevel":6,"matched":true,"default":true}]},
         {"type":"STOP","id":"2","name":"Fribourg","lat":46.803,"lon":7.151,"tokens":[],"areas":[],"score":1},
         {"type":"ADDRESS","id":"","name":"Weg","street":"Weg","houseNumber":"7","country":"DE",
          "lat":50.001,"lon":9,"tokens":[],"areas":[],"score":1},
         {"type":"ADDRESS","id":"","name":"Weg","street":"Weg","houseNumber":"7","country":"DE",
          "lat":50,"lon":9,"tokens":[],"areas":[],"score":1}]
        """
        let result = try await client(body).searchLocations("Frei")
        XCTAssertEqual(result.map(\.title), ["Freiburg Hbf", "Weg 7"])
        XCTAssertEqual(result[0].subtitle, "Freiburg")
    }
}
