import Foundation
import AVFoundation
import Combine

enum SynthPattern: String, CaseIterable, Identifiable {
    case acid = "Acid"
    case electro = "Electro"
    case chill = "Chill"
    case clear = "Clear"
    var id: String { rawValue }
}

final class AudioKernel {
    private let lock = NSLock()
    var bpm: Double = 124
    var cutoff: Float = 0.62
    var resonance: Float = 0.45
    var isPlaying: Bool = false

    // 4 drum tracks x 16 steps: 0=Kick, 1=Snare, 2=Hat, 3=Clap
    var drums: [[Bool]] = Array(repeating: Array(repeating: false, count: 16), count: 4)
    // 16 bass notes (MIDI note or 0 for rest)
    var bassNotes: [Int] = Array(repeating: 0, count: 16)
    // 16 lead notes (MIDI note or 0 for rest)
    var leadNotes: [Int] = Array(repeating: 0, count: 16)

    // Real-time DSP state (audio thread only)
    private var sampleCounter: Double = 0
    private var stepIndex: Int = 0
    private var kickEnv: Float = 0
    private var kickPhase: Float = 0
    private var snareEnv: Float = 0
    private var snarePhase: Float = 0
    private var hatEnv: Float = 0
    private var clapEnv: Float = 0
    private var bassEnv: Float = 0
    private var bassPhase: Float = 0
    private var bassFreq: Float = 55
    private var leadEnv: Float = 0
    private var leadPhase: Float = 0
    private var leadFreq: Float = 220
    private var lp1: Float = 0
    private var lp2: Float = 0
    private var rng: UInt32 = 0x12345678

    var onStepChange: ((Int) -> Void)?

    func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    @inline(__always)
    private func nextNoise() -> Float {
        rng = rng &* 1664525 &+ 1013904223
        return Float(Int32(bitPattern: rng)) / Float(Int32.max)
    }

    @inline(__always)
    private func midiToFreq(_ note: Int) -> Float {
        return 440.0 * powf(2.0, Float(note - 69) / 12.0)
    }

