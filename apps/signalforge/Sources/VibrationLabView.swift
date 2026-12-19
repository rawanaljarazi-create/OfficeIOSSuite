import SwiftUI
import CoreMotion
import Accelerate

@MainActor
final class VibrationEngine: ObservableObject {
    @Published var isRunning = false
    @Published var history: [Float] = Array(repeating: 0, count: 128)
    @Published var peakG: Float = 0
    @Published var dominantHz: Float = 0
    @Published var axes: (x: Double, y: Double, z: Double) = (0, 0, 0)

    private let motion = CMMotionManager()
    private let sampleRate: Float = 100.0

    func toggle() {
        isRunning ? stop() : start()
    }

    func start() {
        guard motion.isAccelerometerAvailable else { return }
        motion.accelerometerUpdateInterval = 1.0 / Double(sampleRate)
        motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let self, let a = data?.acceleration else { return }
            self.axes = (a.x, a.y, a.z)
            let sumSq: Double = a.x * a.x + a.y * a.y + a.z * a.z
            let mag = Float(sqrt(sumSq) - 1.0)
            self.history.append(mag)
            if self.history.count > 128 { self.history.removeFirst() }
            self.peakG = max(self.peakG * 0.98, abs(mag))

            if self.history.count == 128 {
                let mags = DSPHelpers.computeMagnitudeDB(samples: self.history, fftSize: 128)
                if mags.count > 2 {
                    var bestVal: Float = -100
                    var bestIdx = 1
                    for i in 1..<mags.count {
                        if mags[i] > bestVal {
                            bestVal = mags[i]
                            bestIdx = i
                        }
                    }
                    self.dominantHz = Float(bestIdx) * self.sampleRate / 128.0
                }
            }
        }
        isRunning = true
    }

    func stop() {
        motion.stopAccelerometerUpdates()
        isRunning = false
    }
}

struct VibrationLabView: View {
    @StateObject private var vib = VibrationEngine()

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    MetricPill(title: "PEAK DELTA", value: String(format: "%.3f g", vib.peakG))
                    MetricPill(title: "RESONANCE", value: String(format: "%.1f Hz", vib.dominantHz))
                }

                Canvas { ctx, size in
                    let mid = size.height / 2
                    let step = size.width / CGFloat(max(1, vib.history.count - 1))
                    var path = Path()
                    for (i, val) in vib.history.enumerated() {
                        let x = CGFloat(i) * step
                        let y = mid - CGFloat(val).clamped(to: -1.5...1.5) * (size.height * 0.3)
                        if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                    }
                    ctx.stroke(path, with: .color(.green), lineWidth: 2)
                }
                .frame(height: 220)
                .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))

                HStack(spacing: 12) {
                    MetricPill(title: "X", value: String(format: "%+.3f", vib.axes.x))
                    MetricPill(title: "Y", value: String(format: "%+.3f", vib.axes.y))
                    MetricPill(title: "Z", value: String(format: "%+.3f", vib.axes.z))
                }

                Button(action: vib.toggle) {
                    Label(vib.isRunning ? "Stop Seismometer" : "Start 100Hz Seismometer", systemImage: vib.isRunning ? "stop.fill" : "waveform")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(vib.isRunning ? .red : .green)

                Spacer()
            }
            .padding()
            .navigationTitle("Vibration & Seismo")
        }
    }
}
