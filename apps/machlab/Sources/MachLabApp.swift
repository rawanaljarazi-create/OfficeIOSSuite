import SwiftUI

@main
struct MachLabApp: App {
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
            SystemView()
                .tabItem {
                    Label("System", systemImage: "cpu")
                }
            DyldView()
                .tabItem {
                    Label("dyld", systemImage: "shippingbox")
                }
            BinaryView()
                .tabItem {
                    Label("Binary", systemImage: "doc.text.magnifyingglass")
                }
            DataInspectorView()
                .tabItem {
                    Label("SQLite", systemImage: "cylinder.split.1x2")
                }
            CryptoView()
                .tabItem {
                    Label("Crypto", systemImage: "lock.shield")
                }
        }
        .tint(Color(red: 0.25, green: 0.85, blue: 0.72))
    }
}
