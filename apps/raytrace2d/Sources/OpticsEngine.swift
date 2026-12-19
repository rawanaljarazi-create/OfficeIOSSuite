import SwiftUI

enum OpticalKind: String, CaseIterable {
    case emitter = "Laser"
    case mirror = "Mirror"
    case prism = "Prism"
    case blocker = "Wall"
}

struct OpticalItem: Identifiable {
    let id = UUID()
    var kind: OpticalKind
    var position: CGPoint   // normalized 0...1
    var angle: Double       // radians
    var size: Double        // normalized length or radius
    var isWhiteLight: Bool = true
}

struct RaySegment {
    let start: CGPoint
    let end: CGPoint
    let color: Color
    let opacity: Double
}

struct OpticsSolver {
    // 7 spectral wavelengths with Cauchy-style refractive indices (Red -> Violet)
    static let spectrum: [(ior: Double, color: Color)] = [
        (1.48, Color(red: 1.0, green: 0.15, blue: 0.15)),
        (1.51, Color(red: 1.0, green: 0.55, blue: 0.10)),
        (1.54, Color(red: 1.0, green: 0.92, blue: 0.15)),
        (1.57, Color(red: 0.20, green: 0.95, blue: 0.30)),
        (1.60, Color(red: 0.15, green: 0.85, blue: 1.0)),
        (1.63, Color(red: 0.25, green: 0.40, blue: 1.0)),
        (1.67, Color(red: 0.72, green: 0.25, blue: 1.0))
    ]

    static func prismVertices(for item: OpticalItem, in size: CGSize) -> [CGPoint] {
        let c = CGPoint(x: item.position.x * size.width, y: item.position.y * size.height)
        let r = item.size * min(size.width, size.height)
        var pts: [CGPoint] = []
        for k in 0..<3 {
            let a: Double = item.angle + Double(k) * (2.0 * Double.pi / 3.0) - Double.pi / 2.0
            let px: Double = Double(c.x) + cos(a) * r
            let py: Double = Double(c.y) + sin(a) * r
            pts.append(CGPoint(x: px, y: py))
        }
        return pts
    }

    static func segmentEndpoints(for item: OpticalItem, in size: CGSize) -> (CGPoint, CGPoint) {
        let c = CGPoint(x: item.position.x * size.width, y: item.position.y * size.height)
        let half = item.size * min(size.width, size.height) * 0.5
        let dx: Double = cos(item.angle) * half
        let dy: Double = sin(item.angle) * half
        let p1 = CGPoint(x: Double(c.x) - dx, y: Double(c.y) - dy)
        let p2 = CGPoint(x: Double(c.x) + dx, y: Double(c.y) + dy)
        return (p1, p2)
    }

    private struct Hit {
        let t: Double
        let point: CGPoint
        let normal: CGVector
        let kind: OpticalKind
    }

    private static func intersectRaySegment(
        origin: CGPoint,
        dir: CGVector,
        a: CGPoint,
        b: CGPoint
    ) -> (t: Double, point: CGPoint, normal: CGVector)? {
        let v1x = origin.x - a.x
        let v1y = origin.y - a.y
        let v2x = b.x - a.x
        let v2y = b.y - a.y
        let v3x = -dir.dy
        let v3y = dir.dx

        let dot = v2x * v3x + v2y * v3y
        if abs(dot) < 1e-8 { return nil }

        let t1: Double = Double(v2x * v1y - v2y * v1x) / Double(dot)
        let t2: Double = Double(v1x * v3x + v1y * v3y) / Double(dot)
        guard t1 > 0.5, t2 >= 0.0, t2 <= 1.0 else { return nil }

        let len: Double = hypot(Double(v2x), Double(v2y))
        guard len > 1e-6 else { return nil }
        var nx: Double = -Double(v2y) / len
        var ny: Double = Double(v2x) / len
        if nx * Double(dir.dx) + ny * Double(dir.dy) > 0 {
            nx = -nx
            ny = -ny
        }
        let hp = CGPoint(x: Double(origin.x) + Double(dir.dx) * t1, y: Double(origin.y) + Double(dir.dy) * t1)
        return (t1, hp, CGVector(dx: nx, dy: ny))
    }

