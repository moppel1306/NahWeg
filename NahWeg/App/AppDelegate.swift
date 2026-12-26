import UIKit

/// Nimmt entgegen, was iOS nur dem App-Delegate meldet.
final class AppDelegate: NSObject, UIApplicationDelegate {
    let tracker = JourneyTracker()

    func application(
        _ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        tracker.receive(deviceToken: deviceToken)
    }

    /// Stille Mitteilung des Servers: neue Zeiten laden und Erinnerungen anpassen.
    func application(
        _ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        await tracker.refresh()
        return .newData
    }
}
