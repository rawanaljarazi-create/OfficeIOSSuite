import SwiftUI

@main
struct WaveForgeApp: App {
    @StateObject private var engine = AudioDSPEngine()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(engine)
                .preferredColorScheme(.dark)
        }
    }
}
