import Foundation

extension Date {
    var clock: String { formatted(date: .omitted, time: .shortened) }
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
