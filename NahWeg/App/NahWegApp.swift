import SwiftUI

@main
struct NahWegApp: App {
    @State private var search = JourneySearch()

    var body: some Scene {
        WindowGroup {
            SearchView()
                .environment(search)
        }
    }
}
