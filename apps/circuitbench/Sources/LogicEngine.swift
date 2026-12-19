import Foundation
import SwiftUI
import Combine

// MARK: - Theme

enum CBTheme {
    static let background = Color(red: 0.055, green: 0.07, blue: 0.095)
    static let panel = Color(red: 0.09, green: 0.11, blue: 0.145)
    static let panelEdge = Color(red: 0.20, green: 0.24, blue: 0.30)
    static let grid = Color(red: 0.30, green: 0.42, blue: 0.58).opacity(0.28)
    static let high = Color(red: 1.0, green: 0.69, blue: 0.20)       // amber
    static let highAlt = Color(red: 0.22, green: 0.85, blue: 0.95)    // cyan
    static let low = Color(red: 0.32, green: 0.37, blue: 0.45)       // slate
    static let emerald = Color(red: 0.20, green: 0.85, blue: 0.55)
    static let text = Color(red: 0.86, green: 0.89, blue: 0.93)
    static let muted = Color(red: 0.55, green: 0.60, blue: 0.68)
    static let danger = Color(red: 0.95, green: 0.35, blue: 0.35)
}

// MARK: - LED colors

enum LEDColor: String, CaseIterable, Identifiable, Codable {
    case emerald, amber, red, cyan, violet, white

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .emerald: return Color(red: 0.20, green: 0.90, blue: 0.50)
        case .amber: return Color(red: 1.00, green: 0.70, blue: 0.20)
        case .red: return Color(red: 1.00, green: 0.30, blue: 0.30)
        case .cyan: return Color(red: 0.25, green: 0.85, blue: 1.00)
        case .violet: return Color(red: 0.72, green: 0.50, blue: 1.00)
        case .white: return Color(red: 0.95, green: 0.97, blue: 1.00)
        }
    }
}

// MARK: - Component kinds

enum ComponentKind: String, CaseIterable, Identifiable, Codable {
    case input = "INPUT"
    case clock = "CLOCK"
    case and = "AND"
    case or = "OR"
    case xor = "XOR"
    case nand = "NAND"
    case nor = "NOR"
    case not = "NOT"
    case dff = "D-FF"
    case led = "LED"
    case sevenSegment = "7-SEG"

    var id: String { rawValue }

    var inputCount: Int {
        switch self {
        case .input, .clock: return 0
        case .not, .led: return 1
        case .dff: return 2            // D, CLK
        case .sevenSegment: return 4   // b0 (LSB) .. b3 (MSB)
        default: return 2
        }
    }

    var outputCount: Int {
        switch self {
        case .led, .sevenSegment: return 0
        case .dff: return 2            // Q, !Q
        default: return 1
        }
    }

    func inputLabel(_ i: Int) -> String {
        switch self {
        case .dff: return i == 0 ? "D" : "CLK"
        case .sevenSegment: return "b\(i)"
        default: return ""
        }
    }

    func outputLabel(_ i: Int) -> String {
        if self == .dff { return i == 0 ? "Q" : "!Q" }
        return ""
    }

    var size: CGSize {
        switch self {
        case .input, .clock: return CGSize(width: 84, height: 52)
        case .not: return CGSize(width: 76, height: 48)
        case .led: return CGSize(width: 64, height: 56)
        case .dff: return CGSize(width: 90, height: 72)
        case .sevenSegment: return CGSize(width: 84, height: 116)
        default: return CGSize(width: 90, height: 60)
        }
    }

    var symbol: String {
        switch self {
        case .input: return "switch.2"
        case .clock: return "waveform.path"
        case .led: return "lightbulb"
        case .sevenSegment: return "textformat.123"
        default: return "cpu"
        }
    }
}

// MARK: - Component / wire models

