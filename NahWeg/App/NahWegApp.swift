import SwiftUI

@main
struct NahWegApp: App {
    @State private var search = JourneySearch()
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @Environment(\.scenePhase) private var scenePhase

    private var tracker: JourneyTracker { appDelegate.tracker }

    var body: some Scene {
        WindowGroup {
            SearchView()
                .environment(search)
                .environment(tracker)
                .task(id: scenePhase) {
                    if scenePhase == .active { await tracker.followWhileActive() }
                }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .background { tracker.scheduleBackgroundRefresh() }
        }
        .backgroundTask(.appRefresh(JourneyTracker.refreshTaskID)) {
            await tracker.refreshInBackground()
        }
    }
}
