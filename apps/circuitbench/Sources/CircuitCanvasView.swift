import SwiftUI
import Combine

// MARK: - App

@main
struct CircuitBenchApp: App {
    @StateObject private var engine = LogicEngine()

    var body: some Scene {
        WindowGroup {
            CircuitBenchRootView()
                .environmentObject(engine)
                .preferredColorScheme(.dark)
        }
    }
}

// MARK: - Tool modes

enum CanvasTool: String, CaseIterable, Identifiable {
    case select = "Select"
    case wire = "Wire"
    case delete = "Delete"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .select: return "hand.draw"
        case .wire: return "point.topleft.down.curvedto.point.bottomright.up"
        case .delete: return "trash"
        }
    }
}

// MARK: - Root

struct CircuitBenchRootView: View {
    @EnvironmentObject var engine: LogicEngine
    @State private var tool: CanvasTool = .select
    @State private var pendingPin: PinRef? = nil
    @State private var selectedComponent: UUID? = nil
    @State private var selectedWire: UUID? = nil
    @State private var showTruthTable = false
    @State private var showPresets = false
    @State private var scale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var statusText: String = "Tap an INPUT to toggle it"

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ZStack(alignment: .bottom) {
                CircuitCanvasView(tool: $tool,
                                  pendingPin: $pendingPin,
                                  selectedComponent: $selectedComponent,
                                  selectedWire: $selectedWire,
                                  scale: $scale,
                                  offset: $offset,
                                  statusText: $statusText)
                VStack(spacing: 8) {
                    if let id = selectedComponent, let c = engine.component(id) {
                        InspectorBar(component: c, onDelete: {
                            engine.removeComponent(id)
                            selectedComponent = nil
                        }, onClose: { selectedComponent = nil })
                    } else if let wid = selectedWire {
                        WireInspectorBar(onDelete: {
                            engine.removeWire(wid)
                            selectedWire = nil
                        }, onClose: { selectedWire = nil })
                    }
                    statusLine
                }
                .padding(.bottom, 8)
            }
            paletteBar
        }
        .background(CBTheme.background.ignoresSafeArea())
        .sheet(isPresented: $showTruthTable) {
            TruthTableView().environmentObject(engine)
        }
        .sheet(isPresented: $showPresets) {
            PresetSheet { preset in
                engine.load(preset)
                selectedComponent = nil
                selectedWire = nil
                pendingPin = nil
                scale = 1
                offset = .zero
                showPresets = false
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("CIRCUITBENCH")
                    .font(.system(size: 15, weight: .heavy, design: .monospaced))
                    .foregroundColor(CBTheme.text)
                Text(engine.presetName.uppercased())
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(CBTheme.highAlt)
            }
            Spacer()
            Button { showPresets = true } label: {
                ToolLabel(icon: "square.grid.2x2", title: "Presets", tint: CBTheme.text)
            }
            Button { showTruthTable = true } label: {
                ToolLabel(icon: "tablecells", title: "Truth", tint: CBTheme.text)
            }
            Button {
                engine.resetState()
                statusText = "State reset"
            } label: {
                ToolLabel(icon: "arrow.counterclockwise", title: "Reset", tint: CBTheme.text)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(CBTheme.panel)
        .overlay(Rectangle().frame(height: 1).foregroundColor(CBTheme.panelEdge), alignment: .bottom)
    }

    private var statusLine: some View {
        Text(statusText)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundColor(CBTheme.muted)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(CBTheme.panel.opacity(0.9)))
    }

    private var paletteBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(CanvasTool.allCases) { t in
                    Button {
                        tool = t
                        pendingPin = nil
                        statusText = hint(for: t)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: t.icon)
                            Text(t.rawValue)
                        }
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundColor(tool == t ? CBTheme.background : CBTheme.text)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 7).fill(tool == t ? CBTheme.highAlt : CBTheme.panel))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(CBTheme.panelEdge, lineWidth: 1))
                    }
                }
                Spacer()
                clockControls
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text("ADD")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(CBTheme.muted)
                    ForEach(ComponentKind.allCases) { kind in
                        Button {
                            addComponent(kind)
                        } label: {
                            Text(kind.rawValue)
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundColor(CBTheme.text)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 6).fill(CBTheme.panel))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(CBTheme.emerald.opacity(0.5), lineWidth: 1))
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(CBTheme.panel)
        .overlay(Rectangle().frame(height: 1).foregroundColor(CBTheme.panelEdge), alignment: .top)
    }

    private var clockControls: some View {
        HStack(spacing: 6) {
            Button {
                engine.toggleRunning()
                statusText = engine.isRunning ? "Clock running" : "Clock paused"
            } label: {
                Image(systemName: engine.isRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(CBTheme.background)
                    .frame(width: 36, height: 30)
                    .background(RoundedRectangle(cornerRadius: 7).fill(engine.isRunning ? CBTheme.high : CBTheme.emerald))
            }
            Button {
                engine.singleStep()
                statusText = "Single step · tick \(engine.tickCount)"
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "forward.frame.fill")
                    Text("STEP")
                }
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(CBTheme.text)
                .frame(height: 30)
                .padding(.horizontal, 8)
                .background(RoundedRectangle(cornerRadius: 7).fill(CBTheme.panel))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(CBTheme.high.opacity(0.7), lineWidth: 1))
            }
        }
    }

    private func hint(for t: CanvasTool) -> String {
        switch t {
        case .select: return "Drag parts to move · tap INPUT / CLOCK to toggle · drag empty space to pan"
        case .wire: return "Tap an output pin (right), then an input pin (left)"
        case .delete: return "Tap a part or a wire to delete it"
        }
    }

    private func addComponent(_ kind: ComponentKind) {
        // Place near the center of the current view.
        let cx = (220 - offset.width) / scale + CGFloat(engine.components.count % 5) * 14
        let cy = (260 - offset.height) / scale + CGFloat(engine.components.count % 7) * 12
        let id = engine.add(kind, at: CGPoint(x: max(cx, 60), y: max(cy, 60)))
        selectedComponent = id
        selectedWire = nil
        statusText = "Added \(kind.rawValue)"
    }
}