    private static func pointInTriangle(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Bool {
        func sign(_ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint) -> Double {
            (p1.x - p3.x) * (p2.y - p3.y) - (p2.x - p3.x) * (p1.y - p3.y)
        }
        let d1 = sign(p, a, b)
        let d2 = sign(p, b, c)
        let d3 = sign(p, c, a)
        let hasNeg = (d1 < 0) || (d2 < 0) || (d3 < 0)
        let hasPos = (d1 > 0) || (d2 > 0) || (d3 > 0)
        return !(hasNeg && hasPos)
    }

    static func traceAll(items: [OpticalItem], in size: CGSize, maxBounces: Int) -> [RaySegment] {
        var result: [RaySegment] = []
        let maxDist = hypot(size.width, size.height) * 1.4

        // Precompute geometry
        var edges: [(a: CGPoint, b: CGPoint, kind: OpticalKind)] = []
        var prisms: [[CGPoint]] = []
        for item in items {
            switch item.kind {
            case .mirror, .blocker:
                let (a, b) = segmentEndpoints(for: item, in: size)
                edges.append((a, b, item.kind))
            case .prism:
                let v = prismVertices(for: item, in: size)
                prisms.append(v)
                edges.append((v[0], v[1], .prism))
                edges.append((v[1], v[2], .prism))
                edges.append((v[2], v[0], .prism))
            case .emitter:
                break
            }
        }

        func isInsideAnyPrism(_ p: CGPoint) -> Bool {
            for tri in prisms {
                if pointInTriangle(p, tri[0], tri[1], tri[2]) { return true }
            }
            return false
        }

        for item in items where item.kind == .emitter {
            let start = CGPoint(x: item.position.x * size.width, y: item.position.y * size.height)
            let baseDir = CGVector(dx: cos(item.angle), dy: sin(item.angle))

            let channels: [(ior: Double, color: Color, opacity: Double)] = item.isWhiteLight
                ? spectrum.map { ($0.ior, $0.color, 0.72) }
                : [(1.52, Color.cyan, 0.95)]

            for ch in channels {
                var origin = start
                var dir = baseDir
                var inside = isInsideAnyPrism(origin)

                for _ in 0..<maxBounces {
                    var best: Hit?
                    for edge in edges {
                        if let h = intersectRaySegment(origin: origin, dir: dir, a: edge.a, b: edge.b) {
                            if best == nil || h.t < best!.t {
                                best = Hit(t: h.t, point: h.point, normal: h.normal, kind: edge.kind)
                            }
                        }
                    }

                    guard let hit = best else {
                        let end = CGPoint(x: origin.x + dir.dx * maxDist, y: origin.y + dir.dy * maxDist)
                        result.append(RaySegment(start: origin, end: end, color: ch.color, opacity: ch.opacity))
                        break
                    }

                    result.append(RaySegment(start: origin, end: hit.point, color: ch.color, opacity: ch.opacity))

                    switch hit.kind {
                    case .blocker:
                        break
                    case .mirror:
                        let dot = dir.dx * hit.normal.dx + dir.dy * hit.normal.dy
                        dir = CGVector(dx: dir.dx - 2 * dot * hit.normal.dx, dy: dir.dy - 2 * dot * hit.normal.dy)
                        origin = CGPoint(x: hit.point.x + dir.dx * 0.6, y: hit.point.y + dir.dy * 0.6)
                        continue
                    case .prism:
                        let eta = inside ? ch.ior : (1.0 / ch.ior)
                        let cosI = -(hit.normal.dx * dir.dx + hit.normal.dy * dir.dy)
                        let sinT2 = eta * eta * (1.0 - cosI * cosI)
                        if sinT2 > 1.0 {
                            // Total internal reflection
                            let dot = dir.dx * hit.normal.dx + dir.dy * hit.normal.dy
                            dir = CGVector(dx: dir.dx - 2 * dot * hit.normal.dx, dy: dir.dy - 2 * dot * hit.normal.dy)
                            origin = CGPoint(x: hit.point.x + dir.dx * 0.6, y: hit.point.y + dir.dy * 0.6)
                        } else {
                            let cosT = sqrt(max(0.0, 1.0 - sinT2))
                            let rx = eta * dir.dx + (eta * cosI - cosT) * hit.normal.dx
                            let ry = eta * dir.dy + (eta * cosI - cosT) * hit.normal.dy
                            let rLen = max(1e-6, hypot(rx, ry))
                            dir = CGVector(dx: rx / rLen, dy: ry / rLen)
                            origin = CGPoint(x: hit.point.x + dir.dx * 0.8, y: hit.point.y + dir.dy * 0.8)
                            inside.toggle()
                        }
                        continue
                    case .emitter:
                        break
                    }
                    break
                }
            }
        }
        return result
    }
}

enum OpticsPresets {
    static func newtonPrism() -> [OpticalItem] {
        [
            OpticalItem(kind: .emitter, position: CGPoint(x: 0.14, y: 0.56), angle: -0.22, size: 0.06, isWhiteLight: true),
            OpticalItem(kind: .prism, position: CGPoint(x: 0.48, y: 0.48), angle: 0.0, size: 0.22),
            OpticalItem(kind: .mirror, position: CGPoint(x: 0.84, y: 0.64), angle: 1.95, size: 0.30)
        ]
    }

    static func mirrorMaze() -> [OpticalItem] {
        [
            OpticalItem(kind: .emitter, position: CGPoint(x: 0.12, y: 0.22), angle: 0.32, size: 0.06, isWhiteLight: false),
            OpticalItem(kind: .mirror, position: CGPoint(x: 0.82, y: 0.38), angle: 1.42, size: 0.28),
            OpticalItem(kind: .mirror, position: CGPoint(x: 0.24, y: 0.66), angle: 1.25, size: 0.28),
            OpticalItem(kind: .prism, position: CGPoint(x: 0.58, y: 0.72), angle: 0.4, size: 0.16),
            OpticalItem(kind: .blocker, position: CGPoint(x: 0.50, y: 0.46), angle: 0.0, size: 0.18)
        ]
    }

    static func doublePrism() -> [OpticalItem] {
        [
            OpticalItem(kind: .emitter, position: CGPoint(x: 0.10, y: 0.45), angle: -0.10, size: 0.06, isWhiteLight: true),
            OpticalItem(kind: .prism, position: CGPoint(x: 0.38, y: 0.44), angle: 0.05, size: 0.18),
            OpticalItem(kind: .prism, position: CGPoint(x: 0.70, y: 0.56), angle: .pi, size: 0.20)
        ]
    }
}
