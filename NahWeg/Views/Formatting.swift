import Foundation
import NahWegKit

extension WaitLimit {
    var label: String { minutes.map { "\($0) Min." } ?? "unbegrenzt" }
}

extension StopRadius {
    var label: String {
        switch meters {
        case 0: "nur diese Haltestelle"
        case ..<1000: "\(meters) m"
        default: "\(meters / 1000) km"
        }
    }
}

extension StopAccess {
    /// "mit dem Rad bis 3 km"
    var label: String {
        radius.meters == 0 ? radius.label : "\(byBike ? "mit dem Rad" : "zu Fuß") bis \(radius.label)"
    }
}

extension Date {
    /// "12:57 Uhr, in 19 Min."
    func departureText(at now: Date) -> String {
        let seconds = Int(timeIntervalSince(now))
        let text = "\(clock) Uhr"
        switch seconds {
        case ..<(-60): return "\(text), schon abgefahren"
        case ..<60: return "\(text), jetzt"
        case ..<(12 * 3600): return "\(text), in \((seconds / 60 * 60).durationText)"
        default: return text
        }
    }
}

extension Int {
    /// Sekunden als "2 Std. 5 Min."
    var durationText: String {
        let minutes = Int((Double(self) / 60).rounded())
        let (hours, rest) = minutes.quotientAndRemainder(dividingBy: 60)
        if hours == 0 { return "\(rest) Min." }
        return rest == 0 ? "\(hours) Std." : "\(hours) Std. \(rest) Min."
    }

    var transferText: String {
        switch self {
        case 0: "Direkt"
        case 1: "1 Umstieg"
        default: "\(self) Umstiege"
        }
    }
}
