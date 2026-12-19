import SwiftUI

struct ContentView: View {
    @StateObject private var engine = SynthEngine()

    private let trackColors: [Color] = [.orange, .pink, .cyan, .yellow]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Presets & Transport
                    HStack(spacing: 10) {
                        Button(action: { engine.togglePlay() }) {
                            Label(engine.isPlaying ? "Stop" : "Play", systemImage: engine.isPlaying ? "stop.fill" : "play.fill")
                                .font(.headline)
                                .frame(minWidth: 96)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(engine.isPlaying ? .red : .green)

                        Button("Clear") { engine.clearAll() }
                            .buttonStyle(.bordered)

                        Spacer()

                        Text("\(Int(engine.bpm)) BPM")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    // Preset Strip
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(GroovePresets.all) { preset in
                                Button(preset.name) {
                                    engine.loadPreset(preset)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }

                    // Sliders
                    VStack(spacing: 10) {
                        HStack {
                            Text("Tempo").font(.caption).frame(width: 56, alignment: .leading)
                            Slider(value: $engine.bpm, in: 70...170, step: 1)
                                .onChange(of: engine.bpm) { _ in engine.syncState() }
                        }
                        HStack {
                            Text("Swing").font(.caption).frame(width: 56, alignment: .leading)
                            Slider(value: $engine.swing, in: 0...0.6)
                                .onChange(of: engine.swing) { _ in engine.syncState() }
                        }
                        HStack {
                            Text("Filter").font(.caption).frame(width: 56, alignment: .leading)
                            Slider(value: $engine.cutoff, in: 0.15...1.0)
                                .onChange(of: engine.cutoff) { _ in engine.syncState() }
                        }
                    }
                    .padding(12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))

                    // 16-Step Drum Grid (split into two 8-step banks for comfortable iPhone taps)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Drums (16-Step)").font(.subheadline.bold())

                        ForEach(0..<4, id: \.self) { track in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(engine.drumNames[track])
                                    .font(.caption.bold())
                                    .foregroundStyle(trackColors[track])

                                ForEach(0..<2, id: \.self) { bank in
                                    HStack(spacing: 5) {
                                        ForEach(0..<8, id: \.self) { offset in
                                            let step = bank * 8 + offset
                                            let active = engine.drums[track][step]
                                            let isHead = engine.isPlaying && engine.currentStep == step
                                            Button(action: { engine.toggleDrum(track: track, step: step) }) {
                                                RoundedRectangle(cornerRadius: 6)
                                                    .fill(active ? trackColors[track] : Color.secondary.opacity(step % 4 == 0 ? 0.25 : 0.14))
                                                    .frame(height: 30)
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 6)
                                                            .strokeBorder(isHead ? Color.white : Color.clear, lineWidth: 2)
                                                    )
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))

                    // 16-Step Pentatonic Synth Sequencer
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Bass / Lead Synth (Tap to cycle C-minor notes)")
                            .font(.subheadline.bold())

                        ForEach(0..<2, id: \.self) { bank in
                            HStack(spacing: 5) {
                                ForEach(0..<8, id: \.self) { offset in
                                    let step = bank * 8 + offset
                                    let deg = engine.synth[step]
                                    let isHead = engine.isPlaying && engine.currentStep == step
                                    Button(action: { engine.cycleSynth(step: step) }) {
                                        Text(deg >= 0 ? engine.noteLabels[deg] : "·")
                                            .font(.caption2.monospaced().bold())
                                            .foregroundStyle(deg >= 0 ? .white : .secondary)
                                            .frame(maxWidth: .infinity, minHeight: 36)
                                            .background(
                                                RoundedRectangle(cornerRadius: 6)
                                                    .fill(deg >= 0 ? Color.indigo : Color.secondary.opacity(0.15))
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 6)
                                                    .strokeBorder(isHead ? Color.white : Color.clear, lineWidth: 2)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
                .padding()
            }
            .navigationTitle("PocketSynth")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }
}
