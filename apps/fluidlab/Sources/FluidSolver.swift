import CoreGraphics
import CoreMotion
import Foundation
import SwiftUI

enum FluidPalette: String, CaseIterable, Identifiable {
    case plasma = "Plasma"
    case thermal = "Thermal"
    case biolum = "Biolum"
    case ink = "Ink"
    var id: String { rawValue }
}

enum FluidBrush: String, CaseIterable, Identifiable {
    case dye = "Dye"
    case wall = "Wall"
    case eraseWall = "Erase"
    var id: String { rawValue }
}

final class FluidSolver: ObservableObject {
    let width = 96
    let height = 128
    private var count: Int { width * height }

    private var u: [Float]
    private var v: [Float]
    private var uPrev: [Float]
    private var vPrev: [Float]
    private var r: [Float]
    private var g: [Float]
    private var b: [Float]
    private var rPrev: [Float]
    private var gPrev: [Float]
    private var bPrev: [Float]
    private var p: [Float]
    private var div: [Float]
    private var curl: [Float]
    private var solid: [UInt8]
    private var rgba: [UInt8]

    @Published var frameImage: CGImage?
    @Published var palette: FluidPalette = .plasma
    @Published var brush: FluidBrush = .dye
    @Published var vorticity: Float = 18.0
    @Published var windTunnel: Bool = false
    @Published var tiltGravity: Bool = false {
        didSet { updateMotion() }
    }
    @Published var isPaused: Bool = false

    private let motionManager = CMMotionManager()
    private var gx: Float = 0
    private var gy: Float = 0
    private var colorPhase: Float = 0
    private let colorSpace = CGColorSpaceCreateDeviceRGB()

    init() {
        let n = 96 * 128
        u = [Float](repeating: 0, count: n)
        v = [Float](repeating: 0, count: n)
        uPrev = [Float](repeating: 0, count: n)
        vPrev = [Float](repeating: 0, count: n)
        r = [Float](repeating: 0, count: n)
        g = [Float](repeating: 0, count: n)
        b = [Float](repeating: 0, count: n)
        rPrev = [Float](repeating: 0, count: n)
        gPrev = [Float](repeating: 0, count: n)
        bPrev = [Float](repeating: 0, count: n)
        p = [Float](repeating: 0, count: n)
        div = [Float](repeating: 0, count: n)
        curl = [Float](repeating: 0, count: n)
        solid = [UInt8](repeating: 0, count: n)
        rgba = [UInt8](repeating: 255, count: n * 4)
        loadTwinJets()
        renderFrame()
    }

    deinit {
        motionManager.stopAccelerometerUpdates()
    }

    @inline(__always)
    private func idx(_ x: Int, _ y: Int) -> Int {
        y * width + x
    }