struct ToolLabel: View {
    let icon: String
    let title: String
    let tint: Color

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold))
            Text(title).font(.system(size: 9, weight: .semibold, design: .monospaced))
        }
        .foregroundColor(tint)
        .frame(width: 52, height: 38)
        .background(RoundedRectangle(cornerRadius: 7).fill(CBTheme.background))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(CBTheme.panelEdge, lineWidth: 1))
    }
}

// MARK: - Inspectors

struct InspectorBar: View {
    @EnvironmentObject var engine: LogicEngine
    let component: LogicComponent
    let onDelete: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(component.kind.rawValue)
                .font(.system(size: 12, weight: .heavy, design: .monospaced))
                .foregroundColor(CBTheme.highAlt)
            TextField("Label", text: Binding(
                get: { component.label },
                set: { engine.rename(component.id, $0) }
            ))
            .font(.system(size: 12, design: .monospaced))
            .textFieldStyle(.roundedBorder)
            .frame(width: 90)

            if component.kind == .clock {
                Text(String(format: "%.2f Hz", component.clockHz))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(CBTheme.text)
                Slider(value: Binding(
                    get: { component.clockHz },
                    set: { engine.setClockHz(component.id, $0) }
                ), in: 0.25...8)
                .frame(width: 110)
                .accentColor(CBTheme.high)
            }
            if component.kind == .led {
                HStack(spacing: 5) {
                    ForEach(LEDColor.allCases) { c in
                        Circle()
                            .fill(c.color)
                            .frame(width: 18, height: 18)
                            .overlay(Circle().stroke(Color.white, lineWidth: component.ledColor == c ? 2 : 0))
                            .onTapGesture { engine.setLEDColor(component.id, c) }
                    }
                }
            }
            Spacer(minLength: 0)
            Button(action: onDelete) {
                Image(systemName: "trash").foregroundColor(CBTheme.danger)
            }
            Button(action: onClose) {
                Image(systemName: "xmark").foregroundColor(CBTheme.muted)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(CBTheme.panel.opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(CBTheme.panelEdge, lineWidth: 1))
        .padding(.horizontal, 10)
    }
}

struct WireInspectorBar: View {
    let onDelete: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack {
            Text("WIRE SELECTED")
                .font(.system(size: 12, weight: .heavy, design: .monospaced))
                .foregroundColor(CBTheme.high)
            Spacer()
            Button(action: onDelete) {
                Label("Delete wire", systemImage: "trash")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(CBTheme.danger)
            }
            Button(action: onClose) {
                Image(systemName: "xmark").foregroundColor(CBTheme.muted)
            }
            .padding(.leading, 8)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(CBTheme.panel.opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(CBTheme.panelEdge, lineWidth: 1))
        .padding(.horizontal, 10)
    }
}

