import Foundation
import AVFoundation
import os
import Combine

struct GroovePreset: Identifiable {
    let id: String
    let name: String
    let bpm: Double
    let swing: Double
    let cutoff: Float
    let drums: [[Bool]]   // 4 tracks x 16 steps: Kick, Snare, Hat, Clap
    let synth: [Int]      // 16 steps: -1 = rest, 0..7 = pentatonic scale degree
}

enum GroovePresets {
    static let all: [GroovePreset] = [
        GroovePreset(
            id: "techno",
            name: "Acid Techno",
            bpm: 128,
            swing: 0.08,
            cutoff: 0.65,
            drums: [
                [true,false,false,false, true,false,false,false, true,false,false,false, true,false,false,false],
                [false,false,false,false, true,false,false,false, false,false,false,false, true,false,false,false],
                [false,false,true,false, false,false,true,false, false,false,true,false, false,true,true,false],
                [false,false,false,false, true,false,false,false, false,false,false,false, true,false,false,true]
            ],
            synth: [0,-1,0,3, -1,5,0,-1, 0,-1,3,5, 7,-1,5,3]
        ),
        GroovePreset(
            id: "lofi",
            name: "Lo-Fi Chill",
            bpm: 86,
            swing: 0.28,
            cutoff: 0.35,
            drums: [
                [true,false,false,false, false,false,false,true, false,false,true,false, false,false,false,false],
                [false,false,false,false, true,false,false,false, false,false,false,false, true,false,false,false],
                [true,false,true,false, true,false,true,false, true,false,true,false, true,false,true,true],
                [false,false,false,false, false,false,false,false, false,false,false,false, true,false,false,false]
            ],
            synth: [0,-1,-1,2, -1,-1,4,-1, 5,-1,-1,4, -1,2,-1,-1]
        ),
        GroovePreset(
            id: "synthwave",
            name: "Synthwave",
            bpm: 112,
            swing: 0.0,
            cutoff: 0.78,
            drums: [
                [true,false,false,false, false,false,true,false, true,false,false,false, false,false,true,false],
                [false,false,false,false, true,false,false,false, false,false,false,false, true,false,false,false],
                [true,true,true,true, true,true,true,true, true,true,true,true, true,true,true,true],
                [false,false,false,false, true,false,false,false, false,false,false,false, true,false,false,false]
            ],
            synth: [0,0,2,2, 4,4,5,4, 2,2,0,0, 5,5,7,5]
        )
    ]
}

private struct AudioState {
    var isPlaying: Bool = false
    var bpm: Double = 128
    var swing: Double = 0.08
    var cutoff: Float = 0.65
    var drums: [[Bool]] = GroovePresets.all[0].drums
    var synth: [Int] = GroovePresets.all[0].synth
    var currentStep: Int = 0
}

final class SynthEngine: ObservableObject {
    @Published var isPlaying: Bool = false
    @Published var currentStep: Int = 0
    @Published var bpm: Double = GroovePresets.all[0].bpm
    @Published var swing: Double = GroovePresets.all[0].swing
    @Published var cutoff: Float = GroovePresets.all[0].cutoff
    @Published var drums: [[Bool]] = GroovePresets.all[0].drums
    @Published var synth: [Int] = GroovePresets.all[0].synth

    let drumNames = ["Kick", "Snare", "Hi-Hat", "Clap"]
    // C minor pentatonic Hz: C3, Eb3, F3, G3, Bb3, C4, Eb4, F4
    private let scaleHz: [Float] = [130.81, 155.56, 174.61, 196.00, 233.08, 261.63, 311.13, 349.23]
    let noteLabels = ["C3", "Eb", "F3", "G3", "Bb", "C4", "Eb4", "F4"]

    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let stateLock = OSAllocatedUnfairLock(initialState: AudioState())
    private var uiTimer: Timer?

    // DSP voice states (audio thread only)
    private var sampleRate: Double = 44100
    private var stepSampleCounter: Double = 0
    private var stepIndex: Int = 15

    private var kickEnv: Float = 0
    private var kickPhase: Float = 0
    private var snareEnv: Float = 0
    private var snarePhase: Float = 0
    private var hatEnv: Float = 0
    private var clapEnv: Float = 0
    private var clapSub: Int = 0

    private var synthEnv: Float = 0
    private var synthPhase: Float = 0
    private var synthFreq: Float = 130.81
    private var lpState: Float = 0
    private var rngState: UInt32 = 0x12345678

