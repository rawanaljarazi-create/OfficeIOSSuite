import SwiftUI
import Combine

// MARK: - App

@main
struct OrbitLabApp: App {
    @StateObject private var engine = OrbitEngine()

    var body: some Scene {
        WindowGroup {
            OrbitCanvasView()
                .environmentObject(engine)
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
        }
    }
}

// MARK: - Launch gesture state

struct LaunchDrag {
    var start: CGPoint
    var current: CGPoint
}

// MARK: - Main view

struct OrbitCanvasView: View {
    @EnvironmentObject var engine: OrbitEngine
    @State private var launch: LaunchDrag? = nil
    @State private var showPresets = false
    @State private var hudExpanded = true
    @State private var selectedBody: UUID? = nil

    var body: some View {
        GeometryReader { geo in
            ZStack {
                TimelineView(.animation) { timeline in
                    Canvas { context, size in
                        draw(context: &context, size: size)
                    }
                }
                // Physics tick driven by a display timer (never mutate state inside body).
                .background(OLTheme.background)
                .contentShape(Rectangle())
                .gesture(launchGesture(size: geo.size))
                .onTapGesture(count: 2) { location in
                    handleDoubleTap(location, size: geo.size)
                }

                VStack {
                    topTelemetry
                    Spacer()
                    bottomHUD
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .background(OLTheme.background.ignoresSafeArea())
        .onReceive(Self.ticker) { date in
            engine.advanceFrame(to: date)
        }
        .sheet(isPresented: $showPresets) {
            OrbitPresetSheet { p in
                engine.load(p)
                selectedBody = nil
                showPresets = false
            }
        }
    }

    private static let ticker = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    // MARK: Coordinate transforms

    private func pixelsPerUnit(_ size: CGSize) -> Double {
        Double(min(size.width, size.height)) / engine.viewSpan
    }

    private func toScreen(_ p: Vec2, _ size: CGSize) -> CGPoint {
        let s = pixelsPerUnit(size)
        return CGPoint(x: Double(size.width) / 2 + p.x * s, y: Double(size.height) / 2 - p.y * s)
    }

    private func toWorld(_ p: CGPoint, _ size: CGSize) -> Vec2 {
        let s = pixelsPerUnit(size)
        return Vec2(x: (Double(p.x) - Double(size.width) / 2) / s, y: -(Double(p.y) - Double(size.height) / 2) / s)
    }

    // MARK: Gestures

    private func launchGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let moved = hypot(value.translation.width, value.translation.height)
                if moved > 4 {
                    launch = LaunchDrag(start: value.startLocation, current: value.location)
                }
            }
            .onEnded { value in
                defer { launch = nil }
                let moved = hypot(value.translation.width, value.translation.height)
                if moved > 4 {
                    let origin = toWorld(value.startLocation, size)
                    let v = launchVelocity(value.startLocation, value.location, size)
                    engine.addBody(at: origin, velocity: v, preset: engine.massPreset)
                } else {
                    // Tap: select / inspect a body.
                    let w = toWorld(value.startLocation, size)
                    selectedBody = engine.bodyHit(at: w, tolerance: engine.viewSpan * 0.03)
                }
            }
    }

    /// Screen drag vector -> world velocity. Y flipped; scaled so a full-screen drag is a fast launch.
    private func launchVelocity(_ a: CGPoint, _ b: CGPoint, _ size: CGSize) -> Vec2 {
        let s = pixelsPerUnit(size)
        let speedScale = 0.35
        return Vec2(x: Double(b.x - a.x) / s * speedScale * velocityUnit,
                    y: -Double(b.y - a.y) / s * speedScale * velocityUnit)
    }

    /// Typical orbital speed scale for the current preset.
    private var velocityUnit: Double {
        engine.viewSpan < 10 ? 0.8 : 1.0
    }

    private func handleDoubleTap(_ location: CGPoint, size: CGSize) {
        let w = toWorld(location, size)
        if let id = engine.bodyHit(at: w, tolerance: engine.viewSpan * 0.03) {
            engine.removeBody(id)
            if selectedBody == id { selectedBody = nil }
        }
    }

    // MARK: Drawing

    private func draw(context: inout GraphicsContext, size: CGSize) {
        drawStarfield(&context, size: size)
        let s = pixelsPerUnit(size)

        if engine.showTrails {
            for b in engine.bodies {
                drawTrail(&context, b, size: size)
            }
        }

        for f in engine.flashes {
            let t = f.age / 0.8
            let r = CGFloat((f.maxRadius * (0.3 + t)) * s)
            let c = toScreen(f.position, size)
            let rect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
            context.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(0.8 * (1 - t))), lineWidth: CGFloat(2.5 * (1 - t) + 0.5))
        }

