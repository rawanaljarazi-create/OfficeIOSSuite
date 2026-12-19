import Foundation
import SwiftUI
import Combine

// MARK: - Theme

enum OLTheme {
    static let background = Color(red: 0.025, green: 0.028, blue: 0.045)
    static let panel = Color(red: 0.07, green: 0.08, blue: 0.11)
    static let edge = Color.white.opacity(0.12)
    static let text = Color(red: 0.88, green: 0.90, blue: 0.95)
    static let muted = Color(red: 0.55, green: 0.58, blue: 0.66)
    static let accent = Color(red: 0.40, green: 0.75, blue: 1.00)
    static let warm = Color(red: 1.00, green: 0.72, blue: 0.30)
    static let good = Color(red: 0.35, green: 0.90, blue: 0.65)
}

// MARK: - Vector math

struct Vec2: Equatable {
    var x: Double
    var y: Double

    static let zero = Vec2(x: 0, y: 0)

    static func + (a: Vec2, b: Vec2) -> Vec2 { Vec2(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: Vec2, b: Vec2) -> Vec2 { Vec2(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: Vec2, s: Double) -> Vec2 { Vec2(x: a.x * s, y: a.y * s) }
    static func / (a: Vec2, s: Double) -> Vec2 { Vec2(x: a.x / s, y: a.y / s) }

    var length: Double { (x * x + y * y).squareRoot() }
    var lengthSquared: Double { x * x + y * y }
    var cgPoint: CGPoint { CGPoint(x: x, y: y) }

    init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    init(_ p: CGPoint) {
        self.x = Double(p.x)
        self.y = Double(p.y)
    }
}

extension Double {
    /// Cube root that also works for zero.
    func cubeRootish() -> Double {
        self <= 0 ? 0 : pow(self, 1.0 / 3.0)
    }
}

// MARK: - OrbitBody

struct BodyColor: Equatable {
    var r: Double
    var g: Double
    var b: Double
    var color: Color { Color(red: r, green: g, blue: b) }

    static let sun = BodyColor(r: 1.0, g: 0.82, b: 0.35)
    static let white = BodyColor(r: 0.95, g: 0.95, b: 1.0)

    /// weight = fraction of other
    func mixed(with other: BodyColor, weight: Double) -> BodyColor {
        BodyColor(r: r * (1 - weight) + other.r * weight,
                  g: g * (1 - weight) + other.g * weight,
                  b: b * (1 - weight) + other.b * weight)
    }
}

struct OrbitBody: Identifiable {
    let id: UUID
    var name: String
    var position: Vec2
    var velocity: Vec2
    var acceleration: Vec2 = .zero
    var mass: Double
    var radius: Double
    var color: BodyColor
    var isStar: Bool
    var isLocked: Bool
    var trail: [CGPoint] = []

    init(name: String, position: Vec2, velocity: Vec2, mass: Double, radius: Double, color: BodyColor, isStar: Bool = false, isLocked: Bool = false) {
        self.id = UUID()
        self.name = name
        self.position = position
        self.velocity = velocity
        self.mass = mass
        self.radius = radius
        self.color = color
        self.isStar = isStar
        self.isLocked = isLocked
    }
}

struct FlashRing: Identifiable {
    let id = UUID()
    var position: Vec2
    var age: Double = 0
    var maxRadius: Double
}

enum MassPreset: String, CaseIterable, Identifiable {
    case asteroid = "Asteroid"
    case planet = "Planet"
    case gasGiant = "Gas Giant"
    case star = "Star"

    var id: String { rawValue }

    var mass: Double {
        switch self {
        case .asteroid: return 0.02
        case .planet: return 1.0
        case .gasGiant: return 12.0
        case .star: return 1000.0
        }
    }

    var color: BodyColor {
        switch self {
        case .asteroid: return BodyColor(r: 0.70, g: 0.68, b: 0.62)
        case .planet: return BodyColor(r: 0.35, g: 0.70, b: 0.95)
        case .gasGiant: return BodyColor(r: 0.90, g: 0.65, b: 0.40)
        case .star: return .sun
        }
    }
}

enum OrbitPreset: String, CaseIterable, Identifiable {
    case solarSystem = "Inner Solar System"
    case figureEight = "Figure-8 Three-Body"
    case binaryStar = "Binary Star Dance"
    case slingshot = "Slingshot Assist"
    case ringAccretion = "Ring Accretion"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .solarSystem: return "Sun + Mercury, Venus, Earth & Moon, Mars"
        case .figureEight: return "Chenciner-Montgomery periodic choreography"
        case .binaryStar: return "Twin stars with circumbinary planets"
        case .slingshot: return "Probe flyby gains speed from a planet"
        case .ringAccretion: return "Star + 24 planetesimals that collide & merge"
        }
    }
}

