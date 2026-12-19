import Foundation
import AVFoundation
import Combine

final class ChipSynthEngine: ObservableObject {
    @Published var tracks: [[StepCell]] = DemoSongs.all[0].tracks
    @Published var muted: [Bool] = [false, false, false, false]
    @Published var bpm: Double = DemoSongs.all[0].bpm
    @Published var duty: Float = DemoSongs.all[0].duty
    @Published var swing: Double = 0.0
    @Published var isPlaying: Bool = false
    @Published var currentStep: Int = 0
    @Published var scopeSamples: [Float] = Array(repeating: 0, count: 96)
    @Published var exportStatus: String? = nil

    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let sampleRate: Double = 44100.0
    private let lock = NSLock()

    // Synth state (audio thread)
    private var stepSampleCounter: Double = 0
    private var audioStep: Int = 0
    private var phases: [Float] = [0, 0, 0, 0]
    private var fmModPhase: Float = 0
    private var envs: [Float] = [0, 0, 0, 0]
    private var freqs: [Float] = [440, 110, 880, 120]
    private var drumKind: Int = 36
    private var lfsr: UInt32 = 0xACE1
    private var scopeRing: [Float] = Array(repeating: 0, count: 96)
    private var scopeIdx: Int = 0

    // Mirrored state for lock-safe audio rendering
    private var renderTracks: [[StepCell]] = DemoSongs.all[0].tracks
    private var renderMuted: [Bool] = [false, false, false, false]
    private var renderBpm: Double = DemoSongs.all[0].bpm
    private var renderDuty: Float = DemoSongs.all[0].duty
    private var renderSwing: Double = 0.0
    private var renderPlaying: Bool = false

    init() {
        setupAudio()
    }

    func syncToAudio() {
        lock.lock()
        renderTracks = tracks
        renderMuted = muted
        renderBpm = bpm
        renderDuty = duty
        renderSwing = swing
        renderPlaying = isPlaying
        lock.unlock()
    }

    func loadSong(_ song: DemoSong) {
        tracks = song.tracks
        bpm = song.bpm
        duty = song.duty
        syncToAudio()
    }

    func clearAll() {
        tracks = ChannelKind.allCases.map { ch in
            Array(repeating: StepCell(active: false, midi: ch.defaultMidi), count: 16)
        }
        syncToAudio()
    }

    func togglePlay() {
        isPlaying.toggle()
        if isPlaying {
            do {
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
                try AVAudioSession.sharedInstance().setActive(true)
                if !engine.isRunning { try engine.start() }
            } catch {}
            lock.lock()
            stepSampleCounter = 0
            audioStep = 0
            lock.unlock()
        }
        syncToAudio()
    }

    private func setupAudio() {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self = self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let buf = abl[0].mData!.assumingMemoryBound(to: Float.self)

            self.lock.lock()
            let playing = self.renderPlaying
            let curBpm = max(60.0, self.renderBpm)
            let curDuty = self.renderDuty
            let curSwing = self.renderSwing
            let curTracks = self.renderTracks
            let curMuted = self.renderMuted
            self.lock.unlock()

            if !playing {
                for i in 0..<Int(frameCount) { buf[i] = 0 }
                return noErr
            }

            let baseStepSamples = self.sampleRate * (60.0 / curBpm) / 4.0
            let sr = Float(self.sampleRate)
            var stepChanged: Int? = nil

            for frame in 0..<Int(frameCount) {
                let swingMul = (self.audioStep % 2 == 0) ? (1.0 + curSwing * 0.25) : (1.0 - curSwing * 0.25)
                if self.stepSampleCounter <= 0 {
                    let s = self.audioStep
                    for ch in 0..<4 {
                        let cell = curTracks[ch][s]
                        if cell.active && !curMuted[ch] {
                            self.envs[ch] = 1.0
                            if ch == 3 {
                                self.drumKind = cell.midi
                                self.freqs[3] = (cell.midi == 36) ? 150.0 : 220.0
                            } else {
                                self.freqs[ch] = NoteHelper.freq(midi: cell.midi)
                            }
                        }
                    }
                    stepChanged = s
                    self.audioStep = (s + 1) % 16
                    self.stepSampleCounter = baseStepSamples * swingMul
                }
                self.stepSampleCounter -= 1.0

                // Ch 0: Pulse wave
                self.phases[0] = (self.phases[0] + self.freqs[0] / sr).truncatingRemainder(dividingBy: 1.0)
                let pulse: Float = (self.phases[0] < curDuty ? 1.0 : -1.0) * self.envs[0] * 0.22
                self.envs[0] *= 0.99978

                // Ch 1: 4-bit quantized Triangle bass
                self.phases[1] = (self.phases[1] + self.freqs[1] / sr).truncatingRemainder(dividingBy: 1.0)
                let rawTri = 1.0 - 4.0 * abs(self.phases[1] - 0.5)
                let quantTri = floorf(rawTri * 7.0) / 7.0
                let bass: Float = quantTri * self.envs[1] * 0.34
                self.envs[1] *= 0.99985

                // Ch 2: 2-op FM bell
                self.phases[2] = (self.phases[2] + self.freqs[2] / sr).truncatingRemainder(dividingBy: 1.0)
                self.fmModPhase = (self.fmModPhase + (self.freqs[2] * 3.0) / sr).truncatingRemainder(dividingBy: 1.0)
                let mod = sinf(self.fmModPhase * 2.0 * .pi) * 2.2 * self.envs[2]
                let fm: Float = sinf(self.phases[2] * 2.0 * .pi + mod) * self.envs[2] * 0.18
                self.envs[2] *= 0.99962

                // Ch 3: LFSR retro drums
                var drum: Float = 0
                if self.envs[3] > 0.001 {
                    let bit = ((self.lfsr >> 0) ^ (self.lfsr >> 2) ^ (self.lfsr >> 3) ^ (self.lfsr >> 5)) & 1
                    self.lfsr = (self.lfsr >> 1) | (bit << 15)
                    let noise = (self.lfsr & 1) == 1 ? Float(1.0) : Float(-1.0)
                    if self.drumKind == 36 {
                        self.phases[3] = (self.phases[3] + self.freqs[3] / sr).truncatingRemainder(dividingBy: 1.0)
                        self.freqs[3] = max(42.0, self.freqs[3] * 0.9991)
                        drum = sinf(self.phases[3] * 2.0 * .pi) * self.envs[3] * 0.48
                        self.envs[3] *= 0.9995
                    } else if self.drumKind == 38 {
                        drum = noise * self.envs[3] * 0.28
                        self.envs[3] *= 0.9991
                    } else if self.drumKind == 42 {
                        drum = noise * self.envs[3] * 0.18
                        self.envs[3] *= 0.9978
                    } else {
                        drum = noise * self.envs[3] * 0.20
                        self.envs[3] *= 0.9994
                    }
                }

                let mix = max(-0.95, min(0.95, pulse + bass + fm + drum))
                buf[frame] = mix
                if (frame & 3) == 0 {
                    self.scopeRing[self.scopeIdx] = mix
                    self.scopeIdx = (self.scopeIdx + 1) % self.scopeRing.count
                }
            }

            if let sc = stepChanged {
                let snap = self.scopeRing
                DispatchQueue.main.async {
                    self.currentStep = sc
                    self.scopeSamples = snap
                }
            }
            return noErr
        }

