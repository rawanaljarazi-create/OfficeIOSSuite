import SwiftUI

@main
struct FluidFlowApp: App {
    var body: some Scene {
        WindowGroup {
            FluidContentView()
                .preferredColorScheme(.dark)
        }
    }
}