// MARK: - Engine

final class OrbitEngine: ObservableObject {
    // Published UI state
    @Published var isRunning: Bool = true
    @Published var timeWarp: Double = 1.0
    @Published var showTrails: Bool = true
    @Published var showVectors: Bool = false
    @Published var mergersEnabled: Bool = true
    @Published var massPreset: MassPreset = .planet
    @Published var preset: OrbitPreset = .solarSystem

    // Telemetry
    @Published private(set) var bodies: [OrbitBody] = []
    @Published private(set) var flashes: [FlashRing] = []
    @Published private(set) var simTime: Double = 0
    @Published private(set) var kinetic: Double = 0
    @Published private(set) var potential: Double = 0
    @Published private(set) var angularMomentum: Double = 0
    @Published private(set) var mergeCount: Int = 0

    /// World units visible across the shorter screen side.
    @Published var viewSpan: Double = 420

    // Physics constants (simulation units)
    let G: Double = 1.0
    private let baseStep: Double = 1.0 / 480.0
    let trailCapacity = 180
    private var trailStride = 0

    private var lastFrame: Date? = nil
    private var rng = SystemRandomNumberGenerator()

    init() {
        load(.solarSystem)
    }

    var totalEnergy: Double { kinetic + potential }

    /// Softening scaled to the preset so close encounters stay smooth without distorting wide orbits.
    var softening: Double { max(viewSpan * 0.0025, 1e-4) }

    // MARK: Frame driving

    func advanceFrame(to date: Date) {
        defer { lastFrame = date }
        guard let last = lastFrame else { return }
        guard isRunning else { return }
        var dt = date.timeIntervalSince(last)
        if dt <= 0 { return }
        dt = min(dt, 1.0 / 20.0)
        step(simDuration: dt * timeWarp)
        ageFlashes(dt)
        computeTelemetry()
        objectWillChange.send()
    }

    // MARK: Integration - Velocity Verlet

    func computeAccelerations(_ b: inout [OrbitBody]) {
        for i in b.indices { b[i].acceleration = .zero }
        guard b.count > 1 else { return }
        let eps2 = softening * softening
        for i in 0..<(b.count - 1) {
            for j in (i + 1)..<b.count {
                let dx = b[j].position.x - b[i].position.x
                let dy = b[j].position.y - b[i].position.y
                let r2 = dx * dx + dy * dy + eps2
                let invR = 1.0 / r2.squareRoot()
                let invR3 = invR / r2
                let f = G * invR3
                if !b[i].isLocked {
                    b[i].acceleration.x += f * b[j].mass * dx
                    b[i].acceleration.y += f * b[j].mass * dy
                }
                if !b[j].isLocked {
                    b[j].acceleration.x -= f * b[i].mass * dx
                    b[j].acceleration.y -= f * b[i].mass * dy
                }
            }
        }
    }

    private func step(simDuration: Double) {
        var remaining = simDuration
        let h = baseStep * max(viewSpan / 420.0, 0.002)
        var guardCounter = 0
        while remaining > 1e-12 && guardCounter < 4000 {
            let dt = min(h, remaining)
            verletStep(dt)
            remaining -= dt
            simTime += dt
            guardCounter += 1
        }
    }

    private func verletStep(_ dt: Double) {
        // x(t+dt) = x + v dt + 1/2 a dt^2
        for i in bodies.indices where !bodies[i].isLocked {
            bodies[i].position.x += bodies[i].velocity.x * dt + 0.5 * bodies[i].acceleration.x * dt * dt
            bodies[i].position.y += bodies[i].velocity.y * dt + 0.5 * bodies[i].acceleration.y * dt * dt
        }
        if mergersEnabled { resolveCollisions() }
        let oldAcc = bodies.map { $0.acceleration }
        computeAccelerations(&bodies)
        // v(t+dt) = v + 1/2 (a(t) + a(t+dt)) dt
        for i in bodies.indices where !bodies[i].isLocked {
            guard i < oldAcc.count else { continue }
            bodies[i].velocity.x += 0.5 * (oldAcc[i].x + bodies[i].acceleration.x) * dt
            bodies[i].velocity.y += 0.5 * (oldAcc[i].y + bodies[i].acceleration.y) * dt
        }
        recordTrails()
    }

