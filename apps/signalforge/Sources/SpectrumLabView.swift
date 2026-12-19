import SwiftUI
import AVFoundation
import Accelerate

@MainActor
final class SpectrumEngine: ObservableObject {
    @Published var isRunning = false
    @Published var bins: [Float] = Array(repeating: -100, count: 128)
    @Published var waterfall: [[Float]] = []
    @Published var peakFreq: Float = 0
    @Published var rmsDB: Float = -100
    @Published var noteLabel: String = "--"
    @Published var centsOffset: Int = 0
    @Published var errorMessage: String?

    private let engine = AVAudioEngine()
    private let fftSize = 2048
    private var ring: [Float] = []

    func toggle() {
        isRunning ? stop() : start()
    }

    func start() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .mixWithOthers])
            try session.setActive(true)

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            let sampleRate = Float(format.sampleRate > 0 ? format.sampleRate : 44100)

            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                guard let self, let ch = buffer.floatChannelData?[0] else { return }
                let count = Int(buffer.frameLength)
                let slice = Array(UnsafeBufferPointer(start: ch, count: count))

                var rms: Float = 0
                vDSP_rmsqv(slice, 1, &rms, vDSP_Length(count))
                let db = max(-100, 20 * log10(max(rms, 1e-6)))

                Task { @MainActor in
                    self.ring.append(contentsOf: slice)
                    if self.ring.count > self.fftSize {
                        self.ring.removeFirst(self.ring.count - self.fftSize)
                    }
                    guard self.ring.count == self.fftSize else { return }
                    let rawMags = DSPHelpers.computeMagnitudeDB(samples: self.ring, fftSize: self.fftSize)
                    guard !rawMags.isEmpty else { return }

                    // Peak bin
                    var maxVal: Float = -100
                    var maxIdx: vDSP_Length = 0
                    vDSP_maxvi(rawMags, 1, &maxVal, &maxIdx, vDSP_Length(rawMags.count))
                    let freq = Float(maxIdx) * sampleRate / Float(self.fftSize)
                    let pitch = DSPHelpers.frequencyToNote(freq)

                    // Downsample into 128 log-spaced display bins
                    var display = [Float](repeating: -100, count: 128)
                    let minF: Float = 30
                    let maxF: Float = min(sampleRate / 2, 18000)
                    for i in 0..<128 {
                        let t0 = Float(i) / 128.0
                        let t1 = Float(i + 1) / 128.0
                        let f0 = minF * pow(maxF / minF, t0)
                        let f1 = minF * pow(maxF / minF, t1)
                        let b0 = max(1, min(rawMags.count - 1, Int(f0 * Float(self.fftSize) / sampleRate)))
                        let b1 = max(b0, min(rawMags.count - 1, Int(f1 * Float(self.fftSize) / sampleRate)))
                        var peak: Float = -100
                        for b in b0...b1 { peak = max(peak, rawMags[b]) }
                        display[i] = peak
                    }

                    self.bins = display
                    self.rmsDB = db
                    self.peakFreq = freq
                    self.noteLabel = pitch.name
                    self.centsOffset = pitch.cents
                    self.waterfall.insert(display, at: 0)
                    if self.waterfall.count > 90 { self.waterfall.removeLast() }
                }
            }

            engine.prepare()
            try engine.start()
            isRunning = true
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            isRunning = false
        }
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRunning = false
    }
}

struct SpectrumLabView: View {
    @StateObject private var spectrum = SpectrumEngine()

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    MetricPill(title: "PEAK", value: String(format: "%.1f Hz", spectrum.peakFreq))
                    MetricPill(title: "NOTE", value: "\(spectrum.noteLabel) (\(spectrum.centsOffset >= 0 ? "+" : "")\(spectrum.centsOffset)c)")
                    MetricPill(title: "LEVEL", value: String(format: "%.1f dB", spectrum.rmsDB))
                }

                // Live FFT Spectrum
                Canvas { ctx, size in
                    let w = size.width
                    let h = size.height
                    let step = w / CGFloat(max(1, spectrum.bins.count))
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: h))
                    for (i, db) in spectrum.bins.enumerated() {
                        let norm = CGFloat((db + 100) / 100).clamped(to: 0...1)
                        let x = CGFloat(i) * step
                        let y = h - norm * h
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                    path.addLine(to: CGPoint(x: w, y: h))
                    path.closeSubpath()
                    ctx.fill(path, with: .linearGradient(
                        Gradient(colors: [.cyan.opacity(0.65), .blue.opacity(0.1)]),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: 0, y: h)
                    ))
                    ctx.stroke(path, with: .color(.cyan), lineWidth: 1.5)
                }
                .frame(height: 170)
                .background(Color.black.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 12))

                // Waterfall Spectrogram
                Canvas { ctx, size in
                    let rows = spectrum.waterfall.count
                    guard rows > 0 else { return }
                    let rowH = size.height / 90.0
                    let colW = size.width / 128.0
                    for (r, row) in spectrum.waterfall.enumerated() {
                        let y = CGFloat(r) * rowH
                        for (c, db) in row.enumerated() {
                            let norm = Double((db + 95) / 85).clamped(to: 0...1)
                            guard norm > 0.08 else { continue }
                            let color = Color(hue: 0.65 - norm * 0.6, saturation: 0.9, brightness: 0.25 + norm * 0.75)
                            ctx.fill(Path(CGRect(x: CGFloat(c) * colW, y: y, width: colW + 0.5, height: rowH + 0.5)), with: .color(color))
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: 12))

                if let err = spectrum.errorMessage {
                    Text(err).font(.caption).foregroundStyle(.red)
                }

                Button(action: spectrum.toggle) {
                    Label(spectrum.isRunning ? "Stop Analyzer" : "Start Live FFT", systemImage: spectrum.isRunning ? "stop.fill" : "mic.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(spectrum.isRunning ? .red : .cyan)
            }
            .padding()
            .navigationTitle("Spectrum & Waterfall")
        }
    }
}

struct MetricPill: View {
    let title: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.system(.caption, design: .monospaced)).bold().lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
