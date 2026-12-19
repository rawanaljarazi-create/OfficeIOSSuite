import SwiftUI

@main
struct PixelTrackerApp: App {
    var body: some Scene {
        WindowGroup {
            TrackerView()
        }
    }
}

private let channelNames = ["PULSE 1", "PULSE 2", "BASS TRI", "NOISE DRM"]
private let channelColors: [Color] = [.cyan, .purple, .green, .orange]
private let pentatonicCycle: [[Int]] = [
    [0, 69, 72, 74, 76, 79, 81, 84],
    [0, 57, 60, 62, 64, 67, 69, 72],
    [0, 45, 48, 50, 52, 55, 57, 60],
    [0, 1, 2, 3],
]
private let noteNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

private func labelForCell(channel: Int, value: Int) -> String {
    if value == 0 { return "·" }
    if channel == 3 {
        switch value {
        case 1: return "BD"
        case 2: return "SD"
        default: return "HH"
        }
    }
    let name = noteNames[value % 12]
    let oct = (value / 12) - 1
    return "\(name)\(oct)"
}

struct TrackerView: View {
    @StateObject private var engine = ChiptuneEngine()
    @State private var selectedPresetId = trackerPresets[0].id
    private let uiTimer = Timer.publish(every: 0.04, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                // Live Oscilloscope
                Canvas { ctx, size in
                    let bg = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 12)
                    ctx.fill(bg, with: .color(Color(red: 0.05, green: 0.07, blue: 0.13)))

                    var path = Path()
                    let samples = engine.scopeSamples
                    let stepX = size.width / CGFloat(max(1, samples.count - 1))
                    let midY = size.height * 0.5
                    for (i, s) in samples.enumerated() {
                        let pt = CGPoint(x: CGFloat(i) * stepX, y: midY - CGFloat(s) * midY * 0.85)
                        if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                    }
                    ctx.stroke(path, with: .color(.cyan), lineWidth: 2)
                }
                .frame(height: 76)
                .padding(.horizontal)

                // Transport & Controls
                HStack(spacing: 10) {
                    Button(engine.isPlaying ? "Stop" : "Play") {
                        engine.togglePlay()
                    }
                    .buttonStyle(.borderedProminent)

                    Menu("Presets") {
                        ForEach(trackerPresets) { p in
                            Button(p.name) {
                                selectedPresetId = p.id
                                engine.loadPreset(p)
                            }
                        }
                    }
                    .buttonStyle(.bordered)

                    Button("Clear") { engine.clearPattern() }
                        .buttonStyle(.bordered)

                    Spacer()
                    Text("\(Int(engine.bpm)) BPM")
                        .font(.caption.monospaced().bold())
                }
                .padding(.horizontal)

                HStack(spacing: 12) {
                    Slider(value: $engine.bpm, in: 80...180, step: 1)
                    Picker("Duty", selection: $engine.duty) {
                        Text("12%").tag(0.125)
                        Text("25%").tag(0.25)
                        Text("50%").tag(0.5)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 145)
                }
                .padding(.horizontal)

                // 4-Channel 16-Step Pattern Grid
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(0..<4, id: \.self) { ch in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(channelNames[ch])
                                        .font(.caption.monospaced().bold())
                                        .foregroundStyle(channelColors[ch])
                                    Spacer()
                                    Button(engine.muted[ch] ? "MUTED" : "ON") {
                                        engine.muted[ch].toggle()
                                    }
                                    .font(.caption2.monospaced().bold())
                                    .foregroundStyle(engine.muted[ch] ? .secondary : channelColors[ch])
                                }

                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 4) {
                                    ForEach(0..<16, id: \.self) { step in
                                        let val = engine.pattern[ch][step]
                                        let isNow = engine.isPlaying && engine.activeStep == step
                                        Button {
                                            cycleCell(channel: ch, step: step)
                                        } label: {
                                            Text(labelForCell(channel: ch, value: val))
                                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                                .frame(maxWidth: .infinity, minHeight: 30)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 6)
                                                        .fill(val > 0 ? channelColors[ch].opacity(isNow ? 0.85 : 0.35) : Color.secondary.opacity(isNow ? 0.3 : 0.12))
                                                )
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 6)
                                                        .stroke(isNow ? Color.white : Color.clear, lineWidth: 1.5)
                                                )
                                                .foregroundStyle(val > 0 ? .primary : .secondary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(10)
                            .background(Color.secondary.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(.horizontal)
                }
            }
            .navigationTitle("PixelTracker")
            .navigationBarTitleDisplayMode(.inline)
            .onReceive(uiTimer) { _ in
                if engine.isPlaying { engine.refreshUI() }
            }
        }
    }

    private func cycleCell(channel: Int, step: Int) {
        let cycle = pentatonicCycle[channel]
        let cur = engine.pattern[channel][step]
        if let idx = cycle.firstIndex(of: cur) {
            engine.pattern[channel][step] = cycle[(idx + 1) % cycle.count]
        } else {
            engine.pattern[channel][step] = cycle[1]
        }
    }
}
