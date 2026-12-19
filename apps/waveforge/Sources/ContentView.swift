import SwiftUI

struct ContentView: View {
    @EnvironmentObject var engine: AudioDSPEngine
    @State private var modemDraft = "HELLO"

    var body: some View {
        TabView {
            SpectrumTab()
                .tabItem { Label("Spectrum", systemImage: "waveform.path.ecg") }

            GeneratorTab()
                .tabItem { Label("Generator", systemImage: "tuningfork") }

            AcousticTab()
                .tabItem { Label("Acoustics", systemImage: "metronome") }

            ModemTab(draft: $modemDraft)
                .tabItem { Label("FSK Modem", systemImage: "dot.radiowaves.left.and.right") }
        }
        .tint(.cyan)
    }
}

struct SpectrumTab: View {
    @EnvironmentObject var engine: AudioDSPEngine

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    VStack(alignment: .leading) {
                        Text(engine.dominantFreq > 0 ? String(format: "%.1f Hz", engine.dominantFreq) : "Idle")
                            .font(.system(.title2, design: .monospaced).bold())
                        Text("Peak Note: \(engine.detectedNote)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(engine.isRunning ? "Stop" : "Start") {
                        engine.isRunning ? engine.stop() : engine.start()
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Clear") { engine.resetPeaks() }
                        .buttonStyle(.bordered)
                }
                .padding(.horizontal)

                // Live FFT Spectrum + Peak Hold
                Canvas { ctx, size in
                    let count = engine.magnitudes.count
                    let step = size.width / CGFloat(count)
                    var path = Path()
                    var peakPath = Path()
                    for i in 0..<count {
                        let x = CGFloat(i) * step
                        let norm = CGFloat((engine.magnitudes[i] + 100) / 100)
                        let y = size.height * (1 - max(0, min(1, norm)))
                        if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                        else { path.addLine(to: CGPoint(x: x, y: y)) }

                        let pNorm = CGFloat((engine.peakHold[i] + 100) / 100)
                        let py = size.height * (1 - max(0, min(1, pNorm)))
                        if i == 0 { peakPath.move(to: CGPoint(x: x, y: py)) }
                        else { peakPath.addLine(to: CGPoint(x: x, y: py)) }
                    }
                    ctx.stroke(peakPath, with: .color(.yellow.opacity(0.55)), lineWidth: 1)
                    ctx.stroke(path, with: .color(.cyan), lineWidth: 2)
                }
                .frame(height: 180)
                .background(Color(white: 0.08))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal)

                // Rolling Waterfall Spectrogram
                Canvas { ctx, size in
                    let rows = engine.waterfall.count
                    guard rows > 0 else { return }
                    let cols = engine.waterfall[0].count
                    let cw = size.width / CGFloat(cols)
                    let ch = size.height / CGFloat(rows)
                    for r in 0..<rows {
                        for c in 0..<cols {
                            let val = Double((engine.waterfall[r][c] + 100) / 100)
                            let clamped = max(0, min(1, val))
                            let color = Color(hue: 0.68 - clamped * 0.62, saturation: 0.9, brightness: clamped * 0.95)
                            ctx.fill(Path(CGRect(x: CGFloat(c) * cw, y: CGFloat(r) * ch, width: cw + 0.5, height: ch + 0.5)), with: .color(color))
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding([.horizontal, .bottom])
            }
            .navigationTitle("WaveForge FFT")
        }
    }
}

struct GeneratorTab: View {
    @EnvironmentObject var engine: AudioDSPEngine

    var body: some View {
        NavigationStack {
            Form {
                Section("Output") {
                    Toggle("Enable Signal Generator", isOn: $engine.genEnabled)
                        .onChange(of: engine.genEnabled) { on in
                            if on && !engine.isRunning { engine.start() }
                        }
                    Picker("Waveform", selection: $engine.waveform) {
                        ForEach(WaveformType.allCases) { w in
                            Text(w.rawValue).tag(w)
                        }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Log Sweep (40 Hz → 16 kHz)", isOn: $engine.sweepEnabled)
                }

                Section("Parameters") {
                    VStack(alignment: .leading) {
                        Text(String(format: "Frequency: %.1f Hz", engine.genFreq))
                            .font(.system(.body, design: .monospaced))
                        Slider(value: $engine.genFreq, in: 20...18000)
                    }
                    VStack(alignment: .leading) {
                        Text(String(format: "Amplitude: %.0f%%", engine.genGain * 100))
                            .font(.system(.body, design: .monospaced))
                        Slider(value: $engine.genGain, in: 0.01...0.8)
                    }
                }
            }
            .navigationTitle("Signal Generator")
        }
    }
}

struct AcousticTab: View {
    @EnvironmentObject var engine: AudioDSPEngine

    var body: some View {
        NavigationStack {
            List {
                Section("Live Metering (dBFS)") {
                    LabeledContent("RMS Level", value: String(format: "%.1f dB", engine.rmsDB))
                    LabeledContent("Peak Level", value: String(format: "%.1f dB", engine.peakDB))
                    LabeledContent("Crest Factor", value: String(format: "%.1f dB", engine.crestFactorDB))
                }
                Section("Room Reverb (RT60)") {
                    if let rt = engine.lastRT60Seconds {
                        LabeledContent("Last Clap RT60", value: String(format: "%.2f s", rt))
                    } else {
                        Text("Start the engine and clap once sharply to measure room decay time.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Acoustic Lab")
        }
    }
}

struct ModemTab: View {
    @EnvironmentObject var engine: AudioDSPEngine
    @Binding var draft: String

    var body: some View {
        NavigationStack {
            Form {
                Section("Air-Gapped Acoustic BFSK") {
                    Toggle("Near-Ultrasonic (17.2 / 18.2 kHz)", isOn: $engine.ultrasonicMode)
                    TextField("Message to transmit", text: $draft)
                        .textInputAutocapitalization(.characters)
                    Button(engine.isTransmitting ? "Transmitting..." : "Transmit Over Sound") {
                        engine.transmitModem(text: draft)
                    }
                    .disabled(engine.isTransmitting || draft.isEmpty)
                }

                Section("Receiver (Goertzel Decoder)") {
                    Toggle("Listen for Chirps", isOn: $engine.isModemListening)
                        .onChange(of: engine.isModemListening) { on in
                            if on && !engine.isRunning { engine.start() }
                        }
                    Text(engine.decodedModemText.isEmpty ? "Waiting for signal..." : engine.decodedModemText)
                        .font(.system(.body, design: .monospaced))
                    if !engine.decodedModemText.isEmpty {
                        Button("Clear Received") { engine.decodedModemText = "" }
                    }
                }
            }
            .navigationTitle("Acoustic Modem")
        }
    }
}
