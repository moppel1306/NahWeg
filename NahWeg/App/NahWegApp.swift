import SwiftUI

@main
struct NahWegApp: App {
    @State private var search = JourneySearch()
    @State private var tracker = JourneyTracker()
    @Environment(\.scenePhase) private var scenePhase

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
