import Foundation
import SwiftUI

enum FluidViewMode: String, CaseIterable, Identifiable {
    case dye = "Dye"
    case vorticity = "Curl"
    case velocity = "Flow"
    var id: String { rawValue }
}

enum FluidTool: String, CaseIterable, Identifiable {
    case swirl = "Swirl"
    case wall = "Wall"
    case erase = "Erase"
    var id: String { rawValue }
}

enum FluidPreset: String, CaseIterable, Identifiable {
    case tunnel = "Wind Tunnel"
    case jets = "Dual Jets"
    case vortex = "Vortex"
    case clear = "Clear"
    var id: String { rawValue }
}

final class FluidSolver: ObservableObject {
    let cols = 64
    let rows = 96
    private let count: Int

    var u: [Float]
    var v: [Float]
    var uPrev: [Float]
    var vPrev: [Float]
    var p: [Float]
    var div: [Float]

    var r: [Float]
    var g: [Float]
    var b: [Float]
    var rPrev: [Float]
    var gPrev: [Float]
    var bPrev: [Float]
    var curl: [Float]
    var solid: [Bool]

    @Published var frameTick: Int = 0
    @Published var viewMode: FluidViewMode = .dye
    @Published var tool: FluidTool = .swirl
    @Published var preset: FluidPreset = .tunnel
    @Published var isPaused: Bool = false
    @Published var vorticityStrength: Float = 14.0
    @Published var dyeFade: Float = 0.992
    @Published var emitterOn: Bool = true

    private var huePhase: Float = 0

    init() {
        self.count = cols * rows
        self.u = [Float](repeating: 0, count: count)
        self.v = [Float](repeating: 0, count: count)
        self.uPrev = [Float](repeating: 0, count: count)
        self.vPrev = [Float](repeating: 0, count: count)
        self.p = [Float](repeating: 0, count: count)
        self.div = [Float](repeating: 0, count: count)
        self.r = [Float](repeating: 0, count: count)
        self.g = [Float](repeating: 0, count: count)
        self.b = [Float](repeating: 0, count: count)
        self.rPrev = [Float](repeating: 0, count: count)
        self.gPrev = [Float](repeating: 0, count: count)
        self.bPrev = [Float](repeating: 0, count: count)
        self.curl = [Float](repeating: 0, count: count)
        self.solid = [Bool](repeating: false, count: count)
        applyPreset(.tunnel)
    }

    @inline(__always)
    func idx(_ x: Int, _ y: Int) -> Int {
        return y * cols + x
    }

    func applyPreset(_ newPreset: FluidPreset) {
        preset = newPreset
        for i in 0..<count {
            u[i] = 0; v[i] = 0; r[i] = 0; g[i] = 0; b[i] = 0
            solid[i] = false
        }
        emitterOn = (newPreset != .clear)
        if newPreset == .tunnel {
            let cx = cols / 2
            let cy = rows * 65 / 100
            for y in (cy - 5)...(cy + 5) {
                for x in (cx - 5)...(cx + 5) {
                    if (x - cx) * (x - cx) + (y - cy) * (y - cy) <= 25 {
                        solid[idx(x, y)] = true
                    }
                }
            }
        } else if newPreset == .vortex {
            for y in 1..<(rows - 1) {
                for x in 1..<(cols - 1) {
                    let dx = Float(x - cols / 2)
                    let dy = Float(y - rows / 2)
                    let dist = max(4.0, sqrt(dx * dx + dy * dy))
                    let i = idx(x, y)
                    u[i] = -dy / dist * 16.0
                    v[i] = dx / dist * 16.0
                    if dist < 22 {
                        r[i] = 0.2; g[i] = 0.85; b[i] = 1.0
                    }
                }
            }
        }
        frameTick &+= 1
    }