    init() {
        setupAudio()
        uiTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let step = self.stateLock.withLock { $0.currentStep }
            if self.currentStep != step {
                self.currentStep = step
            }
        }
    }

    deinit {
        uiTimer?.invalidate()
        engine.stop()
    }

    private func nextNoise() -> Float {
        rngState = rngState &* 1664525 &+ 1013904223
        return Float(Int32(bitPattern: rngState)) / Float(Int32.max)
    }

    private func setupAudio() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {}

        let outputFormat = engine.outputNode.inputFormat(forBus: 0)
        sampleRate = outputFormat.sampleRate > 0 ? outputFormat.sampleRate : 44100
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!

        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let snap = self.stateLock.withLock { $0 }

            let left = abl[0].mData?.assumingMemoryBound(to: Float.self)
            let right = abl.count > 1 ? abl[1].mData?.assumingMemoryBound(to: Float.self) : nil

            let baseSamplesPerStep = (self.sampleRate * 60.0) / max(snap.bpm, 40.0) / 4.0
            let sr = Float(self.sampleRate)
            let alpha = max(0.02, min(0.85, snap.cutoff * snap.cutoff))

            for frame in 0..<Int(frameCount) {
                var mix: Float = 0

                if snap.isPlaying {
                    let isOdd = (self.stepIndex % 2) == 1
                    let swingFactor = isOdd ? (1.0 - snap.swing * 0.45) : (1.0 + snap.swing * 0.45)
                    let target = max(256.0, baseSamplesPerStep * swingFactor)

                    if self.stepSampleCounter <= 0 {
                        self.stepIndex = (self.stepIndex + 1) % 16
                        self.stepSampleCounter = target
                        self.stateLock.withLock { $0.currentStep = self.stepIndex }

                        if snap.drums[0][self.stepIndex] {
                            self.kickEnv = 1.0
                            self.kickPhase = 0
                        }
                        if snap.drums[1][self.stepIndex] {
                            self.snareEnv = 1.0
                            self.snarePhase = 0
                        }
                        if snap.drums[2][self.stepIndex] {
                            self.hatEnv = 1.0
                        }
                        if snap.drums[3][self.stepIndex] {
                            self.clapEnv = 1.0
                            self.clapSub = 0
                        }
                        let deg = snap.synth[self.stepIndex]
                        if deg >= 0 && deg < self.scaleHz.count {
                            self.synthFreq = self.scaleHz[deg]
                            self.synthEnv = 1.0
                        }
                    }
                    self.stepSampleCounter -= 1.0
                }

                // Kick (808 pitch-dropped sine)
                if self.kickEnv > 0.0005 {
                    let freq = 46.0 + 135.0 * self.kickEnv * self.kickEnv
                    self.kickPhase += (2.0 * Float.pi * freq) / sr
                    mix += sin(self.kickPhase) * self.kickEnv * 0.72
                    self.kickEnv *= 0.99915
                }

                // Snare (body tone + noise)
                if self.snareEnv > 0.0005 {
                    self.snarePhase += (2.0 * Float.pi * 190.0) / sr
                    let tone = sin(self.snarePhase) * 0.35
                    let noise = self.nextNoise() * 0.65
                    mix += (tone + noise) * self.snareEnv * 0.42
                    self.snareEnv *= 0.9985
                }

                // Hi-hat (crisp short noise)
                if self.hatEnv > 0.0005 {
                    mix += self.nextNoise() * self.hatEnv * 0.24
                    self.hatEnv *= 0.9955
                }

                // Clap (multi-burst noise)
                if self.clapEnv > 0.0005 {
                    self.clapSub += 1
                    let burst: Float = (self.clapSub < 1200 && (self.clapSub / 300) % 2 == 0) ? 1.0 : 0.65
                    mix += self.nextNoise() * self.clapEnv * burst * 0.35
                    self.clapEnv *= 0.9986
                }

                // Sawtooth Bass/Lead Synth with 1-pole lowpass
                if self.synthEnv > 0.0005 {
                    self.synthPhase += self.synthFreq / sr
                    if self.synthPhase >= 1.0 { self.synthPhase -= 1.0 }
                    let saw = self.synthPhase * 2.0 - 1.0
                    let envAlpha = min(0.92, alpha + self.synthEnv * 0.25)
                    self.lpState += envAlpha * (saw - self.lpState)
                    mix += self.lpState * self.synthEnv * 0.38
                    self.synthEnv *= 0.99935
                }

                // Soft clip limiter
                let out = tanh(mix) * 0.85
                left?[frame] = out
                right?[frame] = out
            }
            return noErr
        }

        sourceNode = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try? engine.start()
    }

    func syncState() {
        stateLock.withLock { st in
            st.isPlaying = isPlaying
            st.bpm = bpm
            st.swing = swing
            st.cutoff = cutoff
            st.drums = drums
            st.synth = synth
        }
    }

    func togglePlay() {
        if !engine.isRunning {
            try? engine.start()
        }
        isPlaying.toggle()
        if isPlaying {
            stepSampleCounter = 0
            stepIndex = 15
        }
        syncState()
    }

    func toggleDrum(track: Int, step: Int) {
        drums[track][step].toggle()
        syncState()
    }

    func cycleSynth(step: Int) {
        let cur = synth[step]
        synth[step] = cur >= 7 ? -1 : (cur + 1)
        syncState()
    }

    func loadPreset(_ preset: GroovePreset) {
        bpm = preset.bpm
        swing = preset.swing
        cutoff = preset.cutoff
        drums = preset.drums
        synth = preset.synth
        syncState()
    }

    func clearAll() {
        drums = Array(repeating: Array(repeating: false, count: 16), count: 4)
        synth = Array(repeating: -1, count: 16)
        syncState()
    }
}
