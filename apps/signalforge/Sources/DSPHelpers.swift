import Foundation
import Accelerate

enum DSPHelpers {
    static let noteNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    static func frequencyToNote(_ freq: Float) -> (name: String, cents: Int) {
        guard freq > 20, freq.isFinite else { return ("--", 0) }
        let midi = 69.0 + 12.0 * log2(Double(freq) / 440.0)
        let rounded = Int(midi.rounded())
        let cents = Int(((midi - Double(rounded)) * 100.0).rounded())
        let idx = ((rounded % 12) + 12) % 12
        let octave = (rounded / 12) - 1
        return ("\(noteNames[idx])\(octave)", cents)
    }

    static func goertzelPower(samples: [Float], targetFreq: Float, sampleRate: Float) -> Float {
        let n = samples.count
        guard n > 0 else { return 0 }
        let k = Int(0.5 + (Float(n) * targetFreq) / sampleRate)
        let omega = (2.0 * Float.pi * Float(k)) / Float(n)
        let coeff = 2.0 * cos(omega)
        var s0: Float = 0
        var s1: Float = 0
        var s2: Float = 0
        for x in samples {
            s0 = x + coeff * s1 - s2
            s2 = s1
            s1 = s0
        }
        return s1 * s1 + s2 * s2 - coeff * s1 * s2
    }

    static func computeMagnitudeDB(samples: [Float], fftSize: Int) -> [Float] {
        let log2n = vDSP_Length(log2(Float(fftSize)))
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else { return [] }
        defer { vDSP_destroy_fftsetup(setup) }

        var windowed = [Float](repeating: 0, count: fftSize)
        var window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        let count = min(samples.count, fftSize)
        for i in 0..<count { windowed[i] = samples[i] * window[i] }

        let half = fftSize / 2
        var realp = [Float](repeating: 0, count: half)
        var imagp = [Float](repeating: 0, count: half)
        var mags = [Float](repeating: -100, count: half)

        realp.withUnsafeMutableBufferPointer { rBuf in
            imagp.withUnsafeMutableBufferPointer { iBuf in
                var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                windowed.withUnsafeBufferPointer { wBuf in
                    wBuf.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) { cPtr in
                        vDSP_ctoz(cPtr, 2, &split, 1, vDSP_Length(half))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                var sq = [Float](repeating: 0, count: half)
                vDSP_zvmags(&split, 1, &sq, 1, vDSP_Length(half))
                var scale = 1.0 / Float(fftSize * fftSize)
                vDSP_vsmul(sq, 1, &scale, &sq, 1, vDSP_Length(half))
                var zeroRef: Float = 1.0
                vDSP_vdbcon(sq, 1, &zeroRef, &mags, 1, vDSP_Length(half), 0)
            }
        }
        return mags.map { $0.isFinite ? max(-100, min(0, $0)) : -100 }
    }
}