    func interact(normX: CGFloat, normY: CGFloat, deltaX: CGFloat, deltaY: CGFloat) {
        let gx = max(2, min(cols - 3, Int(normX * CGFloat(cols))))
        let gy = max(2, min(rows - 3, Int(normY * CGFloat(rows))))

        if tool == .wall || tool == .erase {
            let isWall = (tool == .wall)
            for dy in -2...2 {
                for dx in -2...2 where dx * dx + dy * dy <= 5 {
                    let x = max(1, min(cols - 2, gx + dx))
                    let y = max(1, min(rows - 2, gy + dy))
                    let i = idx(x, y)
                    solid[i] = isWall
                    if isWall {
                        u[i] = 0; v[i] = 0; r[i] = 0; g[i] = 0; b[i] = 0
                    }
                }
            }
            return
        }

        let col = hsvToRGB(h: huePhase, s: 0.92, v: 1.0)
        let fx = Float(deltaX) * 2.8
        let fy = Float(deltaY) * 2.8
        for dy in -2...2 {
            for dx in -2...2 {
                let d2 = Float(dx * dx + dy * dy)
                if d2 > 5.0 { continue }
                let x = max(1, min(cols - 2, gx + dx))
                let y = max(1, min(rows - 2, gy + dy))
                let i = idx(x, y)
                if solid[i] { continue }
                let falloff = exp(-d2 * 0.4)
                u[i] += fx * falloff
                v[i] += fy * falloff
                r[i] = min(1.5, r[i] + col.0 * 0.75 * falloff)
                g[i] = min(1.5, g[i] + col.1 * 0.75 * falloff)
                b[i] = min(1.5, b[i] + col.2 * 0.75 * falloff)
            }
        }
    }

    func step() {
        guard !isPaused else { return }
        huePhase = (huePhase + 0.0045).truncatingRemainder(dividingBy: 1.0)
        let dt: Float = 0.14

        if emitterOn {
            injectPresetEmitters()
        }

        applyVorticity(dt: dt)
        project()

        uPrev = u
        vPrev = v
        advect(field: &u, field0: uPrev, velX: uPrev, velY: vPrev, dt: dt, dissipation: 0.996)
        advect(field: &v, field0: vPrev, velX: uPrev, velY: vPrev, dt: dt, dissipation: 0.996)
        project()

        rPrev = r; gPrev = g; bPrev = b
        advect(field: &r, field0: rPrev, velX: u, velY: v, dt: dt, dissipation: dyeFade)
        advect(field: &g, field0: gPrev, velX: u, velY: v, dt: dt, dissipation: dyeFade)
        advect(field: &b, field0: bPrev, velX: u, velY: v, dt: dt, dissipation: dyeFade)

        frameTick &+= 1
    }

    private func injectPresetEmitters() {
        let c1 = hsvToRGB(h: huePhase, s: 0.9, v: 1.0)
        let c2 = hsvToRGB(h: (huePhase + 0.5).truncatingRemainder(dividingBy: 1.0), s: 0.9, v: 1.0)

        if preset == .tunnel {
            let cx = cols / 2
            let y = rows - 6
            for dx in -3...3 {
                let i = idx(cx + dx, y)
                if !solid[i] {
                    v[i] = -26.0
                    u[i] += sin(huePhase * 25.0) * 1.8
                    r[i] = min(1.3, r[i] + c1.0 * 0.45)
                    g[i] = min(1.3, g[i] + c1.1 * 0.45)
                    b[i] = min(1.3, b[i] + c1.2 * 0.45)
                }
            }
        } else if preset == .jets {
            let yMid = rows / 2
            for dy in -2...2 {
                let iL = idx(4, yMid + dy)
                let iR = idx(cols - 5, yMid + dy)
                if !solid[iL] {
                    u[iL] = 24.0
                    r[iL] = min(1.3, r[iL] + c1.0 * 0.5)
                    g[iL] = min(1.3, g[iL] + c1.1 * 0.5)
                    b[iL] = min(1.3, b[iL] + c1.2 * 0.5)
                }
                if !solid[iR] {
                    u[iR] = -24.0
                    r[iR] = min(1.3, r[iR] + c2.0 * 0.5)
                    g[iR] = min(1.3, g[iR] + c2.1 * 0.5)
                    b[iR] = min(1.3, b[iR] + c2.2 * 0.5)
                }
            }
        }
    }

