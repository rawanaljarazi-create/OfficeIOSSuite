import SwiftUI
import AVFoundation

enum WaveformType: String, CaseIterable, Identifiable {
    case sine = "Sine"
    case square = "Square"
    case triangle = "Triangle"
    case saw = "Saw"
    case noise = "Noise"
    case sweep = "Log Sweep"
    var id: String { rawValue }
}

final class ToneSynthEngine: ObservableObject {
    @Published var isPlaying = false
    @Published var frequency: Double = 440
    @Published var amplitude: Double = 0.25
    @Published var waveform: WaveformType = .sine

    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var phase: Double = 0
    private var sweepPhase: Double = 0

    func toggle() {
        isPlaying ? stop() : start()
    }

    func start() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)

            let sampleRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
            let sr = sampleRate > 0 ? sampleRate : 44100.0

            let node = AVAudioSourceNode { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
                guard let self else { return noErr }
                let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
                let freq = self.frequency
                let amp = self.amplitude
                let wf = self.waveform

                for frame in 0..<Int(frameCount) {
                    let currentFreq: Double
                    if wf == .sweep {
                        self.sweepPhase = (self.sweepPhase + 1.0 / (sr * 6.0)).truncatingRemainder(dividingBy: 1.0)
                        currentFreq = 40.0 * pow(16000.0 / 40.0, self.sweepPhase)
                    } else {
                        currentFreq = freq
                    }

                    let sample: Float
                    switch wf {
                    case .sine, .sweep:
                        sample = Float(sin(self.phase) * amp)
                    case .square:
                        sample = Float((sin(self.phase) >= 0 ? 1.0 : -1.0) * amp)
                    case .triangle:
                        sample = Float((2.0 / .pi) * asin(sin(self.phase)) * amp)
                    case .saw:
                        let norm = (self.phase / (2.0 * .pi)).truncatingRemainder(dividingBy: 1.0)
                        sample = Float((2.0 * norm - 1.0) * amp)
                    case .noise:
                        sample = Float(Double.random(in: -1...1) * amp)
                    }

                    self.phase += 2.0 * .pi * currentFreq / sr
                    if self.phase > 2.0 * .pi { self.phase -= 2.0 * .pi }

                    for buf in abl {
                        let ptr = buf.mData?.assumingMemoryBound(to: Float.self)
                        ptr?[frame] = sample
                    }
                }
                return noErr
            }

            sourceNode = node
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: engine.outputNode.outputFormat(forBus: 0))
            try engine.start()
            isPlaying = true
        } catch {
            isPlaying = false
        }
    }

    func stop() {
        engine.stop()
        if let node = sourceNode {
            engine.detach(node)
            sourceNode = nil
        }
        isPlaying = false
    }
}

struct ToneGeneratorView: View {
    @StateObject private var synth = ToneSynthEngine()

    var body: some View {
        NavigationStack {
            Form {
                Section("Waveform") {
                    Picker("Type", selection: $synth.waveform) {
                        ForEach(WaveformType.allCases) { wf in
                            Text(wf.rawValue).tag(wf)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Frequency (\(Int(synth.frequency)) Hz)") {
                    Slider(value: $synth.frequency, in: 20...12000, step: 1)
                    HStack {
                        ForEach([100.0, 440.0, 1000.0, 4000.0], id: \.self) { preset in
                            Button("\(Int(preset))Hz") { synth.frequency = preset }
                                .buttonStyle(.bordered)
                                .font(.caption)
                        }
                    }
                }

                Section("Gain (\(Int(synth.amplitude * 100))%)") {
                    Slider(value: $synth.amplitude, in: 0.01...0.8)
                }

                Section {
                    Button(action: synth.toggle) {
                        Label(synth.isPlaying ? "Stop Generator" : "Play Signal", systemImage: synth.isPlaying ? "stop.fill" : "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .tint(synth.isPlaying ? .red : .cyan)
                }
            }
            .navigationTitle("Signal Generator")
        }
    }
}