        for b in engine.bodies {
            drawBody(&context, b, size: size, scale: s)
        }

        if engine.showVectors {
            for b in engine.bodies {
                drawVectors(&context, b, size: size, scale: s)
            }
        }

        if let l = launch {
            drawLaunch(&context, l, size: size)
        }
    }

    private func drawStarfield(_ context: inout GraphicsContext, size: CGSize) {
        // Deterministic starfield.
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func next() -> Double {
            seed ^= seed << 13
            seed ^= seed >> 7
            seed ^= seed << 17
            return Double(seed % 100000) / 100000.0
        }
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
            Gradient(colors: [Color(red: 0.05, green: 0.06, blue: 0.11), OLTheme.background]),
            center: CGPoint(x: size.width / 2, y: size.height / 2), startRadius: 0, endRadius: max(size.width, size.height) * 0.7))
        for _ in 0..<140 {
            let x = next() * Double(size.width)
            let y = next() * Double(size.height)
            let r = 0.4 + next() * 1.1
            let a = 0.25 + next() * 0.6
            let rect = CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)
            context.fill(Path(ellipseIn: rect), with: .color(Color.white.opacity(a)))
        }
    }

    private func drawTrail(_ context: inout GraphicsContext, _ b: OrbitBody, size: CGSize) {
        let pts = b.trail
        guard pts.count > 1 else { return }
        let n = pts.count
        let chunk = 6
        var i = 0
        while i < n - 1 {
            let end = min(i + chunk, n - 1)
            var path = Path()
            path.move(to: toScreen(Vec2(pts[i]), size))
            for k in (i + 1)...end {
                path.addLine(to: toScreen(Vec2(pts[k]), size))
            }
            let fade = Double(end) / Double(n)
            context.stroke(path, with: .color(b.color.color.opacity(0.08 + 0.6 * fade * fade)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
            i = end
        }
    }

    private func drawBody(_ context: inout GraphicsContext, _ b: OrbitBody, size: CGSize, scale s: Double) {
        let c = toScreen(b.position, size)
        let r = max(CGFloat(b.radius * s), b.isStar ? 4 : 2)
        let col = b.color.color
        if b.isStar {
            let glowR = r * 4.5
            let glow = CGRect(x: c.x - glowR, y: c.y - glowR, width: 2 * glowR, height: 2 * glowR)
            context.fill(Path(ellipseIn: glow), with: .radialGradient(
                Gradient(colors: [col.opacity(0.55), col.opacity(0.12), col.opacity(0)]),
                center: c, startRadius: r * 0.6, endRadius: glowR))
        } else {
            let glowR = r * 2.2
            let glow = CGRect(x: c.x - glowR, y: c.y - glowR, width: 2 * glowR, height: 2 * glowR)
            context.fill(Path(ellipseIn: glow), with: .radialGradient(
                Gradient(colors: [col.opacity(0.35), col.opacity(0)]), center: c, startRadius: r * 0.5, endRadius: glowR))
        }
        let rect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
        context.fill(Path(ellipseIn: rect), with: .radialGradient(
            Gradient(colors: [Color.white.opacity(b.isStar ? 0.95 : 0.6), col]),
            center: CGPoint(x: c.x - r * 0.3, y: c.y - r * 0.3), startRadius: 0, endRadius: r * 1.4))
        if b.isLocked {
            let ring = rect.insetBy(dx: -3, dy: -3)
            context.stroke(Path(ellipseIn: ring), with: .color(Color.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        if selectedBody == b.id {
            let ring = rect.insetBy(dx: -7, dy: -7)
            context.stroke(Path(ellipseIn: ring), with: .color(OLTheme.accent), lineWidth: 1.5)
            let label = String(format: "%@  m=%.3g  v=%.3g", b.name, b.mass, b.velocity.length)
            let t = Text(label).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundColor(OLTheme.text)
            context.draw(t, at: CGPoint(x: c.x, y: c.y - r - 18), anchor: .center)
        }
    }

    private func drawVectors(_ context: inout GraphicsContext, _ b: OrbitBody, size: CGSize, scale s: Double) {
        let c = toScreen(b.position, size)
        // Velocity: screen length proportional to speed relative to view.
        let vScale = engine.viewSpan < 10 ? 0.6 : 1.2
        let vx = b.velocity.x * vScale * s
        let vy = -b.velocity.y * vScale * s
        arrow(&context, from: c, dx: vx, dy: vy, color: OLTheme.good.opacity(0.9))
        let acc = b.acceleration
        let aLen = acc.length
        if aLen > 0 {
            let px = aLen * s * (engine.viewSpan * 0.05) / max(referenceAccel, 1e-12)
            let ux = acc.x / aLen
            let uy = acc.y / aLen
            let len = min(px, 60)
            arrow(&context, from: c, dx: ux * len, dy: -uy * len, color: OLTheme.warm.opacity(0.9))
        }
    }

    private var referenceAccel: Double {
        var m = 0.0
        for b in engine.bodies { m = max(m, b.acceleration.length) }
        return m
    }

    private func arrow(_ context: inout GraphicsContext, from c: CGPoint, dx: Double, dy: Double, color: Color) {
        let len = (dx * dx + dy * dy).squareRoot()
        guard len > 1 else { return }
        let end = CGPoint(x: c.x + CGFloat(dx), y: c.y + CGFloat(dy))
        var p = Path()
        p.move(to: c)
        p.addLine(to: end)
        let ux = dx / len, uy = dy / len
        let head = min(8, len * 0.4)
        let left = CGPoint(x: end.x - CGFloat(ux * head - uy * head * 0.5), y: end.y - CGFloat(uy * head + ux * head * 0.5))
        let right = CGPoint(x: end.x - CGFloat(ux * head + uy * head * 0.5), y: end.y - CGFloat(uy * head - ux * head * 0.5))
        p.move(to: left)
        p.addLine(to: end)
        p.addLine(to: right)
        context.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
    }

    private func drawLaunch(_ context: inout GraphicsContext, _ l: LaunchDrag, size: CGSize) {
        let origin = toWorld(l.start, size)
        let v = launchVelocity(l.start, l.current, size)
        let predicted = engine.predictTrajectory(from: origin, velocity: v, mass: engine.massPreset.mass, steps: 80)
        if predicted.count > 1 {
            let n = predicted.count
            for i in 0..<(n - 1) {
                var seg = Path()
                seg.move(to: toScreen(Vec2(predicted[i]), size))
                seg.addLine(to: toScreen(Vec2(predicted[i + 1]), size))
                let fade = 1.0 - Double(i) / Double(n)
                if i % 2 == 0 {
                    context.stroke(seg, with: .color(OLTheme.accent.opacity(0.25 + 0.7 * fade)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
            }
            if let last = predicted.last {
                let e = toScreen(Vec2(last), size)
                context.stroke(Path(ellipseIn: CGRect(x: e.x - 4, y: e.y - 4, width: 8, height: 8)), with: .color(OLTheme.accent.opacity(0.6)), lineWidth: 1)
            }
        }
        // Launch vector arrow
        arrow(&context, from: l.start, dx: Double(l.current.x - l.start.x), dy: Double(l.current.y - l.start.y), color: Color.white.opacity(0.9))
        // Spawn marker
        let unit = engine.viewSpan / 420
        let mp = engine.massPreset
        let radius = (1.6 + 1.5 * log(1 + mp.mass) + (mp == .star ? 3 : 0)) * unit
        let r = max(CGFloat(radius * pixelsPerUnit(size)), 3)
        let rect = CGRect(x: l.start.x - r, y: l.start.y - r, width: 2 * r, height: 2 * r)
        context.fill(Path(ellipseIn: rect), with: .color(mp.color.color.opacity(0.85)))
        context.stroke(Path(ellipseIn: rect.insetBy(dx: -4, dy: -4)), with: .color(Color.white.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
        let speed = v.length
        let label = Text(String(format: "%@ · v=%.3g", mp.rawValue, speed))
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundColor(OLTheme.text)
        context.draw(label, at: CGPoint(x: l.start.x, y: l.start.y + r + 16), anchor: .center)
    }

    // MARK: HUD

    private var topTelemetry: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text("ORBITLAB")
                    .font(.system(size: 14, weight: .heavy, design: .monospaced))
                    .foregroundColor(OLTheme.text)
                Text(engine.preset.rawValue.uppercased())
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundColor(OLTheme.accent)
                telemetryRows
            }
            .padding(10)
            .background(glass)
            Spacer()
            if let id = selectedBody, let b = engine.bodies.first(where: { $0.id == id }) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(b.name).foregroundColor(b.color.color)
                    Text(String(format: "m %.3g", b.mass))
                    Text(String(format: "v %.3g", b.velocity.length))
                    Text("double-tap to remove")
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundColor(OLTheme.muted)
                }
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(OLTheme.text)
                .padding(8)
                .background(glass)
            }
        }
    }

    private var telemetryRows: some View {
        VStack(alignment: .leading, spacing: 2) {
            teleRow("BODIES", "\(engine.bodies.count)")
            teleRow("TIME", String(format: "%.2f", engine.simTime))
            teleRow("WARP", String(format: "%.2gx", engine.timeWarp))
            teleRow("KE", fmt(engine.kinetic))
            teleRow("PE", fmt(engine.potential))
            teleRow("E", fmt(engine.totalEnergy))
            teleRow("L", fmt(engine.angularMomentum))
            if engine.mergeCount > 0 {
                teleRow("MERGES", "\(engine.mergeCount)")
            }
        }
        .padding(.top, 3)
    }

    private func teleRow(_ k: String, _ v: String) -> some View {
        HStack(spacing: 8) {
            Text(k)
                .foregroundColor(OLTheme.muted)
                .frame(width: 52, alignment: .leading)
            Text(v)
                .foregroundColor(k == "E" ? OLTheme.warm : OLTheme.text)
                .monospacedDigit()
        }
        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
    }

    private func fmt(_ x: Double) -> String {
        if abs(x) >= 100000 || (abs(x) < 0.001 && x != 0) {
            return String(format: "%.3e", x)
        }
        return String(format: "%.3f", x)
    }

    private var glass: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(.ultraThinMaterial)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(OLTheme.edge, lineWidth: 1))
    }

    private var bottomHUD: some View {
        VStack(spacing: 8) {
            if hudExpanded {
                HStack(spacing: 10) {
                    Text("MASS")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(OLTheme.muted)
                    ForEach(MassPreset.allCases) { m in
                        Button {
                            engine.massPreset = m
                        } label: {
                            HStack(spacing: 4) {
                                Circle().fill(m.color.color).frame(width: 8, height: 8)
                                Text(m.rawValue)
                            }
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(engine.massPreset == m ? OLTheme.background : OLTheme.text)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(engine.massPreset == m ? OLTheme.accent : Color.white.opacity(0.06)))
                        }
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    Text("WARP")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(OLTheme.muted)
                    Slider(value: $engine.timeWarp, in: 0.1...8)
                        .accentColor(OLTheme.accent)
                    Text(String(format: "%.2gx", engine.timeWarp))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundColor(OLTheme.text)
                        .frame(width: 48, alignment: .trailing)
                }
                HStack(spacing: 8) {
                    toggleChip("Trails", isOn: $engine.showTrails)
                    toggleChip("Vectors", isOn: $engine.showVectors)
                    toggleChip("Mergers", isOn: $engine.mergersEnabled)
                    Spacer(minLength: 0)
                    Button {
                        engine.clearTrails()
                    } label: {
                        Text("Clear trails")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(OLTheme.muted)
                    }
                }
            }
            HStack(spacing: 10) {
                Button {
                    engine.toggleRunning()
                } label: {
                    Image(systemName: engine.isRunning ? "pause.fill" : "play.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(OLTheme.background)
                        .frame(width: 44, height: 34)
                        .background(RoundedRectangle(cornerRadius: 9).fill(engine.isRunning ? OLTheme.warm : OLTheme.good))
                }
                Button {
                    engine.reset()
                    selectedBody = nil
                } label: {
                    hudButtonLabel("Reset", icon: "arrow.counterclockwise")
                }
                Button {
                    showPresets = true
                } label: {
                    hudButtonLabel("Presets", icon: "sparkles")
                }
                Spacer()
                Text("drag to launch")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(OLTheme.muted)
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { hudExpanded.toggle() }
                } label: {
                    Image(systemName: hudExpanded ? "chevron.down" : "chevron.up")
                        .foregroundColor(OLTheme.text)
                        .frame(width: 34, height: 34)
                }
            }
        }
        .padding(10)
        .background(glass)
        .padding(.bottom, 6)
    }

    private func hudButtonLabel(_ title: String, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
            Text(title)
        }
        .font(.system(size: 12, weight: .semibold, design: .monospaced))
        .foregroundColor(OLTheme.text)
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.07)))
    }

    private func toggleChip(_ title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isOn.wrappedValue ? "checkmark.circle.fill" : "circle")
                Text(title)
            }
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundColor(isOn.wrappedValue ? OLTheme.good : OLTheme.muted)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.white.opacity(0.06)))
        }
    }
}

// MARK: - Preset sheet

struct OrbitPresetSheet: View {
    let onPick: (OrbitPreset) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                ForEach(OrbitPreset.allCases) { p in
                    Button {
                        onPick(p)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.rawValue)
                                .font(.system(size: 15, weight: .bold, design: .monospaced))
                                .foregroundColor(OLTheme.text)
                            Text(p.subtitle)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(OLTheme.muted)
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(OLTheme.panel)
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
