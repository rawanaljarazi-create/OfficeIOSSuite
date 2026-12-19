import CoreGraphics
import Foundation
import SwiftUI

enum MorphoMode: String, CaseIterable, Identifiable {
    case reactionDiffusion = "Reaction"
    case gameOfLife = "Life"
    case briansBrain = "Brain"
    var id: String { rawValue }
}

enum RDPreset: String, CaseIterable, Identifiable {
    case coral = "Coral"
    case mitosis = "Mitosis"
    case mazes = "Mazes"
    case solitons = "Solitons"
    case worms = "Worms"
    var id: String { rawValue }

    var params: (f: Float, k: Float) {
        switch self {
        case .coral: return (0.0545, 0.0620)
        case .mitosis: return (0.0367, 0.0649)
        case .mazes: return (0.0290, 0.0570)
        case .solitons: return (0.0300, 0.0620)
        case .worms: return (0.0780, 0.0610)
        }
    }
}

final class MorphoEngine: ObservableObject {
    let size = 128
    private var count: Int { size * size }

    // Gray-Scott reaction-diffusion buffers
    private var u: [Float]
    private var v: [Float]
    private var uNext: [Float]
    private var vNext: [Float]

    // Discrete cellular automata buffers (0 = dead, 1 = alive, 2 = dying for Brian's Brain)
    private var ca: [UInt8]
    private var caNext: [UInt8]
    private var rgba: [UInt8]

    @Published var frameImage: CGImage?
    @Published var mode: MorphoMode = .reactionDiffusion {
        didSet { resetCurrentMode() }
    }
    @Published var rdPreset: RDPreset = .coral {
        didSet {
            feed = rdPreset.params.f
            kill = rdPreset.params.k
        }
    }
    @Published var feed: Float = 0.0545
    @Published var kill: Float = 0.0620
    @Published var isPaused: Bool = false
    @Published var generation: Int = 0

    private let colorSpace = CGColorSpaceCreateDeviceRGB()

    init() {
        let n = 128 * 128
        u = [Float](repeating: 1.0, count: n)
        v = [Float](repeating: 0.0, count: n)
        uNext = [Float](repeating: 1.0, count: n)
        vNext = [Float](repeating: 0.0, count: n)
        ca = [UInt8](repeating: 0, count: n)
        caNext = [UInt8](repeating: 0, count: n)
        rgba = [UInt8](repeating: 255, count: n * 4)
        seedReactionDiffusion()
        renderFrame()
    }

    func resetCurrentMode() {
        generation = 0
        switch mode {
        case .reactionDiffusion:
            seedReactionDiffusion()
        case .gameOfLife:
            seedGliderGun()
        case .briansBrain:
            seedBrainBurst()
        }
        renderFrame()
    }

    func clear() {
        generation = 0
        for i in 0..<count {
            u[i] = 1.0
            v[i] = 0.0
            ca[i] = 0
        }
        renderFrame()
    }

    func seedReactionDiffusion() {
        for i in 0..<count {
            u[i] = 1.0
            v[i] = 0.0
        }
        // Drop several chemical seeds
        let centers = [(64, 64), (44, 48), (84, 80), (50, 86), (80, 44)]
        for (cx, cy) in centers {
            for dy in -5...5 {
                for dx in -5...5 where dx * dx + dy * dy <= 25 {
                    let x = (cx + dx + size) % size
                    let y = (cy + dy + size) % size
                    let i = y * size + x
                    u[i] = 0.50
                    v[i] = 0.25 + Float.random(in: 0...0.05)
                }
            }
        }
    }

    func seedGliderGun() {
        for i in 0..<count { ca[i] = 0 }
        let gun: [(Int, Int)] = [
            (1,5),(1,6),(2,5),(2,6),
            (11,5),(11,6),(11,7),(12,4),(12,8),(13,3),(13,9),(14,3),(14,9),
            (15,6),(16,4),(16,8),(17,5),(17,6),(17,7),(18,6),
            (21,3),(21,4),(21,5),(22,3),(22,4),(22,5),(23,2),(23,6),
            (25,1),(25,2),(25,6),(25,7),
            (35,3),(35,4),(36,3),(36,4)
        ]
        let ox = 20
        let oy = 24
        for (gx, gy) in gun {
            let x = (ox + gx) % size
            let y = (oy + gy) % size
            ca[y * size + x] = 1
        }
        // Add a second rotated soup patch
        for y in 74..<104 {
            for x in 68..<104 where Int.random(in: 0..<5) == 0 {
                ca[y * size + x] = 1
            }
        }
    }

    func seedBrainBurst() {
        for i in 0..<count { ca[i] = 0 }
        let c = size / 2
        for y in (c - 12)...(c + 12) {
            for x in (c - 12)...(c + 12) {
                if Int.random(in: 0..<3) == 0 {
                    ca[y * size + x] = 1
                }
            }
        }
    }

    func paint(nx: Float, ny: Float) {
        let cx = max(0, min(size - 1, Int(nx * Float(size))))
        let cy = max(0, min(size - 1, Int(ny * Float(size))))
        let rad = mode == .reactionDiffusion ? 4 : 3
        for dy in -rad...rad {
            for dx in -rad...rad where dx * dx + dy * dy <= rad * rad {
                let x = (cx + dx + size) % size
                let y = (cy + dy + size) % size
                let i = y * size + x
                if mode == .reactionDiffusion {
                    u[i] = 0.50
                    v[i] = 0.28
                } else {
                    ca[i] = 1
                }
            }
        }
        if isPaused { renderFrame() }
    }