    private func applyVorticity(dt: Float) {
        for y in 1..<(rows - 1) {
            for x in 1..<(cols - 1) {
                let i = idx(x, y)
                let dvdx = (v[idx(x + 1, y)] - v[idx(x - 1, y)]) * 0.5
                let dudy = (u[idx(x, y + 1)] - u[idx(x, y - 1)]) * 0.5
                curl[i] = dvdx - dudy
            }
        }
        guard vorticityStrength > 0.01 else { return }
        for y in 2..<(rows - 2) {
            for x in 2..<(cols - 2) {
                let i = idx(x, y)
                if solid[i] { continue }
                let dwx = abs(curl[idx(x + 1, y)]) - abs(curl[idx(x - 1, y)])
                let dwy = abs(curl[idx(x, y + 1)]) - abs(curl[idx(x, y - 1)])
                let len = sqrt(dwx * dwx + dwy * dwy) + 1e-5
                let nx = dwx / len
                let ny = dwy / len
                let c = curl[i]
                u[i] += ny * c * vorticityStrength * dt * 0.08
                v[i] -= nx * c * vorticityStrength * dt * 0.08
            }
        }
    }

    private func project() {
        for y in 1..<(rows - 1) {
            for x in 1..<(cols - 1) {
                let i = idx(x, y)
                if solid[i] {
                    div[i] = 0; p[i] = 0
                    continue
                }
                div[i] = -0.5 * (u[idx(x + 1, y)] - u[idx(x - 1, y)] + v[idx(x, y + 1)] - v[idx(x, y - 1)])
                p[i] = 0
            }
        }

        for _ in 0..<10 {
            for y in 1..<(rows - 1) {
                for x in 1..<(cols - 1) {
                    let i = idx(x, y)
                    if solid[i] { continue }
                    p[i] = (div[i] + p[idx(x - 1, y)] + p[idx(x + 1, y)] + p[idx(x, y - 1)] + p[idx(x, y + 1)]) * 0.25
                }
            }
        }

        for y in 1..<(rows - 1) {
            for x in 1..<(cols - 1) {
                let i = idx(x, y)
                if solid[i] {
                    u[i] = 0; v[i] = 0
                    continue
                }
                u[i] -= 0.5 * (p[idx(x + 1, y)] - p[idx(x - 1, y)])
                v[i] -= 0.5 * (p[idx(x, y + 1)] - p[idx(x, y - 1)])
            }
        }
        setBoundaries()
    }

    private func advect(field: inout [Float], field0: [Float], velX: [Float], velY: [Float], dt: Float, dissipation: Float) {
        let maxX = Float(cols - 2)
        let maxY = Float(rows - 2)
        for y in 1..<(rows - 1) {
            for x in 1..<(cols - 1) {
                let i = idx(x, y)
                if solid[i] {
                    field[i] = 0
                    continue
                }
                var px = Float(x) - dt * velX[i]
                var py = Float(y) - dt * velY[i]
                if px < 1 { px = 1 } else if px > maxX { px = maxX }
                if py < 1 { py = 1 } else if py > maxY { py = maxY }

                let x0 = Int(px)
                let y0 = Int(py)
                let x1 = min(cols - 1, x0 + 1)
                let y1 = min(rows - 1, y0 + 1)
                let sx = px - Float(x0)
                let sy = py - Float(y0)

                let v00 = field0[idx(x0, y0)]
                let v10 = field0[idx(x1, y0)]
                let v01 = field0[idx(x0, y1)]
                let v11 = field0[idx(x1, y1)]

                let top = v00 * (1 - sx) + v10 * sx
                let bot = v01 * (1 - sx) + v11 * sx
                field[i] = (top * (1 - sy) + bot * sy) * dissipation
            }
        }
    }

    private func setBoundaries() {
        for x in 0..<cols {
            let top = idx(x, 0)
            let bot = idx(x, rows - 1)
            u[top] = 0; v[top] = 0; u[bot] = 0; v[bot] = 0
        }
        for y in 0..<rows {
            let left = idx(0, y)
            let right = idx(cols - 1, y)
            u[left] = 0; v[left] = 0; u[right] = 0; v[right] = 0
        }
    }

    private func hsvToRGB(h: Float, s: Float, v: Float) -> (Float, Float, Float) {
        let i = Int(h * 6.0)
        let f = h * 6.0 - Float(i)
        let p = v * (1 - s)
        let q = v * (1 - f * s)
        let t = v * (1 - (1 - f) * s)
        switch i % 6 {
        case 0: return (v, t, p)
        case 1: return (q, v, p)
        case 2: return (p, v, t)
        case 3: return (p, q, v)
        case 4: return (t, p, v)
        default: return (v, p, q)
        }
    }
}
