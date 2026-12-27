import Foundation

/// Was mit dem Deutschlandticket fahrbar ist.
///
/// Die Regel ist bewusst streng: Fernverkehr fällt heraus, außer er ist in den
/// Fahrplandaten für Nahverkehrstickets freigegeben (`Leg.isReleasedIC`). Lieber
/// fehlt eine erlaubte Verbindung, als dass eine ungültige angezeigt wird.
public enum TicketRules {
    /// Wird als Filter an den Server geschickt.
    public static let allowedModes: [Mode] = [
        .regionalRail, .suburban, .subway, .tram, .bus, .ferry, .funicular,
    ]

    private static let accepted = Set(allowedModes + [.walk, .bike, .regionalFastRail])
    private static let railModes: Set<Mode> = [.regionalRail, .regionalFastRail, .suburban]
    private static let longDistancePrefixes: Set<String> = [
        "ICE", "IC", "EC", "ECE", "EN", "NJ", "RJ", "RJX", "TGV", "FLX", "ES", "WB", "DRF",
    ]
    /// Reine Fernverkehrsanbieter. In den Daten taucht etwa der Nachtzug von
    /// European Sleeper als Regionalzug auf.
    private static let longDistanceOperators = [
        "flix", "european sleeper", "db fernverkehr", "snälltåget", "snalltaget",
        "westbahn management", "regiojet", "nightjet", "urlaubs-express",
    ]
    /// Übliche Gattungen und Betreiberkürzel im deutschen Regionalverkehr.
    private static let regionalPrefixes: Set<String> = [
        "", "RE", "RB", "S", "IRE", "MEX", "FEX", "RS", "R", "RT", "TL", "TLX", "ALX", "ARV", "BRB", "BLB",
        "ERB", "ERX", "HLB", "ME", "MERERB", "MRB", "NBE", "NWB", "ODEG", "OPB", "OPX", "RRB", "SWE",
        "VBG", "VIA", "WFB", "AG", "AKN", "A", "EB", "EVB", "HZL", "NEB", "STB", "SBB", "SB",
    ]

    /// Zweite Prüfung nach dem Serverfilter, falls ein Datensatz einen Fernzug
    /// oder Fernbus fälschlich als Nahverkehr führt.
    public static func isCovered(_ leg: Leg) -> Bool {
        guard accepted.contains(leg.mode) else { return false }
        if leg.isReleasedIC { return true }
        let agency = leg.agencyName?.lowercased() ?? ""
        if longDistanceOperators.contains(where: agency.contains) { return false }
        guard railModes.contains(leg.mode) else { return true }
        return ![leg.displayName, leg.routeShortName, leg.tripShortName]
            .compactMap { $0 }
            .contains { longDistancePrefixes.contains(linePrefix($0)) }
    }

    public static func isCovered(_ itinerary: Itinerary) -> Bool {
        itinerary.legs.allSatisfy(isCovered)
    }

    /// Hinweise auf Abschnitte, bei denen die Gültigkeit nicht sicher ist.
    public static func hints(for itinerary: Itinerary) -> [TicketHint] {
        var hints: [TicketHint] = []
        let transit = itinerary.transitLegs

        let abroad = transit
            .flatMap { [$0.from] + ($0.intermediateStops ?? []) + [$0.to] }
            .first { !GermanyBorder.contains(lat: $0.lat, lon: $0.lon) }
        if let abroad { hints.append(.abroad(stop: abroad.name)) }
        if let released = transit.first(where: \.isReleasedIC) {
            hints.append(.releasedIC(line: released.shortLineName))
        }
        if let unknown = transit.first(where: {
            !$0.isReleasedIC && railModes.contains($0.mode) && !regionalPrefixes.contains(linePrefix($0.lineName))
        }) {
            hints.append(.unknownTrain(line: unknown.lineName))
        }
        if transit.contains(where: { $0.mode == .ferry }) { hints.append(.ferry) }
        if transit.contains(where: { $0.mode == .funicular }) { hints.append(.funicular) }
        return hints
    }

    /// "ICE 703" -> "ICE", "RE5" -> "RE"
    private static func linePrefix(_ name: String) -> String {
        String(name.trimmingCharacters(in: .whitespaces).uppercased().prefix { $0.isLetter })
    }
}

public enum TicketHint: Hashable, Sendable {
    case abroad(stop: String)
    case unknownTrain(line: String)
    case releasedIC(line: String)
    case ferry
    case funicular

    public var text: String {
        switch self {
        case .abroad(let stop):
            "Die Fahrt führt über „\(stop)“, vermutlich außerhalb Deutschlands. Dort gilt das Ticket nur auf einzelnen Strecken."
        case .unknownTrain(let line):
            "„\(line)“ ist keine bekannte Nahverkehrsgattung. Prüfe, ob das Ticket in diesem Zug gilt."
        case .releasedIC(let line):
            "\(line) ist laut Fahrplandaten auf diesem Abschnitt für Nahverkehrstickets freigegeben, nur in der 2. Klasse. Prüfe das vor der Fahrt bei der Bahn. Verspätungen dieses Zuges kennt die App nicht."
        case .ferry:
            "Enthält eine Fähre. Das Ticket gilt nur auf Fähren, die zum Nahverkehr gehören."
        case .funicular:
            "Enthält eine Standseilbahn. Ob das Ticket dort gilt, hängt vom Betreiber ab."
        }
    }
}