    func step() {
        guard !isPaused else { return }
        switch mode {
        case .reactionDiffusion:
            stepReactionDiffusion(substeps: 6)
        case .gameOfLife:
            stepGameOfLife()
        case .briansBrain:
            stepBriansBrain()
        }
        generation += 1
        renderFrame()
    }

    private func stepReactionDiffusion(substeps: Int) {
        let s = size
        let dU: Float = 1.0
        let dV: Float = 0.5
        let f = feed
        let k = kill

        for _ in 0..<substeps {
            for y in 0..<s {
                let ym = (y == 0 ? s - 1 : y - 1) * s
                let y0 = y * s
                let yp = (y == s - 1 ? 0 : y + 1) * s
                for x in 0..<s {
                    let xm = x == 0 ? s - 1 : x - 1
                    let xp = x == s - 1 ? 0 : x + 1
                    let i = y0 + x

                    let uVal = u[i]
                    let vVal = v[i]

                    let lapU =
                        0.20 * (u[y0 + xm] + u[y0 + xp] + u[ym + x] + u[yp + x]) +
                        0.05 * (u[ym + xm] + u[ym + xp] + u[yp + xm] + u[yp + xp]) - uVal
                    let lapV =
                        0.20 * (v[y0 + xm] + v[y0 + xp] + v[ym + x] + v[yp + x]) +
                        0.05 * (v[ym + xm] + v[ym + xp] + v[yp + xm] + v[yp + xp]) - vVal

                    let uvv = uVal * vVal * vVal
                    let nu = uVal + (dU * lapU - uvv + f * (1.0 - uVal))
                    let nv = vVal + (dV * lapV + uvv - (f + k) * vVal)

                    uNext[i] = min(1.0, max(0.0, nu))
                    vNext[i] = min(1.0, max(0.0, nv))
                }
            }
            swap(&u, &uNext)
            swap(&v, &vNext)
        }
    }

    private func stepGameOfLife() {
        let s = size
        for y in 0..<s {
            let ym = (y == 0 ? s - 1 : y - 1) * s
            let y0 = y * s
            let yp = (y == s - 1 ? 0 : y + 1) * s
            for x in 0..<s {
                let xm = x == 0 ? s - 1 : x - 1
                let xp = x == s - 1 ? 0 : x + 1
                let n = Int(ca[ym + xm]) + Int(ca[ym + x]) + Int(ca[ym + xp])
                      + Int(ca[y0 + xm]) + Int(ca[y0 + xp])
                      + Int(ca[yp + xm]) + Int(ca[yp + x]) + Int(ca[yp + xp])
                let alive = ca[y0 + x] == 1
                caNext[y0 + x] = (alive && (n == 2 || n == 3)) || (!alive && n == 3) ? 1 : 0
            }
        }
        swap(&ca, &caNext)
    }

    private func stepBriansBrain() {
        let s = size
        for y in 0..<s {
            let ym = (y == 0 ? s - 1 : y - 1) * s
            let y0 = y * s
            let yp = (y == s - 1 ? 0 : y + 1) * s
            for x in 0..<s {
                let xm = x == 0 ? s - 1 : x - 1
                let xp = x == s - 1 ? 0 : x + 1
                let state = ca[y0 + x]
                if state == 1 {
                    caNext[y0 + x] = 2 // dying
                } else if state == 2 {
                    caNext[y0 + x] = 0 // dead
                } else {
                    var on = 0
                    if ca[ym + xm] == 1 { on += 1 }
                    if ca[ym + x]  == 1 { on += 1 }
                    if ca[ym + xp] == 1 { on += 1 }
                    if ca[y0 + xm] == 1 { on += 1 }
                    if ca[y0 + xp] == 1 { on += 1 }
                    if ca[yp + xm] == 1 { on += 1 }
                    if ca[yp + x]  == 1 { on += 1 }
                    if ca[yp + xp] == 1 { on += 1 }
                    caNext[y0 + x] = on == 2 ? 1 : 0
                }
            }
        }
        swap(&ca, &caNext)
    }

    private func renderFrame() {
        let n = count
        if mode == .reactionDiffusion {
            for i in 0..<n {
                let o = i * 4
                let val = min(1.0, max(0.0, v[i] * 2.4))
                let t2 = val * val
                rgba[o] = UInt8(min(255, Int(10 + t2 * 240)))
                rgba[o + 1] = UInt8(min(255, Int(18 + val * 215)))
                rgba[o + 2] = UInt8(min(255, Int(36 + sqrt(val) * 215)))
                rgba[o + 3] = 255
            }
        } else {
            for i in 0..<n {
                let o = i * 4
                let s = ca[i]
                if s == 1 {
                    rgba[o] = 96; rgba[o + 1] = 235; rgba[o + 2] = 255; rgba[o + 3] = 255
                } else if s == 2 {
                    rgba[o] = 150; rgba[o + 1] = 75; rgba[o + 2] = 255; rgba[o + 3] = 255
                } else {
                    rgba[o] = 9; rgba[o + 1] = 12; rgba[o + 2] = 20; rgba[o + 3] = 255
                }
            }
        }
        let data = Data(rgba)
        guard let provider = CGDataProvider(data: data as CFData) else { return }
        frameImage = CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: mode == .reactionDiffusion,
            intent: .defaultIntent
        )
    }
}
