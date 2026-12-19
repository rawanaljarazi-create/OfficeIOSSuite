import SwiftUI

@main
struct FluidLabApp: App {
    var body: some Scene {
        WindowGroup {
            FluidLabView()
                .preferredColorScheme(.dark)
        }
    }
}
