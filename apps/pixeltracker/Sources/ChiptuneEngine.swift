import AVFoundation
import Foundation
import Combine

public struct TrackerPreset: Identifiable {
    public let id: String
    public let name: String
    public let bpm: Double
    public let duty: Double
    /// 4 channels x 16 steps. Value 0 = rest; >0 = MIDI note (for ch 0..2) or drum type 1=Kick, 2=Snare, 3=Hat (for ch 3).
    public let pattern: [[Int]]
}

public let trackerPresets: [TrackerPreset] = [
    TrackerPreset(
        id: "neon",
        name: "Neon Runner",
        bpm: 132,
        duty: 0.25,
        pattern: [
            [72, 0, 75, 0, 79, 0, 75, 72, 70, 0, 72, 0, 75, 79, 82, 0],
            [60, 0, 63, 0, 67, 0, 63, 0, 58, 0, 62, 0, 65, 0, 67, 0],
            [48, 48, 0, 48, 51, 51, 0, 51, 46, 46, 0, 46, 50, 50, 53, 0],
            [1, 3, 3, 3, 2, 3, 1, 3, 1, 3, 1, 3, 2, 3, 3, 2],
        ]
    ),
    TrackerPreset(
        id: "dungeon",
        name: "Dungeon Boss",
        bpm: 148,
        duty: 0.125,
        pattern: [
            [69, 72, 76, 72, 69, 0, 68, 71, 69, 72, 77, 76, 72, 71, 69, 0],
            [57, 0, 60, 0, 64, 0, 56, 0, 57, 0, 62, 0, 60, 59, 57, 0],
            [45, 0, 45, 48, 45, 0, 44, 47, 45, 0, 50, 48, 45, 44, 45, 0],
            [1, 3, 2, 3, 1, 1, 2, 3, 1, 3, 2, 1, 1, 2, 2, 2],
        ]
    ),
    TrackerPreset(
        id: "starlight",
        name: "Starlight Chill",
        bpm: 104,
        duty: 0.5,
        pattern: [
            [76, 0, 0, 79, 83, 0, 79, 0, 74, 0, 0, 78, 81, 0, 76, 0],
            [64, 0, 67, 0, 71, 0, 67, 0, 62, 0, 66, 0, 69, 0, 64, 0],
            [48, 0, 0, 52, 55, 0, 52, 0, 50, 0, 0, 54, 57, 0, 52, 0],
            [1, 0, 3, 0, 2, 0, 3, 3, 1, 0, 3, 0, 2, 0, 3, 0],
        ]
    ),
]

final class SynthCore {
    let lock = NSLock()
    var isPlaying: Bool = false
    var bpm: Double = 132
    var duty: Double = 0.25
    var pattern: [[Int]] = trackerPresets[0].pattern
    var muted: [Bool] = [false, false, false, false]
    var currentStep: Int = 0

    // Per-channel synthesis state (audio thread)
    var sampleRate: Double = 44100
    var samplesIntoStep: Double = 0
    var phase0: Double = 0
    var phase1: Double = 0
    var phase2: Double = 0
    var env0: Double = 0
    var env1: Double = 0
    var env2: Double = 0
    var env3: Double = 0
    var freq0: Double = 440
    var freq1: Double = 220
    var freq2: Double = 110
    var drumKind: Int = 0
    var drumPhase: Double = 0
    var lfsr: UInt32 = 0xACE1

    // Ring buffer for oscilloscope UI
    var scope = [Float](repeating: 0, count: 128)
    var scopeIdx: Int = 0

    private func midiToFreq(_ midi: Int) -> Double {
        440.0 * pow(2.0, Double(midi - 69) / 12.0)
    }

    func triggerStep(_ step: Int, pat: [[Int]]) {
        if pat[0][step] > 0 { freq0 = midiToFreq(pat[0][step]); env0 = 1.0 }
        if pat[1][step] > 0 { freq1 = midiToFreq(pat[1][step]); env1 = 1.0 }
        if pat[2][step] > 0 { freq2 = midiToFreq(pat[2][step]); env2 = 1.0 }
        if pat[3][step] > 0 { drumKind = pat[3][step]; env3 = 1.0; drumPhase = 0 }
    }

