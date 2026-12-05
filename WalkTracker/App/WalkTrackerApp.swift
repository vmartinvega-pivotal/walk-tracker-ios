import SwiftUI

@main
struct WalkTrackerApp: App {
    @StateObject private var tracker = WalkTrackerManager.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(tracker)
                .task {
                    await tracker.bootstrap()
                }
        }
    }
}