    func render(frameCount: Int, sampleRate: Double, bufferList: UnsafeMutableAudioBufferListPointer) {
        lock.lock()
        let playing = isPlaying
        let currentBpm = bpm
        let cut = cutoff
        let res = resonance
        let localDrums = drums
        let localBass = bassNotes
        let localLead = leadNotes
        lock.unlock()

        if !playing {
            for buf in bufferList {
                if let ptr = buf.mData?.assumingMemoryBound(to: Float.self) {
                    for i in 0..<frameCount { ptr[i] = 0 }
                }
            }
            return
        }

        let sr = Float(sampleRate)
        let samplesPerStep = (sampleRate * 60.0) / (currentBpm * 4.0)
        var stepChangedTo: Int?

        for frame in 0..<frameCount {
            if sampleCounter <= 0 {
                let s = stepIndex
                if localDrums[0][s] { kickEnv = 1.0; kickPhase = 0 }
                if localDrums[1][s] { snareEnv = 1.0; snarePhase = 0 }
                if localDrums[2][s] { hatEnv = 1.0 }
                if localDrums[3][s] { clapEnv = 1.0 }
                if localBass[s] > 0 {
                    bassFreq = midiToFreq(localBass[s])
                    bassEnv = 1.0
                }
                if localLead[s] > 0 {
                    leadFreq = midiToFreq(localLead[s])
                    leadEnv = 1.0
                }
                stepChangedTo = s
                stepIndex = (stepIndex + 1) % 16
                sampleCounter += samplesPerStep
            }
            sampleCounter -= 1.0

            // Kick (pitch-swept sine)
            var kickSample: Float = 0
            if kickEnv > 0.001 {
                let f = 46.0 + 130.0 * kickEnv * kickEnv
                kickPhase += 2.0 * Float.pi * f / sr
                kickSample = sinf(kickPhase) * kickEnv * 0.65
                kickEnv *= 0.99945
            }

            // Snare (tone + noise)
            var snareSample: Float = 0
            if snareEnv > 0.001 {
                snarePhase += 2.0 * Float.pi * 185.0 / sr
                let body = sinf(snarePhase) * 0.35
                let snap = nextNoise() * 0.55
                snareSample = (body + snap) * snareEnv * 0.48
                snareEnv *= 0.9992
            }

            // Hi-Hat (crisp short noise)
            var hatSample: Float = 0
            if hatEnv > 0.001 {
                hatSample = nextNoise() * hatEnv * 0.22
                hatEnv *= 0.9978
            }

            // Clap (multi-burst noise)
            var clapSample: Float = 0
            if clapEnv > 0.001 {
                let burst: Float = (clapEnv > 0.85 || (clapEnv < 0.72 && clapEnv > 0.58) || clapEnv < 0.45) ? 1.0 : 0.2
                clapSample = nextNoise() * clapEnv * burst * 0.38
                clapEnv *= 0.9991
            }

            // Acid Bass (sawtooth through resonant 2-pole lowpass)
            var bassSample: Float = 0
            if bassEnv > 0.001 {
                bassPhase = (bassPhase + bassFreq / sr).truncatingRemainder(dividingBy: 1.0)
                let saw = 2.0 * bassPhase - 1.0
                let envCut = min(0.85, max(0.04, cut * 0.6 + bassEnv * 0.35))
                let fb = res * 3.2
                let input = saw - fb * lp2
                lp1 += envCut * (input - lp1)
                lp2 += envCut * (lp1 - lp2)
                bassSample = tanhf(lp2 * 1.4) * bassEnv * 0.34
                bassEnv *= 0.99955
            }

            // Pluck Lead (triangle + harmonic)
            var leadSample: Float = 0
            if leadEnv > 0.001 {
                leadPhase = (leadPhase + leadFreq / sr).truncatingRemainder(dividingBy: 1.0)
                let tri = 1.0 - 4.0 * abs(leadPhase - 0.5)
                let sub = sinf(leadPhase * 4.0 * Float.pi) * 0.3
                leadSample = (tri + sub) * leadEnv * 0.22
                leadEnv *= 0.9995
            }

            let mix = tanhf((kickSample + snareSample + hatSample + clapSample + bassSample + leadSample) * 0.9)
            for buf in bufferList {
                let ptr = buf.mData?.assumingMemoryBound(to: Float.self)
                ptr?[frame] = mix
            }
        }

        if let s = stepChangedTo {
            onStepChange?(s)
        }
    }

    func resetTransport() {
        lock.lock()
        sampleCounter = 0
        stepIndex = 0
        lock.unlock()
    }
}

@MainActor
final class GrooveboxStore: ObservableObject {
    @Published var isPlaying = false
    @Published var currentStep = 0
    @Published var bpm: Double = 124 {
        didSet { kernel.withLock { kernel.bpm = bpm } }
    }
    @Published var cutoff: Float = 0.62 {
        didSet { kernel.withLock { kernel.cutoff = cutoff } }
    }
    @Published var resonance: Float = 0.45 {
        didSet { kernel.withLock { kernel.resonance = resonance } }
    }
    @Published var pattern: SynthPattern = .acid
    @Published var drums: [[Bool]] = Array(repeating: Array(repeating: false, count: 16), count: 4)
    @Published var bassNotes: [Int] = Array(repeating: 0, count: 16)
    @Published var leadNotes: [Int] = Array(repeating: 0, count: 16)

    let trackNames = ["KICK", "SNARE", "HAT", "CLAP"]
    let bassScale = [0, 36, 39, 41, 43, 46, 48] // C minor pentatonic
    let leadScale = [0, 60, 63, 65, 67, 70, 72]

    private let engine = AVAudioEngine()
    private let kernel = AudioKernel()
    private var sourceNode: AVAudioSourceNode?

    init() {
        kernel.onStepChange = { [weak self] step in
            DispatchQueue.main.async {
                self?.currentStep = step
            }
        }
        loadPattern(.acid)
    }

