import AVFoundation
import Accelerate
import SwiftUI

enum WaveformType: String, CaseIterable, Identifiable {
    case sine = "Sine"
    case square = "Square"
    case triangle = "Triangle"
    case saw = "Saw"
    case whiteNoise = "White"
    case pinkNoise = "Pink"
    var id: String { rawValue }
}

final class AudioDSPEngine: ObservableObject {
    static let fftSize = 2048
    static let binCount = fftSize / 2
    static let waterfallRows = 64

    @Published var isRunning = false
    @Published var magnitudes: [Float] = Array(repeating: -100, count: 128)
    @Published var peakHold: [Float] = Array(repeating: -100, count: 128)
    @Published var waterfall: [[Float]] = Array(repeating: Array(repeating: -100, count: 64), count: 64)
    @Published var dominantFreq: Double = 0
    @Published var detectedNote: String = "—"
    @Published var rmsDB: Double = -96
    @Published var peakDB: Double = -96
    @Published var crestFactorDB: Double = 0
    @Published var lastRT60Seconds: Double? = nil
    @Published var decodedModemText: String = ""
    @Published var isModemListening = false
    @Published var isTransmitting = false

    // Signal generator state
    @Published var genEnabled = false { didSet { syncGenerator() } }
    @Published var waveform: WaveformType = .sine { didSet { syncGenerator() } }
    @Published var genFreq: Double = 440 { didSet { syncGenerator() } }
    @Published var genGain: Double = 0.25 { didSet { syncGenerator() } }
    @Published var sweepEnabled = false { didSet { syncGenerator() } }

    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let fftSetup: FFTSetup?
    private var window: [Float]
    private var sampleRate: Double = 48000

    // Lock-free-ish audio render state
    private var phase: Double = 0
    private var sweepPhase: Double = 0
    private var pinkState: [Double] = Array(repeating: 0, count: 7)
    private var activeGenEnabled = false
    private var activeWaveform: WaveformType = .sine
    private var activeFreq: Double = 440
    private var activeGain: Double = 0.25
    private var activeSweep = false

    // RT60 impulse tracking
    private var impulseStartTime: CFAbsoluteTime?
    private var impulsePeakDB: Double = -96

    // BFSK modem state (mark = 18200 Hz, space = 17200 Hz or audible 2400/1800 Hz)
    @Published var ultrasonicMode = false
    private var txBits: [UInt8] = []
    private var txBitIndex = 0
    private var txSampleInBit = 0
    private let samplesPerBit = 1920 // ~40ms @ 48kHz (25 baud)
    private var rxBuffer: [Float] = []
    private var rxBits: [UInt8] = []

    init() {
        let log2n = vDSP_Length(log2(Double(Self.fftSize)))
        self.fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
        self.window = [Float](repeating: 0, count: Self.fftSize)
        vDSP_hann_window(&self.window, vDSP_Length(Self.fftSize), Int32(vDSP_HANN_NORM))
    }

    deinit {
        stop()
        if let setup = fftSetup {
            vDSP_destroy_fftsetup(setup)
        }
    }

    private func syncGenerator() {
        activeGenEnabled = genEnabled
        activeWaveform = waveform
        activeFreq = genFreq
        activeGain = genGain
        activeSweep = sweepEnabled
    }