struct LogicComponent: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var kind: ComponentKind
    var position: CGPoint          // center, canvas coordinates
    var label: String = ""
    /// INPUT: switch state. CLOCK: current level.
    var state: Bool = false
    /// CLOCK frequency in Hz.
    var clockHz: Double = 1.0
    /// D-FF stored bit and previous CLK level (edge detection).
    var storedQ: Bool = false
    var prevClock: Bool = true
    /// Current output pin levels.
    var outputs: [Bool] = []
    var ledColor: LEDColor = .emerald

    var rect: CGRect {
        let s = kind.size
        return CGRect(x: position.x - s.width / 2, y: position.y - s.height / 2, width: s.width, height: s.height)
    }

    func inputPinPosition(_ i: Int) -> CGPoint {
        let r = rect
        let n = max(kind.inputCount, 1)
        let y = r.minY + r.height * CGFloat(i + 1) / CGFloat(n + 1)
        return CGPoint(x: r.minX, y: y)
    }

    func outputPinPosition(_ i: Int) -> CGPoint {
        let r = rect
        let n = max(kind.outputCount, 1)
        let y = r.minY + r.height * CGFloat(i + 1) / CGFloat(n + 1)
        return CGPoint(x: r.maxX, y: y)
    }

    /// Value displayed on LEDs / 7-seg comes from resolved inputs, stored separately.
    var displayValue: Int = 0
    var lit: Bool = false
}

struct LogicWire: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var fromComponent: UUID
    var fromPin: Int
    var toComponent: UUID
    var toPin: Int
}

struct PinRef: Equatable, Hashable {
    var component: UUID
    var pin: Int
    var isOutput: Bool
}

// MARK: - Presets

enum CircuitPreset: String, CaseIterable, Identifiable {
    case halfAdder = "Half Adder"
    case srLatch = "SR NAND Latch"
    case rippleCounter = "4-Bit Ripple Counter"
    case xorComparator = "XOR Comparator"
    case blank = "Blank Canvas"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .halfAdder: return "2 inputs · XOR + AND → Sum & Carry"
        case .srLatch: return "Cross-coupled NANDs with memory"
        case .rippleCounter: return "Clock + 4 D-FFs → LEDs + hex display"
        case .xorComparator: return "4-bit A = B equality indicator"
        case .blank: return "Start from scratch"
        }
    }
}

// MARK: - Engine

final class LogicEngine: ObservableObject {
    @Published var components: [LogicComponent] = []
    @Published var wires: [LogicWire] = []
    @Published var isRunning: Bool = false
    @Published var presetName: String = CircuitPreset.halfAdder.rawValue
    @Published var tickCount: Int = 0
    /// Animation phase for signal flow on wires (0..1).
    @Published var flowPhase: Double = 0

    private var timer: Timer?
    private var lastTick: Date = Date()
    private var clockAccumulators: [UUID: Double] = [:]

    init() {
        load(.halfAdder)
    }

    deinit { timer?.invalidate() }

    // MARK: Lookup helpers

    func index(of id: UUID) -> Int? {
        components.firstIndex { $0.id == id }
    }

    func component(_ id: UUID) -> LogicComponent? {
        guard let i = index(of: id) else { return nil }
        return components[i]
    }

    // MARK: Editing

    @discardableResult
    func add(_ kind: ComponentKind, at point: CGPoint) -> UUID {
        var c = LogicComponent(kind: kind, position: point)
        c.outputs = Array(repeating: false, count: kind.outputCount)
        if kind == .clock { c.clockHz = 1.0 }
        if kind == .led {
            let palette = LEDColor.allCases
            c.ledColor = palette[components.filter { $0.kind == .led }.count % palette.count]
        }
        components.append(c)
        settle()
        return c.id
    }

    func move(_ id: UUID, to point: CGPoint) {
        guard let i = index(of: id) else { return }
        components[i].position = CGPoint(x: min(max(point.x, 40), 3000), y: min(max(point.y, 40), 2200))
    }

    func removeComponent(_ id: UUID) {
        components.removeAll { $0.id == id }
        wires.removeAll { $0.fromComponent == id || $0.toComponent == id }
        clockAccumulators[id] = nil
        settle()
    }

    func removeWire(_ id: UUID) {
        wires.removeAll { $0.id == id }
        settle()
    }

    func clearAll() {
        components.removeAll()
        wires.removeAll()
        clockAccumulators.removeAll()
        presetName = CircuitPreset.blank.rawValue
    }