    private func recordTrails() {
        trailStride += 1
        guard trailStride >= 6 else { return }
        trailStride = 0
        for i in bodies.indices {
            bodies[i].trail.append(bodies[i].position.cgPoint)
            if bodies[i].trail.count > trailCapacity {
                bodies[i].trail.removeFirst(bodies[i].trail.count - trailCapacity)
            }
        }
    }

    // MARK: Collisions (inelastic merge conserving momentum)

    private func resolveCollisions() {
        var merged = true
        var passes = 0
        while merged && passes < 4 {
            merged = false
            passes += 1
            outer: for i in 0..<bodies.count {
                guard i < bodies.count else { break }
                var j = i + 1
                while j < bodies.count {
                    let d = (bodies[j].position - bodies[i].position).length
                    let collideDist = (bodies[i].radius + bodies[j].radius) * 0.9
                    if d < collideDist {
                        merge(i, j)
                        merged = true
                        break outer
                    }
                    j += 1
                }
            }
        }
    }

    private func merge(_ i: Int, _ j: Int) {
        let a = bodies[i]
        let b = bodies[j]
        let m = a.mass + b.mass
        let heavier = a.mass >= b.mass ? a : b
        let lighter = a.mass >= b.mass ? b : a
        var result = heavier
        if a.isLocked || b.isLocked {
            // A locked body absorbs the other and stays put.
            let locked = a.isLocked ? a : b
            let free = a.isLocked ? b : a
            result = locked
            result.mass = m
            result.radius = (pow(locked.radius, 3) + pow(free.radius, 3)).cubeRootish()
            result.color = locked.color.mixed(with: free.color, weight: free.mass / m)
        } else {
            result.position = (a.position * a.mass + b.position * b.mass) / m
            result.velocity = (a.velocity * a.mass + b.velocity * b.mass) / m
            result.mass = m
            result.radius = (pow(a.radius, 3) + pow(b.radius, 3)).cubeRootish()
            result.color = heavier.color.mixed(with: lighter.color, weight: lighter.mass / m)
        }
        result.isStar = a.isStar || b.isStar
        result.trail = heavier.trail
        let flashPos = result.position
        bodies.remove(at: j)
        bodies.remove(at: i)
        bodies.append(result)
        flashes.append(FlashRing(position: flashPos, maxRadius: result.radius * 6 + viewSpan * 0.02))
        mergeCount += 1
        computeAccelerations(&bodies)
    }

    private func ageFlashes(_ dt: Double) {
        for i in flashes.indices { flashes[i].age += dt }
        flashes.removeAll { $0.age > 0.8 }
    }

    // MARK: Telemetry

    func computeTelemetry() {
        var ke = 0.0
        var pe = 0.0
        var L = 0.0
        let eps2 = softening * softening
        for i in bodies.indices {
            let b = bodies[i]
            ke += 0.5 * b.mass * b.velocity.lengthSquared
            L += b.mass * (b.position.x * b.velocity.y - b.position.y * b.velocity.x)
            if i + 1 < bodies.count {
                for j in (i + 1)..<bodies.count {
                    let r2 = (bodies[j].position - b.position).lengthSquared + eps2
                    pe -= G * b.mass * bodies[j].mass / r2.squareRoot()
                }
            }
        }
        kinetic = ke
        potential = pe
        angularMomentum = L
    }

    // MARK: Controls

    func toggleRunning() {
        isRunning.toggle()
        lastFrame = nil
    }

    func reset() {
        load(preset)
    }

    func clearTrails() {
        for i in bodies.indices { bodies[i].trail.removeAll() }
        objectWillChange.send()
    }

    @discardableResult
    func addBody(at p: Vec2, velocity: Vec2, preset mp: MassPreset) -> UUID {
        let unit = viewSpan / 420.0
        let radius = (1.6 + 1.5 * log(1 + mp.mass) + (mp == .star ? 3 : 0)) * unit
        let b = OrbitBody(name: mp.rawValue, position: p, velocity: velocity, mass: mp.mass, radius: radius, color: mp.color, isStar: mp == .star)
        bodies.append(b)
        computeAccelerations(&bodies)
        computeTelemetry()
        objectWillChange.send()
        return b.id
    }

    func removeBody(_ id: UUID) {
        bodies.removeAll { $0.id == id }
        computeAccelerations(&bodies)
        computeTelemetry()
        objectWillChange.send()
    }

