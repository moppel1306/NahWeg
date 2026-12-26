import Foundation

enum AppConfig {
    /// Transitous verlangt in jeder Anfrage eine Kontaktmöglichkeit, zum
    /// Beispiel die Adresse des öffentlichen GitHub-Repositorys.
    /// Das Repository muss dafür vor TestFlight und App Store öffentlich sein.
    static let contactURL = "https://github.com/moppel1306/NahWeg"

    /// Adresse des Push-Servers, zum Beispiel "https://push.example.org".
    /// `nil` schaltet Push ab. Einrichtung: siehe Server/README.md.
    static let pushServer: URL? = nil

    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

    static var userAgent: String {
        "NahWeg/\(version) (+\(contactURL))"
    }
}