// MARK: - Preset sheet

struct PresetSheet: View {
    let onPick: (CircuitPreset) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                ForEach(CircuitPreset.allCases) { p in
                    Button {
                        onPick(p)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.rawValue)
                                .font(.system(size: 15, weight: .bold, design: .monospaced))
                                .foregroundColor(CBTheme.text)
                            Text(p.subtitle)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(CBTheme.muted)
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(CBTheme.panel)
                }
            }
            .navigationTitle("Presets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Canvas

struct CircuitCanvasView: View {
    @EnvironmentObject var engine: LogicEngine
    @Binding var tool: CanvasTool
    @Binding var pendingPin: PinRef?
    @Binding var selectedComponent: UUID?
    @Binding var selectedWire: UUID?
    @Binding var scale: CGFloat
    @Binding var offset: CGSize
    @Binding var statusText: String

    @GestureState private var pinch: CGFloat = 1.0
    @State private var dragTarget: UUID? = nil
    @State private var dragStartPosition: CGPoint = .zero
    @State private var panStart: CGSize = .zero
    @State private var dragMode: DragMode = .none
    @State private var dragMoved: Bool = false

    enum DragMode { case none, component, pan }

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
                Canvas { context, size in
                    draw(context: &context, size: size, date: timeline.date)
                }
            }
            .background(CBTheme.background)
            .contentShape(Rectangle())
            .gesture(dragGesture)
            .simultaneousGesture(magnifyGesture)
            .onTapGesture(count: 2) {
                withAnimation(.easeOut(duration: 0.2)) {
                    scale = 1
                    offset = .zero
                }
            }
            .clipped()
            .overlay(zoomBadge(geo.size), alignment: .topTrailing)
        }
    }

    private func zoomBadge(_ size: CGSize) -> some View {
        Text(String(format: "%.0f%%", scale * pinch * 100))
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundColor(CBTheme.muted)
            .padding(6)
    }

    private var effectiveScale: CGFloat { max(0.3, min(3.0, scale * pinch)) }

    private func toCanvas(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - offset.width) / effectiveScale, y: (p.y - offset.height) / effectiveScale)
    }

    // MARK: Gestures

    private var magnifyGesture: some Gesture {
        MagnificationGesture()
            .updating($pinch) { value, state, _ in state = value }
            .onEnded { value in
                scale = max(0.3, min(3.0, scale * value))
            }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let dist = hypot(value.translation.width, value.translation.height)
                if dragMode == .none {
                    let start = toCanvas(value.startLocation)
                    if tool == .select, let hit = componentHit(start) {
                        dragMode = .component
                        dragTarget = hit
                        dragStartPosition = engine.component(hit)?.position ?? .zero
                    } else {
                        dragMode = .pan
                        panStart = offset
                    }
                }
                if dist > 6 { dragMoved = true }
                guard dragMoved else { return }
                switch dragMode {
                case .component:
                    if let id = dragTarget {
                        let dx = value.translation.width / effectiveScale
                        let dy = value.translation.height / effectiveScale
                        engine.move(id, to: CGPoint(x: dragStartPosition.x + dx, y: dragStartPosition.y + dy))
                    }
                case .pan:
                    offset = CGSize(width: panStart.width + value.translation.width,
                                    height: panStart.height + value.translation.height)
                case .none:
                    break
                }
            }
            .onEnded { value in
                if !dragMoved {
                    handleTap(at: toCanvas(value.startLocation))
                } else if dragMode == .component, let id = dragTarget {
                    selectedComponent = id
                    selectedWire = nil
                }
                dragMode = .none
                dragTarget = nil
                dragMoved = false
            }
    }

    private func componentHit(_ p: CGPoint) -> UUID? {
        for c in engine.components.reversed() where c.rect.insetBy(dx: -4, dy: -4).contains(p) {
            return c.id
        }
        return nil
    }

    private func pinHit(_ p: CGPoint) -> PinRef? {
        let radius: CGFloat = 18 / max(effectiveScale, 0.5)
        var best: (PinRef, CGFloat)? = nil
        for c in engine.components {
            for i in 0..<c.kind.inputCount {
                let d = distance(c.inputPinPosition(i), p)
                if d < radius && (best == nil || d < best!.1) {
                    best = (PinRef(component: c.id, pin: i, isOutput: false), d)
                }
            }
            for i in 0..<c.kind.outputCount {
                let d = distance(c.outputPinPosition(i), p)
                if d < radius && (best == nil || d < best!.1) {
                    best = (PinRef(component: c.id, pin: i, isOutput: true), d)
                }
            }
        }
        return best?.0
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }

    private func wireHit(_ p: CGPoint) -> UUID? {
        var best: (UUID, CGFloat)? = nil
        for w in engine.wires {
            guard let a = engine.component(w.fromComponent), let b = engine.component(w.toComponent) else { continue }
            let p0 = a.outputPinPosition(w.fromPin)
            let p3 = b.inputPinPosition(w.toPin)
            for s in 0...24 {
                let t = CGFloat(s) / 24
                let pt = bezierPoint(p0, p3, t)
                let d = distance(pt, p)
                if d < 12 && (best == nil || d < best!.1) { best = (w.id, d) }
            }
        }
        return best?.0
    }

    private func handleTap(at p: CGPoint) {
        switch tool {
        case .wire:
            guard let pin = pinHit(p) else {
                pendingPin = nil
                statusText = "Tap a pin to start or finish a wire"
                return
            }
            if let first = pendingPin {
                if first == pin {
                    pendingPin = nil
                    return
                }
                if first.isOutput == pin.isOutput {
                    pendingPin = pin
                    statusText = pin.isOutput ? "Output picked · now tap an input pin" : "Input picked · now tap an output pin"
                    return
                }
                if engine.connect(from: first, to: pin) {
                    statusText = "Wire connected"
                } else {
                    statusText = "Can't connect those pins"
                }
                pendingPin = nil
            } else {
                pendingPin = pin
                statusText = pin.isOutput ? "Output picked · now tap an input pin" : "Input picked · now tap an output pin"
            }

        case .delete:
            if let pin = pinHit(p), !pin.isOutput,
               let w = engine.wires.first(where: { $0.toComponent == pin.component && $0.toPin == pin.pin }) {
                engine.removeWire(w.id)
                statusText = "Wire deleted"
                return
            }
            if let c = componentHit(p) {
                engine.removeComponent(c)
                if selectedComponent == c { selectedComponent = nil }
                statusText = "Part deleted"
                return
            }
            if let w = wireHit(p) {
                engine.removeWire(w)
                statusText = "Wire deleted"
            }

        case .select:
            if let pin = pinHit(p), pin.isOutput == false || pin.isOutput == true {
                // tapping directly on a pin in select mode starts wiring
                tool = .wire
                pendingPin = pin
                statusText = "Wire mode · tap the other pin"
                return
            }
            if let c = componentHit(p) {
                selectedWire = nil
                if let comp = engine.component(c), comp.kind == .input {
                    engine.toggleInput(c)
                    selectedComponent = c
                    statusText = "\(comp.label.isEmpty ? "INPUT" : comp.label) = \(engine.component(c)?.state == true ? 1 : 0)"
                } else if let comp = engine.component(c), comp.kind == .clock {
                    engine.singleStepClockOnly(c)
                    selectedComponent = c
                    statusText = "Clock toggled"
                } else {
                    selectedComponent = (selectedComponent == c) ? nil : c
                }
                return
            }
            if let w = wireHit(p) {
                selectedWire = w
                selectedComponent = nil
                return
            }
            selectedComponent = nil
            selectedWire = nil
        }
    }

    // MARK: Drawing

    private func draw(context: inout GraphicsContext, size: CGSize, date: Date) {
        let s = effectiveScale
        context.translateBy(x: offset.width, y: offset.height)
        context.scaleBy(x: s, y: s)

        drawGrid(&context, size: size, scale: s)

        let phase = engine.isRunning ? engine.flowPhase : date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.25) / 1.25

        for w in engine.wires {
            drawWire(&context, w, phase: phase)
        }

        for c in engine.components {
            drawComponent(&context, c)
        }

        if let pin = pendingPin, let c = engine.component(pin.component) {
            let pt = pin.isOutput ? c.outputPinPosition(pin.pin) : c.inputPinPosition(pin.pin)
            let ring = Path(ellipseIn: CGRect(x: pt.x - 11, y: pt.y - 11, width: 22, height: 22))
            context.stroke(ring, with: .color(CBTheme.highAlt), lineWidth: 2.5)
        }
    }

    private func drawGrid(_ context: inout GraphicsContext, size: CGSize, scale s: CGFloat) {
        let spacing: CGFloat = 24
        let minX = -offset.width / s
        let minY = -offset.height / s
        let maxX = minX + size.width / s
        let maxY = minY + size.height / s
        var x = floor(minX / spacing) * spacing
        var dots = Path()
        while x <= maxX {
            var y = floor(minY / spacing) * spacing
            while y <= maxY {
                dots.addEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                y += spacing
            }
            x += spacing
        }
        context.fill(dots, with: .color(CBTheme.grid))
    }

    private func controlPoints(_ p0: CGPoint, _ p3: CGPoint) -> (CGPoint, CGPoint) {
        let dx = max(abs(p3.x - p0.x) * 0.5, 40)
        return (CGPoint(x: p0.x + dx, y: p0.y), CGPoint(x: p3.x - dx, y: p3.y))
    }

    private func bezierPoint(_ p0: CGPoint, _ p3: CGPoint, _ t: CGFloat) -> CGPoint {
        let (p1, p2) = controlPoints(p0, p3)
        let u = 1 - t
        let x = u*u*u*p0.x + 3*u*u*t*p1.x + 3*u*t*t*p2.x + t*t*t*p3.x
        let y = u*u*u*p0.y + 3*u*u*t*p1.y + 3*u*t*t*p2.y + t*t*t*p3.y
        return CGPoint(x: x, y: y)
    }

    private func drawWire(_ context: inout GraphicsContext, _ w: LogicWire, phase: Double) {
        guard let a = engine.component(w.fromComponent), let b = engine.component(w.toComponent) else { return }
        let p0 = a.outputPinPosition(w.fromPin)
        let p3 = b.inputPinPosition(w.toPin)
        let (p1, p2) = controlPoints(p0, p3)
        var path = Path()
        path.move(to: p0)
        path.addCurve(to: p3, control1: p1, control2: p2)
        let high = engine.wireLevel(w)
        let selected = selectedWire == w.id
        let color: Color = high ? (w.fromPin == 1 && a.kind == .dff ? CBTheme.highAlt : CBTheme.high) : CBTheme.low
        if high {
            context.stroke(path, with: .color(color.opacity(0.25)), style: StrokeStyle(lineWidth: 8, lineCap: .round))
        }
        context.stroke(path, with: .color(selected ? CBTheme.danger : color), style: StrokeStyle(lineWidth: selected ? 3.5 : 2.4, lineCap: .round))
        if high {
            // Flowing pulse dots along HIGH wires.
            for k in 0..<3 {
                let t = CGFloat((phase + Double(k) / 3).truncatingRemainder(dividingBy: 1))
                let pt = bezierPoint(p0, p3, t)
                context.fill(Path(ellipseIn: CGRect(x: pt.x - 2.6, y: pt.y - 2.6, width: 5.2, height: 5.2)), with: .color(Color.white.opacity(0.85)))
            }
        }
    }

    private func drawComponent(_ context: inout GraphicsContext, _ c: LogicComponent) {
        let r = c.rect
        let selected = selectedComponent == c.id
        let body = Path(roundedRect: r, cornerRadius: 8)
        context.fill(body, with: .color(CBTheme.panel))
        context.stroke(body, with: .color(selected ? CBTheme.highAlt : CBTheme.panelEdge), lineWidth: selected ? 2.2 : 1.2)

        switch c.kind {
        case .input:
            drawSwitch(&context, c, r)
        case .clock:
            drawClock(&context, c, r)
        case .led:
            drawLED(&context, c, r)
        case .sevenSegment:
            drawSevenSegment(&context, c, r)
        case .dff:
            drawText(&context, "D-FF", at: CGPoint(x: r.midX, y: r.midY - 8), size: 14, color: CBTheme.text, weight: .heavy)
            let q = c.outputs.first ?? false
            drawText(&context, q ? "Q=1" : "Q=0", at: CGPoint(x: r.midX, y: r.midY + 12), size: 11, color: q ? CBTheme.high : CBTheme.muted)
        default:
            drawText(&context, c.kind.rawValue, at: CGPoint(x: r.midX, y: r.midY), size: 15, color: CBTheme.text, weight: .heavy)
        }

        if !c.label.isEmpty {
            drawText(&context, c.label, at: CGPoint(x: r.midX, y: r.minY - 10), size: 11, color: CBTheme.highAlt, weight: .bold)
        }

        // Pins
        for i in 0..<c.kind.inputCount {
            let p = c.inputPinPosition(i)
            let level = inputLevel(c, i)
            drawPin(&context, p, high: level)
            let label = c.kind.inputLabel(i)
            if !label.isEmpty {
                drawText(&context, label, at: CGPoint(x: p.x + 14, y: p.y), size: 9, color: CBTheme.muted)
            }
        }
        for i in 0..<c.kind.outputCount {
            let p = c.outputPinPosition(i)
            let level = i < c.outputs.count ? c.outputs[i] : false
            drawPin(&context, p, high: level)
            let label = c.kind.outputLabel(i)
            if !label.isEmpty {
                drawText(&context, label, at: CGPoint(x: p.x - 14, y: p.y), size: 9, color: CBTheme.muted)
            }
        }
    }

    private func inputLevel(_ c: LogicComponent, _ pin: Int) -> Bool {
        guard let w = engine.wires.first(where: { $0.toComponent == c.id && $0.toPin == pin }) else { return false }
        return engine.wireLevel(w)
    }

    private func drawPin(_ context: inout GraphicsContext, _ p: CGPoint, high: Bool) {
        let rect = CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)
        if high {
            context.fill(Path(ellipseIn: rect.insetBy(dx: -3, dy: -3)), with: .color(CBTheme.high.opacity(0.3)))
        }
        context.fill(Path(ellipseIn: rect), with: .color(high ? CBTheme.high : CBTheme.low))
        context.stroke(Path(ellipseIn: rect), with: .color(CBTheme.background), lineWidth: 1.5)
    }

    private func drawText(_ context: inout GraphicsContext, _ text: String, at p: CGPoint, size: CGFloat, color: Color, weight: Font.Weight = .medium) {
        let t = Text(text).font(.system(size: size, weight: weight, design: .monospaced)).foregroundColor(color)
        context.draw(t, at: p, anchor: .center)
    }

    private func drawSwitch(_ context: inout GraphicsContext, _ c: LogicComponent, _ r: CGRect) {
        let track = CGRect(x: r.minX + 10, y: r.midY - 9, width: 40, height: 18)
        context.fill(Path(roundedRect: track, cornerRadius: 9), with: .color(c.state ? CBTheme.emerald.opacity(0.8) : CBTheme.low.opacity(0.6)))
        let knobX = c.state ? track.maxX - 9 : track.minX + 9
        context.fill(Path(ellipseIn: CGRect(x: knobX - 7, y: track.midY - 7, width: 14, height: 14)), with: .color(Color.white))
        drawText(&context, c.state ? "1" : "0", at: CGPoint(x: r.maxX - 16, y: r.midY), size: 16, color: c.state ? CBTheme.emerald : CBTheme.muted, weight: .heavy)
    }

    private func drawClock(_ context: inout GraphicsContext, _ c: LogicComponent, _ r: CGRect) {
        var p = Path()
        let x0 = r.minX + 8
        let yTop = r.midY - 8
        let yBot = r.midY + 8
        let w: CGFloat = 9
        p.move(to: CGPoint(x: x0, y: yBot))
        for k in 0..<3 {
            let x = x0 + CGFloat(k) * w * 2
            p.addLine(to: CGPoint(x: x, y: yTop))
            p.addLine(to: CGPoint(x: x + w, y: yTop))
            p.addLine(to: CGPoint(x: x + w, y: yBot))
            p.addLine(to: CGPoint(x: x + 2 * w, y: yBot))
        }
        context.stroke(p, with: .color(c.state ? CBTheme.high : CBTheme.muted), lineWidth: 1.8)
        drawText(&context, String(format: "%.2gHz", c.clockHz), at: CGPoint(x: r.maxX - 20, y: r.midY - 7), size: 9, color: CBTheme.highAlt)
        drawText(&context, c.state ? "1" : "0", at: CGPoint(x: r.maxX - 20, y: r.midY + 8), size: 12, color: c.state ? CBTheme.high : CBTheme.muted, weight: .heavy)
    }

    private func drawLED(_ context: inout GraphicsContext, _ c: LogicComponent, _ r: CGRect) {
        let center = CGPoint(x: r.midX + 4, y: r.midY)
        let col = c.ledColor.color
        if c.lit {
            let glow = CGRect(x: center.x - 24, y: center.y - 24, width: 48, height: 48)
            context.fill(Path(ellipseIn: glow), with: .radialGradient(Gradient(colors: [col.opacity(0.55), col.opacity(0)]), center: center, startRadius: 4, endRadius: 24))
        }
        let bulb = CGRect(x: center.x - 13, y: center.y - 13, width: 26, height: 26)
        context.fill(Path(ellipseIn: bulb), with: .color(c.lit ? col : col.opacity(0.18)))
        context.stroke(Path(ellipseIn: bulb), with: .color(c.lit ? Color.white.opacity(0.8) : CBTheme.panelEdge), lineWidth: 1.5)
    }

    static let segments: [Int: Set<Character>] = [
        0x0: ["a", "b", "c", "d", "e", "f"],
        0x1: ["b", "c"],
        0x2: ["a", "b", "g", "e", "d"],
        0x3: ["a", "b", "g", "c", "d"],
        0x4: ["f", "g", "b", "c"],
        0x5: ["a", "f", "g", "c", "d"],
        0x6: ["a", "f", "g", "e", "c", "d"],
        0x7: ["a", "b", "c"],
        0x8: ["a", "b", "c", "d", "e", "f", "g"],
        0x9: ["a", "b", "c", "d", "f", "g"],
        0xA: ["a", "b", "c", "e", "f", "g"],
        0xB: ["c", "d", "e", "f", "g"],
        0xC: ["a", "d", "e", "f"],
        0xD: ["b", "c", "d", "e", "g"],
        0xE: ["a", "d", "e", "f", "g"],
        0xF: ["a", "e", "f", "g"]
    ]

    private func drawSevenSegment(_ context: inout GraphicsContext, _ c: LogicComponent, _ r: CGRect) {
        let value = c.displayValue & 0xF
        let on = CircuitCanvasView.segments[value] ?? []
        let w: CGFloat = 34
        let h: CGFloat = 66
        let t: CGFloat = 6
        let left = r.midX - w / 2 + 6
        let top = r.midY - h / 2
        func hseg(_ y: CGFloat) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: left + t * 0.6, y: y))
            p.addLine(to: CGPoint(x: left + w - t * 0.6, y: y))
            return p
        }
        func vseg(_ x: CGFloat, _ y0: CGFloat, _ y1: CGFloat) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: x, y: y0 + t * 0.6))
            p.addLine(to: CGPoint(x: x, y: y1 - t * 0.6))
            return p
        }
        let paths: [(Character, Path)] = [
            ("a", hseg(top)),
            ("g", hseg(top + h / 2)),
            ("d", hseg(top + h)),
            ("f", vseg(left, top, top + h / 2)),
            ("b", vseg(left + w, top, top + h / 2)),
            ("e", vseg(left, top + h / 2, top + h)),
            ("c", vseg(left + w, top + h / 2, top + h))
        ]
        let litColor = Color(red: 1.0, green: 0.28, blue: 0.22)
        for (name, path) in paths {
            let lit = on.contains(name)
            if lit {
                context.stroke(path, with: .color(litColor.opacity(0.35)), style: StrokeStyle(lineWidth: t + 5, lineCap: .round))
            }
            context.stroke(path, with: .color(lit ? litColor : Color(red: 0.22, green: 0.12, blue: 0.12)), style: StrokeStyle(lineWidth: t, lineCap: .round))
        }
        let hex = String(value, radix: 16).uppercased()
        drawText(&context, hex, at: CGPoint(x: r.minX + 12, y: r.maxY - 12), size: 11, color: CBTheme.muted, weight: .bold)
    }
}

extension LogicEngine {
    /// Toggles one CLOCK component manually (tap on the clock body).
    func singleStepClockOnly(_ id: UUID) {
        guard let i = index(of: id), components[i].kind == .clock else { return }
        components[i].state.toggle()
        settle()
    }
}