    func bodyHit(at p: Vec2, tolerance: Double) -> UUID? {
        var best: (UUID, Double)? = nil
        for b in bodies {
            let d = (b.position - p).length
            if d < max(b.radius * 1.6, tolerance) {
                if let current = best {
                    if d < current.1 { best = (b.id, d) }
                } else {
                    best = (b.id, d)
                }
            }
        }
        return best?.0
    }

    // MARK: Trajectory prediction

    /// Integrates a lightweight copy forward to draw the predicted path of a new body.
    func predictTrajectory(from p: Vec2, velocity: Vec2, mass: Double, steps: Int = 80) -> [CGPoint] {
        var sim = bodies
        let probe = OrbitBody(name: "probe", position: p, velocity: velocity, mass: mass, radius: 1, color: .white)
        sim.append(probe)
        let probeIndex = sim.count - 1
        // Prediction ignores collisions; step chosen so the arc spans a useful time.
        let dt = (viewSpan / 420.0) / 12.0 * max(timeWarp, 0.5)
        var pts: [CGPoint] = [p.cgPoint]
        computeAccelerations(&sim)
        for _ in 0..<steps {
            for s in 0..<4 {
                _ = s
                let h = dt / 4
                for i in sim.indices where !sim[i].isLocked {
                    sim[i].position.x += sim[i].velocity.x * h + 0.5 * sim[i].acceleration.x * h * h
                    sim[i].position.y += sim[i].velocity.y * h + 0.5 * sim[i].acceleration.y * h * h
                }
                let old = sim.map { $0.acceleration }
                computeAccelerations(&sim)
                for i in sim.indices where !sim[i].isLocked {
                    sim[i].velocity.x += 0.5 * (old[i].x + sim[i].acceleration.x) * h
                    sim[i].velocity.y += 0.5 * (old[i].y + sim[i].acceleration.y) * h
                }
            }
            pts.append(sim[probeIndex].position.cgPoint)
        }
        return pts
    }

    // MARK: Presets