    private func updateMotion() {
        if tiltGravity && motionManager.isAccelerometerAvailable {
            motionManager.accelerometerUpdateInterval = 1.0 / 30.0
            motionManager.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
                guard let self, let a = data?.acceleration else { return }
                self.gx = Float(a.x) * 14.0
                self.gy = Float(-a.y) * 14.0
            }
        } else {
            motionManager.stopAccelerometerUpdates()
            gx = 0
            gy = 0
        }
    }

    func clear(keepWalls: Bool = false) {
        let n = count
        for i in 0..<n {
            u[i] = 0; v[i] = 0
            r[i] = 0; g[i] = 0; b[i] = 0
            if !keepWalls { solid[i] = 0 }
        }
        renderFrame()
    }

    func loadTwinJets() {
        windTunnel = false
        clear(keepWalls: false)
        injectSplat(nx: 0.25, ny: 0.5, dx: 26, dy: 4, radius: 6, hueShift: 0.0)
        injectSplat(nx: 0.75, ny: 0.5, dx: -26, dy: -4, radius: 6, hueShift: 0.5)
    }

    func loadWindTunnel() {
        clear(keepWalls: false)
        windTunnel = true
        // Place a circular cylinder obstacle near top-center to trigger Karman vortex shedding
        let cx = width / 2
        let cy = height / 3
        let rad = 9
        for y in max(2, cy - rad)...min(height - 3, cy + rad) {
            for x in max(2, cx - rad)...min(width - 3, cx + rad) {
                let dx = x - cx
                let dy = y - cy
                if dx * dx + dy * dy <= rad * rad {
                    solid[idx(x, y)] = 1
                }
            }
        }
        renderFrame()
    }

    func handleTouch(nx: Float, ny: Float, dx: Float, dy: Float) {
        switch brush {
        case .dye:
            colorPhase += 0.015
            if colorPhase > 1 { colorPhase -= 1 }
            injectSplat(nx: nx, ny: ny, dx: dx, dy: dy, radius: 4, hueShift: colorPhase)
        case .wall:
            paintWall(nx: nx, ny: ny, value: 1, radius: 3)
        case .eraseWall:
            paintWall(nx: nx, ny: ny, value: 0, radius: 5)
        }
    }

    private func paintWall(nx: Float, ny: Float, value: UInt8, radius: Int) {
        let cx = max(2, min(width - 3, Int(nx * Float(width))))
        let cy = max(2, min(height - 3, Int(ny * Float(height))))
        for y in max(2, cy - radius)...min(height - 3, cy + radius) {
            for x in max(2, cx - radius)...min(width - 3, cx + radius) {
                if (x - cx) * (x - cx) + (y - cy) * (y - cy) <= radius * radius {
                    let i = idx(x, y)
                    solid[i] = value
                    if value == 1 {
                        u[i] = 0; v[i] = 0; r[i] = 0; g[i] = 0; b[i] = 0
                    }
                }
            }
        }
    }

    private func paletteColor(_ t: Float) -> (Float, Float, Float) {
        let s = t - floor(t)
        switch palette {
        case .plasma:
            return (
                0.5 + 0.5 * sin(6.2831 * (s + 0.0)),
                0.4 + 0.45 * sin(6.2831 * (s + 0.33)),
                0.6 + 0.4 * sin(6.2831 * (s + 0.67))
            )
        case .thermal:
            return (1.0, 0.35 + 0.55 * s, 0.1 + 0.3 * (1 - s))
        case .biolum:
            return (0.1 + 0.25 * s, 0.75 + 0.25 * sin(s * 6.2831), 0.95)
        case .ink:
            return (0.85, 0.9, 0.98)
        }
    }

    private func injectSplat(nx: Float, ny: Float, dx: Float, dy: Float, radius: Int, hueShift: Float) {
        let cx = max(2, min(width - 3, Int(nx * Float(width))))
        let cy = max(2, min(height - 3, Int(ny * Float(height))))
        let (cr, cg, cb) = paletteColor(hueShift)
        let r2 = Float(radius * radius)
        for y in max(1, cy - radius)...min(height - 2, cy + radius) {
            for x in max(1, cx - radius)...min(width - 2, cx + radius) {
                let i = idx(x, y)
                if solid[i] != 0 { continue }
                let d2 = Float((x - cx) * (x - cx) + (y - cy) * (y - cy))
                if d2 <= r2 {
                    let w = exp(-d2 / max(1.0, r2 * 0.45))
                    u[i] += dx * w
                    v[i] += dy * w
                    r[i] = min(2.0, r[i] + cr * w * 1.15)
                    g[i] = min(2.0, g[i] + cg * w * 1.15)
                    b[i] = min(2.0, b[i] + cb * w * 1.15)
                }
            }
        }
    }

    func step() {
        guard !isPaused else { return }
        let dt: Float = 0.16

        if windTunnel {
            colorPhase += 0.008
            if colorPhase > 1 { colorPhase -= 1 }
            let (cr, cg, cb) = paletteColor(colorPhase)
            let mid = width / 2
            for x in (mid - 14)...(mid + 14) {
                let i = idx(x, 3)
                if solid[i] == 0 {
                    v[i] = 14.0
                    u[i] = sin(colorPhase * 12.0) * 0.5
                    if abs(x - mid) < 8 {
                        r[i] = cr * 1.2
                        g[i] = cg * 1.2
                        b[i] = cb * 1.2
                    }
                }
            }
        }

        if tiltGravity {
            for i in 0..<count where solid[i] == 0 {
                let density = (r[i] + g[i] + b[i]) * 0.33
                if density > 0.02 {
                    u[i] += gx * density * dt * 0.25
                    v[i] += gy * density * dt * 0.25
                }
            }
        }

        if vorticity > 0.1 {
            applyVorticity(dt: dt)
        }

        project()

        uPrev = u
        vPrev = v
        advect(dst: &u, src: uPrev, velX: uPrev, velY: vPrev, dt: dt, dissipation: 0.992)
        advect(dst: &v, src: vPrev, velX: uPrev, velY: vPrev, dt: dt, dissipation: 0.992)

        project()

        rPrev = r
        gPrev = g
        bPrev = b
        advect(dst: &r, src: rPrev, velX: u, velY: v, dt: dt, dissipation: 0.988)
        advect(dst: &g, src: gPrev, velX: u, velY: v, dt: dt, dissipation: 0.988)
        advect(dst: &b, src: bPrev, velX: u, velY: v, dt: dt, dissipation: 0.988)

        renderFrame()
    }

    private func applyVorticity(dt: Float) {
        let w = width
        let h = height
        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let i = y * w + x
                if solid[i] != 0 { curl[i] = 0; continue }
                let dvdx = 0.5 * (v[i + 1] - v[i - 1])
                let dudy = 0.5 * (u[i + w] - u[i - w])
                curl[i] = dvdx - dudy
            }
        }
        let eps = vorticity * dt * 0.05
        for y in 2..<(h - 2) {
            for x in 2..<(w - 2) {
                let i = y * w + x
                if solid[i] != 0 { continue }
                let dx = abs(curl[i + 1]) - abs(curl[i - 1])
                let dy = abs(curl[i + w]) - abs(curl[i - w])
                let len = sqrt(dx * dx + dy * dy) + 1e-5
                let nx = dx / len
                let ny = dy / len
                let c = curl[i]
                u[i] += ny * c * eps
                v[i] -= nx * c * eps
            }
        }
    }

    private func project() {
        let w = width
        let h = height
        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let i = y * w + x
                if solid[i] != 0 {
                    div[i] = 0
                    p[i] = 0
                    u[i] = 0
                    v[i] = 0
                    continue
                }
                div[i] = -0.5 * ((u[i + 1] - u[i - 1]) + (v[i + w] - v[i - w]))
                p[i] = 0
            }
        }

        for _ in 0..<12 {
            for y in 1..<(h - 1) {
                for x in 1..<(w - 1) {
                    let i = y * w + x
                    if solid[i] != 0 { continue }
                    p[i] = (div[i] + p[i - 1] + p[i + 1] + p[i - w] + p[i + w]) * 0.25
                }
            }
        }

        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let i = y * w + x
                if solid[i] != 0 {
                    u[i] = 0
                    v[i] = 0
                    continue
                }
                u[i] -= 0.5 * (p[i + 1] - p[i - 1])
                v[i] -= 0.5 * (p[i + w] - p[i - w])
            }
        }

        // Enforce box borders
        for x in 0..<w {
            u[x] = 0; v[x] = 0
            u[(h - 1) * w + x] = 0; v[(h - 1) * w + x] = 0
        }
        for y in 0..<h {
            u[y * w] = 0; v[y * w] = 0
            u[y * w + (w - 1)] = 0; v[y * w + (w - 1)] = 0
        }
    }

    private func advect(
        dst: inout [Float],
        src: [Float],
        velX: [Float],
        velY: [Float],
        dt: Float,
        dissipation: Float
    ) {
        let w = width
        let h = height
        let maxX = Float(w - 2)
        let maxY = Float(h - 2)
        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let i = y * w + x
                if solid[i] != 0 { dst[i] = 0; continue }
                var px = Float(x) - dt * velX[i]
                var py = Float(y) - dt * velY[i]
                if px < 1 { px = 1 } else if px > maxX { px = maxX }
                if py < 1 { py = 1 } else if py > maxY { py = maxY }
                let x0 = Int(px)
                let y0 = Int(py)
                let x1 = x0 + 1
                let y1 = y0 + 1
                let sx = px - Float(x0)
                let sy = py - Float(y0)
                let i00 = y0 * w + x0
                let i10 = i00 + 1
                let i01 = y1 * w + x0
                let i11 = i01 + 1
                let top = src[i00] * (1 - sx) + src[i10] * sx
                let bot = src[i01] * (1 - sx) + src[i11] * sx
                dst[i] = (top * (1 - sy) + bot * sy) * dissipation
            }
        }
    }

    private func renderFrame() {
        let n = count
        for i in 0..<n {
            let o = i * 4
            if solid[i] != 0 {
                rgba[o] = 74
                rgba[o + 1] = 88
                rgba[o + 2] = 112
                rgba[o + 3] = 255
            } else {
                let rr = min(1.0, max(0.0, r[i]))
                let gg = min(1.0, max(0.0, g[i]))
                let bb = min(1.0, max(0.0, b[i]))
                rgba[o] = UInt8(min(255, Int(10 + rr * 245)))
                rgba[o + 1] = UInt8(min(255, Int(13 + gg * 242)))
                rgba[o + 2] = UInt8(min(255, Int(22 + bb * 233)))
                rgba[o + 3] = 255
            }
        }
        let data = Data(rgba)
        guard let provider = CGDataProvider(data: data as CFData) else { return }
        frameImage = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}
