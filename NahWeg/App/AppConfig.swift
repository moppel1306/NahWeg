import Foundation

enum AppConfig {
    /// Transitous verlangt in jeder Anfrage eine Kontaktmöglichkeit, zum
    /// Beispiel die Adresse des öffentlichen GitHub-Repositorys.
    /// Muss vor TestFlight und App Store gesetzt sein.
    static let contactURL: String? = nil

    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

    static var userAgent: String {
        "NahWeg/\(version)" + (contactURL.map { " (+\($0))" } ?? "")
    }
}
