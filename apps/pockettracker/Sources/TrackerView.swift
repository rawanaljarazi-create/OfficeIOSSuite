import SwiftUI

struct TrackerView: View {
    @StateObject private var synth = ChipSynthEngine()
    @State private var selectedChannel: ChannelKind = .pulse
    @State private var selectedStep: Int = 0

    private let colors: [Color] = [.cyan, .orange, .purple, .green]

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                // Real-time oscilloscope
                Canvas { ctx, size in
                    let mid = size.height / 2
                    var path = Path()
                    let samples = synth.scopeSamples
                    for i in samples.indices {
                        let x = size.width * CGFloat(i) / CGFloat(max(1, samples.count - 1))
                        let y = mid - CGFloat(samples[i]) * (size.height * 0.44)
                        if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                    }
                    ctx.stroke(path, with: .color(.cyan), lineWidth: 2)
                }
                .frame(height: 54)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal)

                // Transport & song presets
                HStack(spacing: 10) {
                    Button {
                        synth.togglePlay()
                    } label: {
                        Label(synth.isPlaying ? "Stop" : "Play", systemImage: synth.isPlaying ? "stop.fill" : "play.fill")
                            .frame(minWidth: 84)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(synth.isPlaying ? .red : .cyan)

                    Menu("Demos") {
                        ForEach(DemoSongs.all) { s in
                            Button(s.name) { synth.loadSong(s) }
                        }
                    }
                    .buttonStyle(.bordered)

                    Button("WAV") { synth.exportWavToFiles() }
                        .buttonStyle(.bordered)

                    Button("Clear") { synth.clearAll() }
                        .buttonStyle(.bordered)
                }
                .padding(.horizontal)

                if let msg = synth.exportStatus {
                    Text(msg).font(.caption.monospaced()).foregroundStyle(.green)
                }

                // BPM & Duty controls
                VStack(spacing: 6) {
                    HStack {
                        Text("BPM \(Int(synth.bpm))").font(.caption.monospaced()).frame(width: 66, alignment: .leading)
                        Slider(value: $synth.bpm, in: 70...190, step: 1)
                            .onChange(of: synth.bpm) { _ in synth.syncToAudio() }
                    }
                    HStack {
                        Text("DUTY \(Int(synth.duty * 100))%").font(.caption.monospaced()).frame(width: 66, alignment: .leading)
                        Picker("Duty", selection: $synth.duty) {
                            Text("12%").tag(Float(0.125))
                            Text("25%").tag(Float(0.25))
                            Text("50%").tag(Float(0.5))
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: synth.duty) { _ in synth.syncToAudio() }
                    }
                }
                .padding(.horizontal)

                // 4-Channel 16-Step Grid
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(ChannelKind.allCases) { ch in
                            channelRow(ch)
                        }
                    }
                    .padding(.horizontal)
                }

                // Note pitch editor for selected cell
                noteEditorBar
                    .padding(.horizontal)
                    .padding(.bottom, 8)
            }
            .navigationTitle("PocketTracker")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func channelRow(_ ch: ChannelKind) -> some View {
        let idx = ch.rawValue
        let tint = colors[idx]
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(ch.name)
                    .font(.caption.bold().monospaced())
                    .foregroundStyle(tint)
                Spacer()
                Button(synth.muted[idx] ? "MUTED" : "ON") {
                    synth.muted[idx].toggle()
                    synth.syncToAudio()
                }
                .font(.caption2.monospaced())
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(synth.muted[idx] ? Color.red.opacity(0.25) : tint.opacity(0.2), in: Capsule())
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 4) {
                ForEach(0..<16, id: \.self) { step in
                    let cell = synth.tracks[idx][step]
                    let isCursor = synth.isPlaying && synth.currentStep == step
                    let isSel = selectedChannel == ch && selectedStep == step
                    Button {
                        selectedChannel = ch
                        selectedStep = step
                        synth.tracks[idx][step].active.toggle()
                        synth.syncToAudio()
                    } label: {
                        Text(cell.active ? NoteHelper.label(midi: cell.midi, channel: ch) : "·")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .frame(maxWidth: .infinity, minHeight: 30)
                            .background(
                                cell.active ? tint.opacity(0.85) : Color.white.opacity(step % 4 == 0 ? 0.12 : 0.06),
                                in: RoundedRectangle(cornerRadius: 6)
                            )
                            .foregroundStyle(cell.active ? .black : .secondary)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(isCursor ? Color.white : (isSel ? tint : Color.clear), lineWidth: isCursor ? 2 : 1.5)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
    }

    private var noteEditorBar: some View {
        let ch = selectedChannel
        let cell = synth.tracks[ch.rawValue][selectedStep]
        return HStack {
            Text("\(ch.name) #\(selectedStep + 1): \(NoteHelper.label(midi: cell.midi, channel: ch))")
                .font(.caption.monospaced())
            Spacer()
            if ch == .drums {
                Button("Cycle Drum") {
                    synth.tracks[ch.rawValue][selectedStep].midi = NoteHelper.nextDrum(cell.midi)
                    synth.tracks[ch.rawValue][selectedStep].active = true
                    synth.syncToAudio()
                }
                .buttonStyle(.bordered)
            } else {
                Button("-1") { shiftNote(-1) }.buttonStyle(.bordered)
                Button("+1") { shiftNote(1) }.buttonStyle(.bordered)
                Button("+12") { shiftNote(12) }.buttonStyle(.bordered)
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
    }

    private func shiftNote(_ delta: Int) {
        let i = selectedChannel.rawValue
        let next = max(24, min(96, synth.tracks[i][selectedStep].midi + delta))
        synth.tracks[i][selectedStep].midi = next
        synth.tracks[i][selectedStep].active = true
        synth.syncToAudio()
    }
}