    /// Connects an output pin to an input pin. Each input pin holds at most one wire.
    @discardableResult
    func connect(from a: PinRef, to b: PinRef) -> Bool {
        var out = a
        var inp = b
        if !out.isOutput && inp.isOutput { swap(&out, &inp) }
        guard out.isOutput, !inp.isOutput, out.component != inp.component else { return false }
        guard let src = component(out.component), let dst = component(inp.component) else { return false }
        guard out.pin < src.kind.outputCount, inp.pin < dst.kind.inputCount else { return false }
        wires.removeAll { $0.toComponent == inp.component && $0.toPin == inp.pin }
        if wires.contains(where: { $0.fromComponent == out.component && $0.fromPin == out.pin && $0.toComponent == inp.component && $0.toPin == inp.pin }) {
            return false
        }
        wires.append(LogicWire(fromComponent: out.component, fromPin: out.pin, toComponent: inp.component, toPin: inp.pin))
        settle()
        return true
    }

    func toggleInput(_ id: UUID) {
        guard let i = index(of: id), components[i].kind == .input else { return }
        components[i].state.toggle()
        settle()
    }

    func setClockHz(_ id: UUID, _ hz: Double) {
        guard let i = index(of: id), components[i].kind == .clock else { return }
        components[i].clockHz = min(max(hz, 0.25), 8)
    }

    func setLEDColor(_ id: UUID, _ c: LEDColor) {
        guard let i = index(of: id), components[i].kind == .led else { return }
        components[i].ledColor = c
    }

    func rename(_ id: UUID, _ label: String) {
        guard let i = index(of: id) else { return }
        components[i].label = String(label.prefix(12))
    }

    // MARK: Clock control

    func toggleRunning() {
        isRunning.toggle()
        if isRunning { startTimer() } else { stopTimer() }
    }

