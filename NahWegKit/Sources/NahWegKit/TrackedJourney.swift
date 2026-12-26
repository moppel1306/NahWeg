import Foundation

public struct JourneyMessage: Hashable, Sendable {
    public let title: String
    public let body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}

/// Vorab planbare Erinnerung zu einem festen Zeitpunkt.
public struct JourneyReminder: Hashable, Sendable {
    public let id: String
    public let date: Date
    public let message: JourneyMessage
}

/// Verbindung, zu der Mitteilungen gewünscht sind.
public struct TrackedJourney: Codable, Hashable, Sendable {
    public private(set) var itinerary: Itinerary
    /// Minuten zwischen Erinnerung und Aufbruch
    public var leadMinutes: Int
    public private(set) var updatedAt: Date
    /// Stand der letzten Mitteilung. Verglichen wird damit und nicht mit dem
    /// letzten Abruf, sonst blieben viele kleine Verspätungen unbemerkt.
    private var announced: Itinerary

    public init(_ itinerary: Itinerary, leadMinutes: Int, at now: Date = .now) {
        self.itinerary = itinerary
        self.leadMinutes = leadMinutes
        updatedAt = now
        announced = itinerary
    }

    /// Eine Viertelstunde nach der Ankunft endet die Begleitung.
    public func isOver(at now: Date = .now) -> Bool {
        now.timeIntervalSince(itinerary.endTime) > 15 * 60
    }

    public var leaveReminderDate: Date {
        itinerary.leaveTime.addingTimeInterval(-Double(leadMinutes) * 60)
    }

    // MARK: Geplante Erinnerungen

    public func reminders(at now: Date = .now) -> [JourneyReminder] {
        let legs = itinerary.transitLegs
        guard let first = legs.first, !itinerary.problems.contains(where: \.isSevere) else { return [] }

        var reminders = [JourneyReminder(id: "aufbruch", date: leaveReminderDate, message: leaveMessage(first))]
        for (index, leg) in legs.enumerated() where leg.endTime.timeIntervalSince(leg.startTime) >= 5 * 60 {
            let message = if index + 1 < legs.count {
                JourneyMessage(
                    title: "Gleich umsteigen in \(leg.to.name)",
                    body: "Weiter mit \(legs[index + 1].boardingText).")
            } else {
                JourneyMessage(
                    title: "Gleich aussteigen", body: "Ankunft in \(leg.to.name) um \(leg.endTime.clock) Uhr.")
            }
            reminders.append(JourneyReminder(
                id: "ausstieg-\(index)", date: leg.endTime.addingTimeInterval(-3 * 60), message: message))
        }
        return reminders.filter { $0.date > now }
    }

    private func leaveMessage(_ first: Leg) -> JourneyMessage {
        JourneyMessage(
            title: leadMinutes == 0 ? "Jetzt aufbrechen" : "In \(leadMinutes) Min. aufbrechen",
            body: "\(first.boardingText). Stand \(updatedAt.clock) Uhr.")
    }

    // MARK: Änderungen

    /// Übernimmt neue Daten und liefert, was davon eine Mitteilung wert ist.
    public mutating func update(with new: Itinerary, at now: Date = .now) -> [JourneyMessage] {
        let previousReminder = leaveReminderDate
        itinerary = new
        updatedAt = now

        var messages = problemMessages(at: now)
        let hasProblem = !messages.isEmpty
        if !hasProblem { messages += delayMessages(at: now) }
        messages += trackMessages(at: now)
        if !messages.isEmpty { announced = new }

        // Wird eine Verspätung aufgeholt, kann der Zeitpunkt der Erinnerung
        // zwischen zwei Abrufen verstreichen, ohne dass sie je erschienen ist.
        if let first = new.transitLegs.first, !new.problems.contains(where: \.isSevere),
           previousReminder > now, leaveReminderDate <= now, first.startTime > now {
            messages.append(JourneyMessage(title: "Zeit zum Aufbrechen", body: "\(first.boardingText)."))
        }
        return messages
    }

    private func problemMessages(at now: Date) -> [JourneyMessage] {
        guard itinerary.endTime > now else { return [] }
        // Ohne Minutenangabe vergleichen, sonst meldet sich ein knapper Umstieg bei jeder Änderung.
        let known = Set(announced.problems.map(\.kind))
        return itinerary.problems.filter { !known.contains($0.kind) }.map {
            JourneyMessage(title: $0.isSevere ? "Verbindung gefährdet" : "Knapper Umstieg", body: $0.text)
        }
    }

    private func delayMessages(at now: Date) -> [JourneyMessage] {
        guard let first = itinerary.transitLegs.first, let last = itinerary.transitLegs.last,
              let oldFirst = announced.transitLegs.first, let oldLast = announced.transitLegs.last
        else { return [] }

        if first.startTime > now, abs(first.startTime.timeIntervalSince(oldFirst.startTime)) >= 3 * 60 {
            let delay = first.departureDelayMinutes
            return [JourneyMessage(
                title: delay > 0 ? "\(first.shortLineName): \(delay) Min. später" : "\(first.shortLineName) wieder pünktlich",
                body: "Neue Abfahrt in \(first.from.name) um \(first.startTime.clock) Uhr, Ankunft um \(last.endTime.clock) Uhr.")]
        }
        if last.endTime > now, abs(last.endTime.timeIntervalSince(oldLast.endTime)) >= 5 * 60 {
            return [JourneyMessage(
                title: "Neue Ankunftszeit", body: "Ankunft in \(last.to.name) jetzt um \(last.endTime.clock) Uhr.")]
        }
        return []
    }

    private func trackMessages(at now: Date) -> [JourneyMessage] {
        zip(itinerary.transitLegs, announced.transitLegs).compactMap { leg, old in
            guard leg.startTime > now, !leg.isCancelled,
                  let track = leg.from.displayTrack, let oldTrack = old.from.displayTrack, track != oldTrack
            else { return nil }
            return JourneyMessage(
                title: "Gleiswechsel: Gleis \(track)",
                body: "\(leg.shortLineName) um \(leg.startTime.clock) Uhr fährt in \(leg.from.name) von Gleis \(track) statt \(oldTrack).")
        }
    }
}

public extension Itinerary {
    /// Aufbruch: Abfahrt des ersten Zugs abzüglich des Fußwegs dorthin.
    var leaveTime: Date {
        guard let first = transitLegs.first else { return startTime }
        let walk = legs.prefix { $0.isOwnWay }.reduce(0) { $0 + $1.duration }
        return first.startTime.addingTimeInterval(-Double(walk))
    }
}

public extension Date {
    /// Uhrzeit wie auf dem Bahnhof: immer deutsche Zeit, auch wenn der Server
    /// in UTC läuft oder das iPhone anders eingestellt ist.
    var clock: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .current
        let parts = calendar.dateComponents([.hour, .minute], from: self)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}

private extension Leg {
    /// "RE78 um 12:57 Uhr ab Herford, Gleis 6"
    var boardingText: String {
        let track = from.displayTrack.map { ", Gleis \($0)" } ?? ""
        return "\(shortLineName) um \(startTime.clock) Uhr ab \(from.name)\(track)"
    }
}

private extension JourneyProblem {
    var kind: String {
        switch self {
        case .cancelled(let line): "ausfall \(line)"
        case .missedConnection(let line, let station): "verpasst \(line) \(station)"
        case .tightConnection(let line, let station, _): "knapp \(line) \(station)"
        }
    }
}