    func render(frameCount: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>?) {
        lock.lock()
        let playing = isPlaying
        let curBpm = bpm
        let curDuty = duty
        let pat = pattern
        let mut = muted
        lock.unlock()

        if !playing {
            for i in 0..<frameCount {
                left[i] = 0
                right?[i] = 0
            }
            return
        }

        let samplesPerStep = (sampleRate * 60.0) / (curBpm * 4.0)

        for i in 0..<frameCount {
            if samplesIntoStep <= 0 {
                let st = currentStep
                triggerStep(st, pat: pat)
                currentStep = (st + 1) % 16
                samplesIntoStep += samplesPerStep
            }
            samplesIntoStep -= 1.0

            // Ch 0: Pulse lead
            phase0 += freq0 / sampleRate
            if phase0 >= 1.0 { phase0 -= 1.0 }
            let s0 = mut[0] ? 0.0 : ((phase0 < curDuty ? 1.0 : -1.0) * env0 * 0.22)
            env0 *= 0.99975

            // Ch 1: Pulse arp/harmony
            phase1 += freq1 / sampleRate
            if phase1 >= 1.0 { phase1 -= 1.0 }
            let s1 = mut[1] ? 0.0 : ((phase1 < 0.5 ? 1.0 : -1.0) * env1 * 0.16)
            env1 *= 0.99965

            // Ch 2: Triangle bass
            phase2 += freq2 / sampleRate
            if phase2 >= 1.0 { phase2 -= 1.0 }
            let tri = 4.0 * abs(phase2 - 0.5) - 1.0
            let s2 = mut[2] ? 0.0 : (tri * env2 * 0.30)
            env2 *= 0.9998

            // Ch 3: Noise / Kick / Snare
            var s3 = 0.0
            if !mut[3] && env3 > 0.001 {
                if drumKind == 1 {
                    let kFreq = 48.0 + 130.0 * env3 * env3
                    drumPhase += kFreq / sampleRate
                    if drumPhase >= 1.0 { drumPhase -= 1.0 }
                    s3 = sin(drumPhase * 2.0 * .pi) * env3 * 0.38
                    env3 *= 0.9991
                } else {
                    let bit = ((lfsr >> 0) ^ (lfsr >> 2) ^ (lfsr >> 3) ^ (lfsr >> 5)) & 1
                    lfsr = (lfsr >> 1) | (bit << 15)
                    let noise = (lfsr & 1) == 1 ? 1.0 : -1.0
                    s3 = noise * env3 * (drumKind == 2 ? 0.24 : 0.13)
                    env3 *= (drumKind == 2 ? 0.9992 : 0.9980)
                }
            }

            let mix = Float(max(-0.95, min(0.95, s0 + s1 + s2 + s3)))
            left[i] = mix
            right?[i] = mix

            if i % 8 == 0 {
                scope[scopeIdx] = mix
                scopeIdx = (scopeIdx + 1) % scope.count
            }
        }
    }
}

public final class ChiptuneEngine: ObservableObject {
    @Published public var isPlaying = false
    @Published public var bpm: Double = 132 {
        didSet { core.lock.lock(); core.bpm = bpm; core.lock.unlock() }
    }
    @Published public var duty: Double = 0.25 {
        didSet { core.lock.lock(); core.duty = duty; core.lock.unlock() }
    }
    @Published public var pattern: [[Int]] = trackerPresets[0].pattern {
        didSet { core.lock.lock(); core.pattern = pattern; core.lock.unlock() }
    }
    @Published public var muted: [Bool] = [false, false, false, false] {
        didSet { core.lock.lock(); core.muted = muted; core.lock.unlock() }
    }
    @Published public var activeStep: Int = 0
    @Published public var scopeSamples: [Float] = [Float](repeating: 0, count: 128)

    private let audioEngine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let core = SynthCore()

    public init() {
        setupAudio()
    }

    private func setupAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)

        let format = audioEngine.outputNode.outputFormat(forBus: 0)
        let sr = format.sampleRate > 0 ? format.sampleRate : 44100
        core.sampleRate = sr

        let synthCore = core
        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            if abl.count >= 2,
               let l = abl[0].mData?.assumingMemoryBound(to: Float.self),
               let r = abl[1].mData?.assumingMemoryBound(to: Float.self) {
                synthCore.render(frameCount: Int(frameCount), left: l, right: r)
            } else if abl.count >= 1,
                      let l = abl[0].mData?.assumingMemoryBound(to: Float.self) {
                synthCore.render(frameCount: Int(frameCount), left: l, right: nil)
            }
            return noErr
        }
        sourceNode = node
        audioEngine.attach(node)
        audioEngine.connect(node, to: audioEngine.mainMixerNode, format: format)
        try? audioEngine.start()
    }

    public func togglePlay() {
        if !audioEngine.isRunning { try? audioEngine.start() }
        isPlaying.toggle()
        core.lock.lock()
        core.isPlaying = isPlaying
        if isPlaying {
            core.currentStep = 0
            core.samplesIntoStep = 0
        }
        core.lock.unlock()
    }

    public func loadPreset(_ p: TrackerPreset) {
        bpm = p.bpm
        duty = p.duty
        pattern = p.pattern
    }

    public func clearPattern() {
        pattern = Array(repeating: Array(repeating: 0, count: 16), count: 4)
    }

    public func refreshUI() {
        let st = (core.currentStep + 15) % 16
        if activeStep != st { activeStep = st }
        scopeSamples = core.scope
    }
}