        sourceNode = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }

    func exportWavToFiles() {
        let totalSteps = 32 // 2 loops
        let stepSamples = Int(sampleRate * (60.0 / max(60.0, bpm)) / 4.0)
        let totalSamples = totalSteps * stepSamples
        var pcm = [Int16](repeating: 0, count: totalSamples)
        var ph: [Float] = [0, 0, 0, 0]
        var fmod: Float = 0
        var ev: [Float] = [0, 0, 0, 0]
        var fr: [Float] = [440, 110, 880, 120]
        var dk = 36
        var reg: UInt32 = 0xACE1
        let sr = Float(sampleRate)

        for idx in 0..<totalSamples {
            if idx % stepSamples == 0 {
                let s = (idx / stepSamples) % 16
                for ch in 0..<4 {
                    let cell = tracks[ch][s]
                    if cell.active && !muted[ch] {
                        ev[ch] = 1.0
                        if ch == 3 { dk = cell.midi; fr[3] = dk == 36 ? 150 : 220 }
                        else { fr[ch] = NoteHelper.freq(midi: cell.midi) }
                    }
                }
            }
            ph[0] = (ph[0] + fr[0] / sr).truncatingRemainder(dividingBy: 1.0)
            let p = (ph[0] < duty ? Float(1) : Float(-1)) * ev[0] * 0.22; ev[0] *= 0.99978
            ph[1] = (ph[1] + fr[1] / sr).truncatingRemainder(dividingBy: 1.0)
            let b = (floorf((1 - 4 * abs(ph[1] - 0.5)) * 7) / 7) * ev[1] * 0.34; ev[1] *= 0.99985
            ph[2] = (ph[2] + fr[2] / sr).truncatingRemainder(dividingBy: 1.0)
            fmod = (fmod + (fr[2] * 3) / sr).truncatingRemainder(dividingBy: 1.0)
            let f = sinf(ph[2] * 2 * .pi + sinf(fmod * 2 * .pi) * 2.2 * ev[2]) * ev[2] * 0.18; ev[2] *= 0.99962
            var d: Float = 0
            if ev[3] > 0.001 {
                let bit = ((reg >> 0) ^ (reg >> 2) ^ (reg >> 3) ^ (reg >> 5)) & 1
                reg = (reg >> 1) | (bit << 15)
                let n: Float = (reg & 1) == 1 ? 1 : -1
                if dk == 36 {
                    ph[3] = (ph[3] + fr[3] / sr).truncatingRemainder(dividingBy: 1.0)
                    fr[3] = max(42, fr[3] * 0.9991)
                    d = sinf(ph[3] * 2 * .pi) * ev[3] * 0.48; ev[3] *= 0.9995
                } else {
                    d = n * ev[3] * 0.22; ev[3] *= (dk == 42 ? 0.9978 : 0.9992)
                }
            }
            let sample = max(-0.98, min(0.98, p + b + f + d))
            pcm[idx] = Int16(sample * 32767.0)
        }

        var data = Data()
        let dataSize = UInt32(pcm.count * 2)
        func appendLE<T: FixedWidthInteger>(_ v: T) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        data.append("RIFF".data(using: .ascii)!)
        appendLE(UInt32(36) + dataSize)
        data.append("WAVEfmt ".data(using: .ascii)!)
        appendLE(UInt32(16))
        appendLE(UInt16(1))
        appendLE(UInt16(1))
        appendLE(UInt32(44100))
        appendLE(UInt32(88200))
        appendLE(UInt16(2))
        appendLE(UInt16(16))
        data.append("data".data(using: .ascii)!)
        appendLE(dataSize)
        pcm.withUnsafeBytes { data.append(contentsOf: $0) }

        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let file = dir.appendingPathComponent("chiptune-\(Int(Date().timeIntervalSince1970)).wav")
        do {
            try data.write(to: file)
            exportStatus = "Saved \(file.lastPathComponent) to Files"
        } catch {
            exportStatus = "Export failed: \(error.localizedDescription)"
        }
    }
}
