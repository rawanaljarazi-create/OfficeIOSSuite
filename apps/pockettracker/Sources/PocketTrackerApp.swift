import SwiftUI

@main
struct PocketTrackerApp: App {
    var body: some Scene {
        WindowGroup {
            TrackerView()
                .preferredColorScheme(.dark)
        }
    }
}