    func start() {
        guard !isRunning else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .mixWithOthers])
            try session.setPreferredIOBufferDuration(0.01)
            try session.setActive(true)
        } catch {
            return
        }

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        sampleRate = format.sampleRate > 0 ? format.sampleRate : 48000

        let outFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let node = AVAudioSourceNode(format: outFormat) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let buf = abl[0].mData!.assumingMemoryBound(to: Float.self)
            let twoPi = 2.0 * Double.pi
            let fMark = self.ultrasonicMode ? 18200.0 : 2400.0
            let fSpace = self.ultrasonicMode ? 17200.0 : 1800.0

            for i in 0..<Int(frameCount) {
                var sample: Double = 0

                if !self.txBits.isEmpty {
                    let bit = self.txBits[self.txBitIndex]
                    let f = bit == 1 ? fMark : fSpace
                    self.phase += twoPi * f / self.sampleRate
                    if self.phase > twoPi { self.phase -= twoPi }
                    sample = sin(self.phase) * 0.45
                    self.txSampleInBit += 1
                    if self.txSampleInBit >= self.samplesPerBit {
                        self.txSampleInBit = 0
                        self.txBitIndex += 1
                        if self.txBitIndex >= self.txBits.count {
                            self.txBits.removeAll()
                            self.txBitIndex = 0
                            DispatchQueue.main.async { self.isTransmitting = false }
                        }
                    }
                } else if self.activeGenEnabled {
                    var freq = self.activeFreq
                    if self.activeSweep {
                        self.sweepPhase += 1.0 / (self.sampleRate * 4.0)
                        if self.sweepPhase >= 1.0 { self.sweepPhase -= 1.0 }
                        freq = 40.0 * pow(400.0, self.sweepPhase) // 40 Hz -> 16 kHz log sweep
                    }
                    self.phase += twoPi * freq / self.sampleRate
                    if self.phase > twoPi { self.phase -= twoPi }
                    let p = self.phase / twoPi

                    switch self.activeWaveform {
                    case .sine:
                        sample = sin(self.phase)
                    case .square:
                        sample = p < 0.5 ? 1.0 : -1.0
                    case .triangle:
                        sample = 1.0 - 4.0 * abs(p - 0.5)
                    case .saw:
                        sample = 2.0 * p - 1.0
                    case .whiteNoise:
                        sample = Double.random(in: -1...1)
                    case .pinkNoise:
                        let w = Double.random(in: -1...1)
                        self.pinkState[0] = 0.99886 * self.pinkState[0] + w * 0.0555179
                        self.pinkState[1] = 0.99332 * self.pinkState[1] + w * 0.0750759
                        self.pinkState[2] = 0.96900 * self.pinkState[2] + w * 0.1538520
                        self.pinkState[3] = 0.86650 * self.pinkState[3] + w * 0.3104856
                        self.pinkState[4] = 0.55000 * self.pinkState[4] + w * 0.5329522
                        self.pinkState[5] = -0.7616 * self.pinkState[5] - w * 0.0168980
                        sample = (self.pinkState[0] + self.pinkState[1] + self.pinkState[2] +
                                  self.pinkState[3] + self.pinkState[4] + self.pinkState[5] +
                                  self.pinkState[6] + w * 0.5362) * 0.11
                        self.pinkState[6] = w * 0.115926
                    }
                    sample *= self.activeGain
                }
                buf[i] = Float(sample)
            }
            return noErr
        }

        sourceNode = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: outFormat)

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(Self.fftSize), format: format) { [weak self] buffer, _ in
            self?.processInput(buffer: buffer)
        }

        do {
            try engine.start()
            isRunning = true
        } catch {
            stop()
        }
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        if let node = sourceNode {
            engine.detach(node)
            sourceNode = nil
        }
        isRunning = false
    }

    func resetPeaks() {
        peakHold = Array(repeating: -100, count: 128)
        lastRT60Seconds = nil
    }

    func transmitModem(text: String) {
        guard !text.isEmpty else { return }
        if !isRunning { start() }
        var bits: [UInt8] = [1, 0, 1, 0, 1, 1, 0, 0] // preamble
        for byte in text.utf8 {
            bits.append(0) // start bit
            for b in 0..<8 {
                bits.append((byte >> b) & 1)
            }
            bits.append(1) // stop bit
        }
        txBitIndex = 0
        txSampleInBit = 0
        txBits = bits
        isTransmitting = true
    }

    private func goertzelPower(samples: [Float], targetFreq: Double) -> Double {
        let n = samples.count
        let k = Int(0.5 + (Double(n) * targetFreq) / sampleRate)
        let omega = (2.0 * Double.pi * Double(k)) / Double(n)
        let coeff = 2.0 * cos(omega)
        var q0 = 0.0, q1 = 0.0, q2 = 0.0
        for s in samples {
            q0 = coeff * q1 - q2 + Double(s)
            q2 = q1
            q1 = q0
        }
        return q1 * q1 + q2 * q2 - q1 * q2 * coeff
    }

    private func processInput(buffer: AVAudioPCMBuffer) {
        guard let channelData = buffer.floatChannelData?[0], let fftSetup else { return }
        let frameCount = Int(buffer.frameLength)
        let n = min(frameCount, Self.fftSize)
        var samples = [Float](repeating: 0, count: Self.fftSize)
        for i in 0..<n { samples[i] = channelData[i] }

        // RMS, peak, crest factor
        var rms: Float = 0
        var peak: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(n))
        vDSP_maxmgv(samples, 1, &peak, vDSP_Length(n))
        let rmsVal = 20.0 * log10(max(Double(rms), 1e-5))
        let peakVal = 20.0 * log10(max(Double(peak), 1e-5))
        let crest = max(0, peakVal - rmsVal)

        // RT60 clap/impulse decay detector
        var measuredRT60: Double? = nil
        let now = CFAbsoluteTimeGetCurrent()
        if rmsVal > -18 && impulseStartTime == nil {
            impulseStartTime = now
            impulsePeakDB = rmsVal
        } else if let start = impulseStartTime {
            if rmsVal > impulsePeakDB { impulsePeakDB = rmsVal }
            if rmsVal <= impulsePeakDB - 30.0 {
                measuredRT60 = (now - start) * 2.0 // extrapolate -30 dB to -60 dB
                impulseStartTime = nil
            } else if now - start > 4.0 {
                impulseStartTime = nil
            }
        }

        // Optional BFSK modem receive
        if isModemListening {
            rxBuffer.append(contentsOf: samples.prefix(n))
            let fMark = ultrasonicMode ? 18200.0 : 2400.0
            let fSpace = ultrasonicMode ? 17200.0 : 1800.0
            while rxBuffer.count >= samplesPerBit {
                let chunk = Array(rxBuffer.prefix(samplesPerBit))
                rxBuffer.removeFirst(samplesPerBit)
                let pMark = goertzelPower(samples: chunk, targetFreq: fMark)
                let pSpace = goertzelPower(samples: chunk, targetFreq: fSpace)
                if max(pMark, pSpace) > 0.05 {
                    rxBits.append(pMark > pSpace ? 1 : 0)
                    if rxBits.count >= 10 {
                        if rxBits[0] == 0 && rxBits[9] == 1 {
                            var byte: UInt8 = 0
                            for b in 0..<8 { byte |= (rxBits[b + 1] << b) }
                            if byte >= 32 && byte <= 126 {
                                let ch = String(UnicodeScalar(byte))
                                DispatchQueue.main.async { self.decodedModemText.append(ch) }
                                rxBits.removeFirst(10)
                                continue
                            }
                        }
                        rxBits.removeFirst()
                    }
                }
            }
        }

        // Apply Hann window + vDSP FFT
        var windowed = [Float](repeating: 0, count: Self.fftSize)
        vDSP_vmul(samples, 1, window, 1, &windowed, 1, vDSP_Length(Self.fftSize))

        var real = [Float](repeating: 0, count: Self.binCount)
        var imag = [Float](repeating: 0, count: Self.binCount)
        var mags = [Float](repeating: 0, count: Self.binCount)

        real.withUnsafeMutableBufferPointer { rPtr in
            imag.withUnsafeMutableBufferPointer { iPtr in
                var split = DSPSplitComplex(realp: rPtr.baseAddress!, imagp: iPtr.baseAddress!)
                windowed.withUnsafeBytes { raw in
                    let complexPtr = raw.bindMemory(to: DSPComplex.self).baseAddress!
                    vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(Self.binCount))
                }
                let log2n = vDSP_Length(log2(Double(Self.fftSize)))
                vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &mags, 1, vDSP_Length(Self.binCount))
            }
        }

        // Dominant frequency
        var maxMag: Float = 0
        var maxIdx: vDSP_Length = 0
        vDSP_maxvi(mags, 1, &maxMag, &maxIdx, vDSP_Length(Self.binCount))
        let domFreq = Double(maxIdx) * sampleRate / Double(Self.fftSize)
        let noteName = Self.frequencyToNote(domFreq, active: rmsVal > -62)

        // Downsample into 128 log-spaced display bins & 64 waterfall bins
        var displayBins = [Float](repeating: -100, count: 128)
        for i in 0..<128 {
            let f0 = 30.0 * pow(sampleRate / 60.0, Double(i) / 128.0)
            let bin = min(Self.binCount - 1, max(1, Int(f0 * Double(Self.fftSize) / sampleRate)))
            let db = 10.0 * log10(max(Double(mags[bin]), 1e-10)) - 42.0
            displayBins[i] = Float(max(-100.0, min(0.0, db)))
        }
        let wfRow = stride(from: 0, to: 128, by: 2).map { displayBins[$0] }

        DispatchQueue.main.async {
            self.rmsDB = rmsVal
            self.peakDB = peakVal
            self.crestFactorDB = crest
            self.dominantFreq = rmsVal > -62 ? domFreq : 0
            self.detectedNote = noteName
            self.magnitudes = displayBins
            for i in 0..<128 {
                self.peakHold[i] = max(displayBins[i], self.peakHold[i] - 0.35)
            }
            self.waterfall.insert(wfRow, at: 0)
            if self.waterfall.count > Self.waterfallRows {
                self.waterfall.removeLast()
            }
            if let rt = measuredRT60 {
                self.lastRT60Seconds = rt
            }
        }
    }

    static func frequencyToNote(_ freq: Double, active: Bool) -> String {
        guard active, freq >= 20, freq <= 20000 else { return "—" }
        let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        let midi = Int(round(69.0 + 12.0 * log2(freq / 440.0)))
        let name = names[((midi % 12) + 12) % 12]
        let octave = (midi / 12) - 1
        return "\(name)\(octave)"
    }
}