    func togglePlay() {
        isPlaying ? stop() : start()
    }

    private func start() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let format = engine.outputNode.outputFormat(forBus: 0)
            let sr = format.sampleRate > 0 ? format.sampleRate : 44100.0

            if sourceNode == nil {
                let k = kernel
                let node = AVAudioSourceNode { _, _, frameCount, audioBufferList -> OSStatus in
                    k.render(frameCount: Int(frameCount), sampleRate: sr, bufferList: UnsafeMutableAudioBufferListPointer(audioBufferList))
                    return noErr
                }
                sourceNode = node
                engine.attach(node)
                engine.connect(node, to: engine.mainMixerNode, format: format)
            }
            kernel.resetTransport()
            kernel.withLock { kernel.isPlaying = true }
            if !engine.isRunning { try engine.start() }
            isPlaying = true
        } catch {
            isPlaying = false
        }
    }

    private func stop() {
        kernel.withLock { kernel.isPlaying = false }
        engine.stop()
        isPlaying = false
        currentStep = 0
    }

    func toggleDrum(track: Int, step: Int) {
        drums[track][step].toggle()
        syncKernel()
    }

    func cycleBass(step: Int) {
        let cur = bassNotes[step]
        let idx = bassScale.firstIndex(of: cur) ?? 0
        bassNotes[step] = bassScale[(idx + 1) % bassScale.count]
        syncKernel()
    }

    func cycleLead(step: Int) {
        let cur = leadNotes[step]
        let idx = leadScale.firstIndex(of: cur) ?? 0
        leadNotes[step] = leadScale[(idx + 1) % leadScale.count]
        syncKernel()
    }

    func loadPattern(_ p: SynthPattern) {
        pattern = p
        var d = Array(repeating: Array(repeating: false, count: 16), count: 4)
        var b = Array(repeating: 0, count: 16)
        var l = Array(repeating: 0, count: 16)

        switch p {
        case .acid:
            bpm = 128
            for i in stride(from: 0, to: 16, by: 4) { d[0][i] = true }
            d[1][4] = true; d[1][12] = true
            for i in stride(from: 2, to: 16, by: 4) { d[2][i] = true }
            d[2][7] = true; d[2][15] = true
            d[3][12] = true
            b = [36, 0, 36, 48, 0, 39, 36, 0, 41, 0, 36, 43, 0, 46, 39, 0]
            l = [0, 0, 67, 0, 0, 63, 0, 70, 0, 0, 65, 0, 72, 0, 67, 0]
        case .electro:
            bpm = 116
            d[0][0] = true; d[0][6] = true; d[0][10] = true
            d[1][4] = true; d[1][12] = true
            for i in stride(from: 0, to: 16, by: 2) { d[2][i] = true }
            d[3][4] = true; d[3][12] = true; d[3][15] = true
            b = [36, 0, 0, 39, 0, 0, 41, 0, 43, 0, 36, 0, 46, 0, 43, 39]
            l = [60, 0, 63, 0, 67, 0, 0, 65, 0, 67, 0, 70, 0, 0, 67, 0]
        case .chill:
            bpm = 92
            d[0][0] = true; d[0][7] = true; d[0][10] = true
            d[1][4] = true; d[1][12] = true
            for i in stride(from: 0, to: 16, by: 2) { d[2][i] = (i % 4 == 0) }
            b = [36, 0, 0, 0, 39, 0, 0, 0, 41, 0, 0, 0, 43, 0, 41, 0]
            l = [0, 67, 0, 63, 0, 0, 70, 0, 0, 65, 0, 67, 0, 72, 0, 0]
        case .clear:
            break
        }
        drums = d
        bassNotes = b
        leadNotes = l
        syncKernel()
    }

    private func syncKernel() {
        kernel.withLock {
            kernel.drums = drums
            kernel.bassNotes = bassNotes
            kernel.leadNotes = leadNotes
        }
    }

    func noteLabel(_ midi: Int) -> String {
        guard midi > 0 else { return "·" }
        let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        return names[midi % 12]
    }
}
