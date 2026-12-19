import SwiftUI

struct GrooveboxView: View {
    @StateObject private var store = GrooveboxStore()

    private let trackColors: [Color] = [.pink, .orange, .yellow, .mint]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    // Transport + Pattern bar
                    HStack(spacing: 8) {
                        Button(action: store.togglePlay) {
                            Label(store.isPlaying ? "Stop" : "Play", systemImage: store.isPlaying ? "stop.fill" : "play.fill")
                                .font(.subheadline.bold())
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(store.isPlaying ? .red : .cyan)

                        Spacer()

                        ForEach(SynthPattern.allCases) { p in
                            Button(p.rawValue) { store.loadPattern(p) }
                                .buttonStyle(.bordered)
                                .tint(store.pattern == p ? .cyan : .gray)
                                .font(.caption)
                        }
                    }

                    // BPM slider
                    HStack {
                        Text("BPM \(Int(store.bpm))")
                            .font(.system(.caption, design: .monospaced)).bold()
                            .frame(width: 72, alignment: .leading)
                        Slider(value: $store.bpm, in: 70...170, step: 1)
                            .tint(.cyan)
                    }

                    // 4 Drum tracks (16 steps)
                    VStack(spacing: 6) {
                        ForEach(0..<4, id: \.self) { t in
                            HStack(spacing: 3) {
                                Text(store.trackNames[t])
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(trackColors[t])
                                    .frame(width: 40, alignment: .leading)
                                ForEach(0..<16, id: \.self) { s in
                                    let on = store.drums[t][s]
                                    let active = store.isPlaying && store.currentStep == s
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(on ? trackColors[t] : Color.white.opacity(s % 4 == 0 ? 0.14 : 0.07))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 4)
                                                .stroke(active ? Color.white : Color.clear, lineWidth: 1.5)
                                        )
                                        .frame(height: 28)
                                        .onTapGesture { store.toggleDrum(track: t, step: s) }
                                }
                            }
                        }

                        // Acid Bass row
                        HStack(spacing: 3) {
                            Text("BASS")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.cyan)
                                .frame(width: 40, alignment: .leading)
                            ForEach(0..<16, id: \.self) { s in
                                let note = store.bassNotes[s]
                                let active = store.isPlaying && store.currentStep == s
                                Text(store.noteLabel(note))
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundStyle(note > 0 ? .black : .secondary)
                                    .frame(maxWidth: .infinity, minHeight: 28)
                                    .background(note > 0 ? Color.cyan : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4)
                                            .stroke(active ? Color.white : Color.clear, lineWidth: 1.5)
                                    )
                                    .onTapGesture { store.cycleBass(step: s) }
                            }
                        }

                        // Lead Synth row
                        HStack(spacing: 3) {
                            Text("LEAD")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.purple)
                                .frame(width: 40, alignment: .leading)
                            ForEach(0..<16, id: \.self) { s in
                                let note = store.leadNotes[s]
                                let active = store.isPlaying && store.currentStep == s
                                Text(store.noteLabel(note))
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundStyle(note > 0 ? .white : .secondary)
                                    .frame(maxWidth: .infinity, minHeight: 28)
                                    .background(note > 0 ? Color.purple : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4)
                                            .stroke(active ? Color.white : Color.clear, lineWidth: 1.5)
                                    )
                                    .onTapGesture { store.cycleLead(step: s) }
                            }
                        }
                    }
                    .padding(10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))

                    // Interactive XY Acid Filter Pad
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("XY FILTER PAD")
                                .font(.caption2.bold()).foregroundStyle(.secondary)
                            Spacer()
                            Text("Cutoff \(Int(store.cutoff * 100))%  ·  Res \(Int(store.resonance * 100))%")
                                .font(.system(.caption2, design: .monospaced)).foregroundStyle(.cyan)
                        }
                        GeometryReader { geo in
                            ZStack {
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.cyan.opacity(0.22), Color.purple.opacity(0.28), Color.black],
                                            startPoint: .topTrailing,
                                            endPoint: .bottomLeading
                                        )
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12)
                                            .stroke(Color.cyan.opacity(0.45), lineWidth: 1)
                                    )

                                Circle()
                                    .fill(Color.cyan)
                                    .frame(width: 22, height: 22)
                                    .shadow(color: .cyan, radius: 8)
                                    .position(
                                        x: CGFloat(store.cutoff) * geo.size.width,
                                        y: CGFloat(1.0 - store.resonance) * geo.size.height
                                    )
                            }
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { v in
                                        store.cutoff = Float(min(1, max(0.05, v.location.x / max(1, geo.size.width))))
                                        store.resonance = Float(min(0.95, max(0.0, 1.0 - v.location.y / max(1, geo.size.height))))
                                    }
                            )
                        }
                        .frame(height: 150)
                    }
                    .padding(10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
                .padding(12)
            }
            .navigationTitle("HexaSynth")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
