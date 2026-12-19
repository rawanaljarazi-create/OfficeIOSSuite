import SwiftUI

struct FluidContentView: View {
    @StateObject private var solver = FluidSolver()
    @State private var lastDrag: CGPoint?
    private let timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                GeometryReader { geo in
                    Canvas { ctx, size in
                        let _ = solver.frameTick
                        let cw = size.width / CGFloat(solver.cols)
                        let ch = size.height / CGFloat(solver.rows)

                        for y in 0..<solver.rows {
                            for x in 0..<solver.cols {
                                let i = solver.idx(x, y)
                                let rect = CGRect(x: CGFloat(x) * cw, y: CGFloat(y) * ch, width: cw + 0.6, height: ch + 0.6)
                                if solver.solid[i] {
                                    ctx.fill(Path(rect), with: .color(Color(white: 0.32)))
                                    continue
                                }
                                switch solver.viewMode {
                                case .dye:
                                    let rv = Double(min(1, max(0, solver.r[i])))
                                    let gv = Double(min(1, max(0, solver.g[i])))
                                    let bv = Double(min(1, max(0, solver.b[i])))
                                    if rv + gv + bv > 0.02 {
                                        ctx.fill(Path(rect), with: .color(Color(red: rv, green: gv, blue: bv)))
                                    }
                                case .vorticity:
                                    let c = Double(solver.curl[i]) * 0.14
                                    if abs(c) > 0.03 {
                                        let color = c > 0
                                            ? Color(red: min(1, c), green: min(0.5, c * 0.4), blue: 0.15)
                                            : Color(red: 0.1, green: min(0.85, -c * 0.7), blue: min(1, -c))
                                        ctx.fill(Path(rect), with: .color(color))
                                    }
                                case .velocity:
                                    let spd = Double(sqrt(solver.u[i] * solver.u[i] + solver.v[i] * solver.v[i])) * 0.045
                                    if spd > 0.03 {
                                        let clamped = min(1.0, spd)
                                        ctx.fill(Path(rect), with: .color(Color(hue: 0.62 - clamped * 0.55, saturation: 0.9, brightness: 0.25 + clamped * 0.75)))
                                    }
                                }
                            }
                        }
                    }
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let loc = value.location
                                let prev = lastDrag ?? loc
                                let dx = loc.x - prev.x
                                let dy = loc.y - prev.y
                                lastDrag = loc
                                solver.interact(
                                    normX: loc.x / max(1, geo.size.width),
                                    normY: loc.y / max(1, geo.size.height),
                                    deltaX: dx,
                                    deltaY: dy
                                )
                            }
                            .onEnded { _ in lastDrag = nil }
                    )
                }

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Picker("Tool", selection: $solver.tool) {
                            ForEach(FluidTool.allCases) { t in Text(t.rawValue).tag(t) }
                        }
                        .pickerStyle(.segmented)

                        Picker("View", selection: $solver.viewMode) {
                            ForEach(FluidViewMode.allCases) { m in Text(m.rawValue).tag(m) }
                        }
                        .pickerStyle(.segmented)
                    }

                    HStack(spacing: 8) {
                        ForEach(FluidPreset.allCases) { p in
                            Button(p.rawValue) { solver.applyPreset(p) }
                                .buttonStyle(.bordered)
                                .tint(solver.preset == p ? .cyan : .gray)
                                .font(.caption)
                        }
                    }

                    HStack(spacing: 12) {
                        Button(solver.isPaused ? "Play" : "Pause") { solver.isPaused.toggle() }
                            .buttonStyle(.borderedProminent)
                            .tint(solver.isPaused ? .green : .cyan)
                            .font(.caption)

                        Toggle("Emitter", isOn: $solver.emitterOn)
                            .labelsHidden()
                        Text("Jet").font(.caption2).foregroundStyle(.secondary)

                        Text("Curl").font(.caption2).foregroundStyle(.secondary)
                        Slider(value: $solver.vorticityStrength, in: 0...30)
                    }
                }
                .padding(10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .navigationTitle("FluidFlow")
            .navigationBarTitleDisplayMode(.inline)
            .onReceive(timer) { _ in solver.step() }
        }
    }
}
