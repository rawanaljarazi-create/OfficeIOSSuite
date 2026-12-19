import SwiftUI

@main
struct HexaSynthApp: App {
    var body: some Scene {
        WindowGroup {
            GrooveboxView()
                .preferredColorScheme(.dark)
        }
    }
}
