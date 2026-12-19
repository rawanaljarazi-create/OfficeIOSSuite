import SwiftUI

@main
struct SignalForgeApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}

struct ContentView: View {
    var body: some View {
        TabView {
            SpectrumLabView()
                .tabItem { Label("Spectrum", systemImage: "waveform.path.ecg") }
            ToneGeneratorView()
                .tabItem { Label("Synth", systemImage: "tuningfork") }
            AcousticModemView()
                .tabItem { Label("FSK Modem", systemImage: "dot.radiowaves.left.and.right") }
            VibrationLabView()
                .tabItem { Label("Seismo", systemImage: "gyroscope") }
        }
        .tint(.cyan)
    }
}