    private func startTimer() {
        stopTimer()
        lastTick = Date()
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.timerFired()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func timerFired() {
        let now = Date()
        let dt = min(now.timeIntervalSince(lastTick), 0.2)
        lastTick = now
        flowPhase = (flowPhase + dt * 0.8).truncatingRemainder(dividingBy: 1.0)
        var changed = false
        for i in components.indices where components[i].kind == .clock {
            let id = components[i].id
            let halfPeriod = 0.5 / max(components[i].clockHz, 0.05)
            var acc = (clockAccumulators[id] ?? 0) + dt
            while acc >= halfPeriod {
                acc -= halfPeriod
                components[i].state.toggle()
                changed = true
            }
            clockAccumulators[id] = acc
        }
        if changed {
            tickCount += 1
            settle()
        }
    }

    /// Manual single step: toggles every CLOCK once (one half-cycle) and propagates.
    func singleStep() {
        if isRunning { toggleRunning() }
        for i in components.indices where components[i].kind == .clock {
            components[i].state.toggle()
        }
        tickCount += 1
        settle()
    }

    /// Resets clocks low, flip-flops to 0 and inputs low.
    func resetState() {
        for i in components.indices {
            switch components[i].kind {
            case .clock, .input: components[i].state = false
            case .dff:
                components[i].storedQ = false
                components[i].prevClock = true
            default: break
            }
        }
        clockAccumulators.removeAll()
        tickCount = 0
        settle()
    }

    // MARK: Propagation

    func settle() {
        LogicEngine.propagate(&components, wires)
    }

    /// Cycle-safe iterative propagation (Gauss-Seidel relaxation with an iteration cap),
    /// so feedback loops such as SR latches settle instead of recursing forever.
    static func propagate(_ comps: inout [LogicComponent], _ wires: [LogicWire]) {
        var idx: [UUID: Int] = [:]
        for (i, c) in comps.enumerated() {
            idx[c.id] = i
            if c.outputs.count != c.kind.outputCount {
                comps[i].outputs = Array(repeating: false, count: c.kind.outputCount)
            }
        }
        // driver[component][inputPin] = (source component index, source pin)
        var driver: [[(Int, Int)?]] = comps.map { Array(repeating: nil, count: $0.kind.inputCount) }
        for w in wires {
            guard let s = idx[w.fromComponent], let d = idx[w.toComponent] else { continue }
            guard w.toPin < driver[d].count, w.fromPin < comps[s].kind.outputCount else { continue }
            driver[d][w.toPin] = (s, w.fromPin)
        }

        func inputs(_ d: Int, _ comps: [LogicComponent]) -> [Bool] {
            driver[d].map { drv in
                guard let (s, p) = drv, p < comps[s].outputs.count else { return false }
                return comps[s].outputs[p]
            }
        }

        for i in comps.indices where comps[i].kind == .input || comps[i].kind == .clock {
            comps[i].outputs = [comps[i].state]
        }

        // 1) + 2) Relax flip-flops and combinational logic together.
        // Flip-flops are edge-triggered: each one records the CLK level it last saw
        // (prevClock), so a rising edge is captured exactly once even though the
        // relaxation loops many times. Because the loop repeats, a Q change can
        // ripple into another flip-flop's CLK within the same settle (ripple counters).
        let maxIterations = 64;
        for _ in 0..<maxIterations {
            var stable = true
            for i in comps.indices {
                let k = comps[i].kind
                if k == .dff {
                    let ins = inputs(i, comps)
                    let d = ins.count > 0 ? ins[0] : false
                    let clk = ins.count > 1 ? ins[1] : false
                    if clk && !comps[i].prevClock {
                        if comps[i].storedQ != d { stable = false }
                        comps[i].storedQ = d
                    }
                    comps[i].prevClock = clk
                    let outs = [comps[i].storedQ, !comps[i].storedQ]
                    if comps[i].outputs != outs {
                        comps[i].outputs = outs
                        stable = false
                    }
                    continue
                }
                switch k {
                case .input, .clock, .led, .sevenSegment:
                    continue
                default:
                    break
                }
                let ins = inputs(i, comps)
                let a = ins.count > 0 ? ins[0] : false
                let b = ins.count > 1 ? ins[1] : false
                let out: Bool
                switch k {
                case .and: out = a && b
                case .or: out = a || b
                case .xor: out = a != b
                case .nand: out = !(a && b)
                case .nor: out = !(a || b)
                case .not: out = !a
                default: out = false
                }
                if comps[i].outputs.first != out {
                    comps[i].outputs = [out]
                    stable = false
                }
            }
            if stable { break }
        }

        // 3) Displays.
        for i in comps.indices {
            switch comps[i].kind {
            case .led:
                let ins = inputs(i, comps)
                comps[i].lit = ins.first ?? false
            case .sevenSegment:
                let ins = inputs(i, comps)
                var v = 0
                for (bit, on) in ins.enumerated() where on { v |= (1 << bit) }
                comps[i].displayValue = v
            case .dff:
                comps[i].outputs = [comps[i].storedQ, !comps[i].storedQ]
            default:
                break
            }
        }
    }

    /// Signal level carried by a wire (its source output pin).
    func wireLevel(_ w: LogicWire) -> Bool {
        guard let s = component(w.fromComponent), w.fromPin < s.outputs.count else { return false }
        return s.outputs[w.fromPin]
    }

    // MARK: Truth table

    struct TruthTable {
        var inputNames: [String] = []
        var outputNames: [String] = []
        var rows: [([Bool], [Bool])] = []
        var truncatedInputs: Bool = false
        var note: String = ""
    }

    func truthTable() -> TruthTable {
        var table = TruthTable()
        let allInputs = components.enumerated().filter { $0.element.kind == .input }
        let sorted = allInputs.sorted { a, b in
            if abs(a.element.position.y - b.element.position.y) > 30 { return a.element.position.y < b.element.position.y }
            return a.element.position.x < b.element.position.x
        }
        table.truncatedInputs = sorted.count > 4
        let used = Array(sorted.prefix(4))
        guard !used.isEmpty else {
            table.note = "Add at least one INPUT toggle to build a truth table."
            return table
        }
        let observers = components.enumerated().filter { [.led, .sevenSegment].contains($0.element.kind) }
        guard !observers.isEmpty else {
            table.note = "Add an LED or 7-segment display to observe outputs."
            return table
        }
        for (n, u) in used.enumerated() {
            table.inputNames.append(u.element.label.isEmpty ? "IN\(n)" : u.element.label)
        }
        for (n, o) in observers.enumerated() {
            let base = o.element.label.isEmpty ? (o.element.kind == .led ? "LED\(n)" : "HEX\(n)") : o.element.label
            if o.element.kind == .sevenSegment {
                table.outputNames.append(base)
            } else {
                table.outputNames.append(base)
            }
        }
        let count = used.count
        for combo in 0..<(1 << count) {
            var copy = components
            for (bit, u) in used.enumerated() {
                let value = (combo >> (count - 1 - bit)) & 1 == 1
                copy[u.offset].state = value
            }
            // Start from a fresh combinational evaluation; keep flip-flop memory as-is.
            LogicEngine.propagate(&copy, wires)
            var ins: [Bool] = []
            for (bit, _) in used.enumerated() {
                ins.append((combo >> (count - 1 - bit)) & 1 == 1)
            }
            var outs: [Bool] = []
            for o in observers {
                if o.element.kind == .sevenSegment {
                    outs.append(copy[o.offset].displayValue != 0)
                } else {
                    outs.append(copy[o.offset].lit)
                }
            }
            // Store 7-seg values encoded: handled by parallel hex list below.
            table.rows.append((ins, outs))
        }
        if table.truncatedInputs { table.note = "More than 4 inputs: only the first 4 are enumerated." }
        if components.contains(where: { $0.kind == .dff || $0.kind == .clock }) {
            table.note += (table.note.isEmpty ? "" : " ") + "Sequential parts keep their current stored state."
        }
        hexColumns = observers.map { $0.element.kind == .sevenSegment }
        return table
    }

    /// Parallel flag for each observer column: true if it is a 7-segment display.
    private(set) var hexColumns: [Bool] = []

    /// 7-segment display values per row (only for sevenSegment observers).
    func truthTableHexValues() -> [[Int?]] {
        let allInputs = components.enumerated().filter { $0.element.kind == .input }
        let sorted = allInputs.sorted { a, b in
            if abs(a.element.position.y - b.element.position.y) > 30 { return a.element.position.y < b.element.position.y }
            return a.element.position.x < b.element.position.x
        }
        let used = Array(sorted.prefix(4))
        let observers = components.enumerated().filter { [.led, .sevenSegment].contains($0.element.kind) }
        var result: [[Int?]] = []
        let count = used.count
        guard count > 0 else { return result }
        for combo in 0..<(1 << count) {
            var copy = components
            for (bit, u) in used.enumerated() {
                copy[u.offset].state = (combo >> (count - 1 - bit)) & 1 == 1
            }
            LogicEngine.propagate(&copy, wires)
            result.append(observers.map { $0.element.kind == .sevenSegment ? copy[$0.offset].displayValue : nil })
        }
        return result
    }

    // MARK: Presets

    func load(_ preset: CircuitPreset) {
        if isRunning { toggleRunning() }
        components.removeAll()
        wires.removeAll()
        clockAccumulators.removeAll()
        tickCount = 0
        presetName = preset.rawValue

        func make(_ kind: ComponentKind, _ x: CGFloat, _ y: CGFloat, _ label: String = "", on: Bool = false, color: LEDColor = .emerald) -> UUID {
            var c = LogicComponent(kind: kind, position: CGPoint(x: x, y: y))
            c.label = label
            c.state = on
            c.ledColor = color
            c.outputs = Array(repeating: false, count: kind.outputCount)
            components.append(c)
            return c.id
        }
        func link(_ a: UUID, _ ap: Int, _ b: UUID, _ bp: Int) {
            wires.append(LogicWire(fromComponent: a, fromPin: ap, toComponent: b, toPin: bp))
        }

        switch preset {
        case .blank:
            break

        case .halfAdder:
            let a = make(.input, 120, 140, "A", on: true)
            let b = make(.input, 120, 300, "B")
            let x = make(.xor, 340, 160)
            let n = make(.and, 340, 300)
            let sum = make(.led, 560, 160, "SUM", color: .emerald)
            let carry = make(.led, 560, 300, "CARRY", color: .amber)
            link(a, 0, x, 0); link(b, 0, x, 1)
            link(a, 0, n, 0); link(b, 0, n, 1)
            link(x, 0, sum, 0)
            link(n, 0, carry, 0)

        case .srLatch:
            // Active-low inputs: S! and R! rest HIGH (1). Pulse one LOW to set/reset.
            let s = make(.input, 120, 140, "S!", on: true)
            let r = make(.input, 120, 340, "R!", on: true)
            let n1 = make(.nand, 340, 160)
            let n2 = make(.nand, 340, 320)
            let q = make(.led, 560, 160, "Q", color: .emerald)
            let nq = make(.led, 560, 320, "!Q", color: .red)
            link(s, 0, n1, 0)
            link(n2, 0, n1, 1)
            link(n1, 0, n2, 0)
            link(r, 0, n2, 1)
            link(n1, 0, q, 0)
            link(n2, 0, nq, 0)

        case .rippleCounter:
            let clk = make(.clock, 110, 420, "CLK")
            if let i = index(of: clk) { components[i].clockHz = 2.0 }
            var ffs: [UUID] = []
            for bit in 0..<4 {
                let x = CGFloat(300 + bit * 170)
                ffs.append(make(.dff, x, 200, "FF\(bit)"))
            }
            for bit in 0..<4 {
                let x = CGFloat(300 + bit * 170)
                let inv = make(.not, x, 330, "")
                link(ffs[bit], 0, inv, 0)
                link(inv, 0, ffs[bit], 0)      // D = !Q  → toggle flip-flop
            }
            link(clk, 0, ffs[0], 1)
            for bit in 1..<4 {
                link(ffs[bit - 1], 1, ffs[bit], 1)   // CLK = previous !Q (rising when previous Q falls)
            }
            let colors: [LEDColor] = [.cyan, .emerald, .amber, .violet]
            for bit in 0..<4 {
                let led = make(.led, CGFloat(300 + bit * 170), 70, "Q\(bit)", color: colors[bit])
                link(ffs[bit], 0, led, 0)
            }
            let seg = make(.sevenSegment, 1010, 200, "COUNT")
            for bit in 0..<4 {
                link(ffs[bit], 0, seg, bit)
            }

        case .xorComparator:
            let a0 = make(.input, 110, 90, "A0", on: true)
            let a1 = make(.input, 110, 190, "A1")
            let a2 = make(.input, 110, 290, "A2", on: true)
            let a3 = make(.input, 110, 390, "A3")
            let b0 = make(.input, 110, 510, "B0", on: true)
            let b1 = make(.input, 110, 610, "B1")
            let b2 = make(.input, 110, 710, "B2", on: true)
            let b3 = make(.input, 110, 810, "B3")
            var xors: [UUID] = []
            let A = [a0, a1, a2, a3]
            let B = [b0, b1, b2, b3]
            for bit in 0..<4 {
                let x = make(.xor, 320, CGFloat(140 + bit * 200))
                link(A[bit], 0, x, 0)
                link(B[bit], 0, x, 1)
                xors.append(x)
            }
            let o1 = make(.or, 520, 240)
            let o2 = make(.or, 520, 640)
            let o3 = make(.or, 700, 440)
            link(xors[0], 0, o1, 0); link(xors[1], 0, o1, 1)
            link(xors[2], 0, o2, 0); link(xors[3], 0, o2, 1)
            link(o1, 0, o3, 0); link(o2, 0, o3, 1)
            let inv = make(.not, 860, 380)
            link(o3, 0, inv, 0)
            let eq = make(.led, 1020, 380, "A=B", color: .emerald)
            let ne = make(.led, 860, 520, "A≠B", color: .red)
            link(inv, 0, eq, 0)
            link(o3, 0, ne, 0)
        }
        settle()
    }
}