    func load(_ p: OrbitPreset) {
        preset = p
        bodies.removeAll()
        flashes.removeAll()
        simTime = 0
        mergeCount = 0
        lastFrame = nil
        mergersEnabled = true
        timeWarp = 1.0

        switch p {
        case .solarSystem:
            viewSpan = 420
            let sunMass = 1000.0
            bodies.append(OrbitBody(name: "Sun", position: .zero, velocity: .zero, mass: sunMass, radius: 14, color: .sun, isStar: true, isLocked: true))
            func planet(_ name: String, _ dist: Double, _ mass: Double, _ radius: Double, _ c: BodyColor) -> OrbitBody {
                let v = (G * sunMass / dist).squareRoot()
                return OrbitBody(name: name, position: Vec2(x: dist, y: 0), velocity: Vec2(x: 0, y: v), mass: mass, radius: radius, color: c)
            }
            bodies.append(planet("Mercury", 50, 0.06, 2.2, BodyColor(r: 0.70, g: 0.66, b: 0.62)))
            bodies.append(planet("Venus", 85, 0.8, 3.6, BodyColor(r: 0.92, g: 0.78, b: 0.50)))
            let earth = planet("Earth", 125, 1.0, 3.9, BodyColor(r: 0.30, g: 0.60, b: 0.95))
            bodies.append(earth)
            let moonDist = 9.0
            let moonV = (G * earth.mass / moonDist).squareRoot()
            bodies.append(OrbitBody(name: "Moon", position: Vec2(x: earth.position.x + moonDist, y: 0),
                               velocity: Vec2(x: 0, y: earth.velocity.y + moonV), mass: 0.012, radius: 1.6,
                               color: BodyColor(r: 0.80, g: 0.80, b: 0.82)))
            var mars = planet("Mars", 175, 0.11, 3.0, BodyColor(r: 0.90, g: 0.42, b: 0.28))
            mars.position = Vec2(x: -175, y: 0)
            mars.velocity = Vec2(x: 0, y: -(G * sunMass / 175).squareRoot())
            bodies.append(mars)
            mergersEnabled = false

        case .figureEight:
            viewSpan = 3.2
            let x1 = 0.97000436, y1 = -0.24308753
            let vx3 = -0.93240737, vy3 = -0.86473146
            let c = [BodyColor(r: 0.40, g: 0.80, b: 1.0), BodyColor(r: 1.0, g: 0.55, b: 0.75), BodyColor(r: 1.0, g: 0.85, b: 0.40)]
            bodies.append(OrbitBody(name: "A", position: Vec2(x: x1, y: y1), velocity: Vec2(x: -vx3 / 2, y: -vy3 / 2), mass: 1, radius: 0.045, color: c[0], isStar: true))
            bodies.append(OrbitBody(name: "B", position: Vec2(x: -x1, y: -y1), velocity: Vec2(x: -vx3 / 2, y: -vy3 / 2), mass: 1, radius: 0.045, color: c[1], isStar: true))
            bodies.append(OrbitBody(name: "C", position: .zero, velocity: Vec2(x: vx3, y: vy3), mass: 1, radius: 0.045, color: c[2], isStar: true))
            mergersEnabled = false

        case .binaryStar:
            viewSpan = 600
            let m = 500.0
            let sep = 60.0
            // Each star orbits the barycenter at radius sep/2: v = sqrt(G m / (2 sep))
            let v = (G * m / (2 * sep)).squareRoot()
            bodies.append(OrbitBody(name: "Star A", position: Vec2(x: -sep / 2, y: 0), velocity: Vec2(x: 0, y: -v), mass: m, radius: 11, color: BodyColor(r: 1.0, g: 0.75, b: 0.35), isStar: true))
            bodies.append(OrbitBody(name: "Star B", position: Vec2(x: sep / 2, y: 0), velocity: Vec2(x: 0, y: v), mass: m, radius: 11, color: BodyColor(r: 0.55, g: 0.75, b: 1.0), isStar: true))
            let total = 2 * m
            let cols = [BodyColor(r: 0.45, g: 0.90, b: 0.70), BodyColor(r: 0.85, g: 0.60, b: 0.95), BodyColor(r: 0.95, g: 0.55, b: 0.45)]
            for (k, d) in [150.0, 210.0, 270.0].enumerated() {
                let vp = (G * total / d).squareRoot()
                let angle = Double(k) * 2.1
                let pos = Vec2(x: cos(angle) * d, y: sin(angle) * d)
                let vel = Vec2(x: -sin(angle) * vp, y: cos(angle) * vp)
                bodies.append(OrbitBody(name: "P\(k + 1)", position: pos, velocity: vel, mass: 0.5, radius: 3.2, color: cols[k]))
            }
            mergersEnabled = false

        case .slingshot:
            viewSpan = 600
            bodies.append(OrbitBody(name: "Star", position: .zero, velocity: .zero, mass: 1000, radius: 14, color: .sun, isStar: true, isLocked: true))
            let d = 150.0
            let vp = (G * 1000 / d).squareRoot()
            // Planet moving counter-clockwise, currently at the bottom.
            bodies.append(OrbitBody(name: "Planet", position: Vec2(x: 0, y: -d), velocity: Vec2(x: vp, y: 0), mass: 300, radius: 9, color: BodyColor(r: 0.85, g: 0.62, b: 0.38)))
            // Probe rising from below to pass behind the planet and gain speed.
            bodies.append(OrbitBody(name: "Probe", position: Vec2(x: 60, y: -300), velocity: Vec2(x: 0, y: 5), mass: 0.001, radius: 2.2, color: BodyColor(r: 0.55, g: 1.0, b: 0.95)))
            mergersEnabled = false

        case .ringAccretion:
            viewSpan = 460
            let starMass = 1000.0
            bodies.append(OrbitBody(name: "Star", position: .zero, velocity: .zero, mass: starMass, radius: 13, color: .sun, isStar: true, isLocked: true))
            let palette = [BodyColor(r: 0.75, g: 0.70, b: 0.62), BodyColor(r: 0.60, g: 0.75, b: 0.90), BodyColor(r: 0.90, g: 0.70, b: 0.55), BodyColor(r: 0.70, g: 0.85, b: 0.70)]
            for k in 0..<24 {
                let ring = k % 3
                let d = 90.0 + Double(ring) * 38.0 + Double.random(in: -6...6, using: &rng)
                let angle = Double(k) / 24.0 * 2 * Double.pi * 3 + Double.random(in: -0.1...0.1, using: &rng)
                let v = (G * starMass / d).squareRoot() * Double.random(in: 0.97...1.03, using: &rng)
                let pos = Vec2(x: cos(angle) * d, y: sin(angle) * d)
                let vel = Vec2(x: -sin(angle) * v, y: cos(angle) * v)
                bodies.append(OrbitBody(name: "rock\(k)", position: pos, velocity: vel, mass: Double.random(in: 0.3...1.2, using: &rng), radius: Double.random(in: 3.0...4.5, using: &rng), color: palette[k % palette.count]))
            }
            mergersEnabled = true
        }

        computeAccelerations(&bodies)
        computeTelemetry()
        objectWillChange.send()
    }
}
