import SwiftUI

struct ContentView: View {
    @State private var items: [OpticalItem] = OpticsPresets.newtonPrism()
    @State private var selectedID: UUID?
    @State private var maxBounces: Double = 10

    private var selectedIndex: Int? {
        items.firstIndex { $0.id == selectedID }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                GeometryReader { geo in
                    let size = geo.size
                    let rays = OpticsSolver.traceAll(items: items, in: size, maxBounces: Int(maxBounces))

                    ZStack {
                        Color(red: 0.04, green: 0.05, blue: 0.09)

                        Canvas { ctx, sz in
                            // Subtle grid
                            var gridPath = Path()
                            let step: CGFloat = 32
                            var x: CGFloat = step
                            while x < sz.width {
                                gridPath.move(to: CGPoint(x: x, y: 0))
                                gridPath.addLine(to: CGPoint(x: x, y: sz.height))
                                x += step
                            }
                            var y: CGFloat = step
                            while y < sz.height {
                                gridPath.move(to: CGPoint(x: 0, y: y))
                                gridPath.addLine(to: CGPoint(x: sz.width, y: y))
                                y += step
                            }
                            ctx.stroke(gridPath, with: .color(.white.opacity(0.05)), lineWidth: 1)

                            // Light rays with additive glow
                            ctx.blendMode = .plusLighter
                            for seg in rays {
                                var p = Path()
                                p.move(to: seg.start)
                                p.addLine(to: seg.end)
                                ctx.stroke(p, with: .color(seg.color.opacity(seg.opacity * 0.25)), lineWidth: 8)
                                ctx.stroke(p, with: .color(seg.color.opacity(seg.opacity)), lineWidth: 2.2)
                            }
                            ctx.blendMode = .normal

                            // Optical objects
                            for item in items {
                                let isSel = item.id == selectedID
                                switch item.kind {
                                case .prism:
                                    let verts = OpticsSolver.prismVertices(for: item, in: sz)
                                    var tri = Path()
                                    tri.addLines(verts)
                                    tri.closeSubpath()
                                    ctx.fill(tri, with: .color(Color.cyan.opacity(0.14)))
                                    ctx.stroke(tri, with: .color(isSel ? .yellow : Color.cyan.opacity(0.85)), lineWidth: isSel ? 2.5 : 1.5)
                                case .mirror:
                                    let (a, b) = OpticsSolver.segmentEndpoints(for: item, in: sz)
                                    var line = Path()
                                    line.move(to: a)
                                    line.addLine(to: b)
                                    ctx.stroke(line, with: .color(isSel ? .yellow : .white), lineWidth: isSel ? 5 : 4)
                                case .blocker:
                                    let (a, b) = OpticsSolver.segmentEndpoints(for: item, in: sz)
                                    var line = Path()
                                    line.move(to: a)
                                    line.addLine(to: b)
                                    ctx.stroke(line, with: .color(isSel ? .yellow : Color.gray), lineWidth: 6)
                                case .emitter:
                                    let c = CGPoint(x: item.position.x * sz.width, y: item.position.y * sz.height)
                                    let r: CGFloat = 13
                                    let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                                    ctx.fill(Path(ellipseIn: rect), with: .color(item.isWhiteLight ? .white : .cyan))
                                    ctx.stroke(Path(ellipseIn: rect), with: .color(isSel ? .yellow : .white.opacity(0.6)), lineWidth: isSel ? 3 : 1.5)
                                }
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(.white.opacity(0.15), lineWidth: 1)
                    )
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let loc = value.location
                                if selectedID == nil || value.translation == .zero {
                                    // Pick closest object within 44pt
                                    var bestID: UUID?
                                    var bestDist: CGFloat = 48
                                    for item in items {
                                        let p = CGPoint(x: item.position.x * size.width, y: item.position.y * size.height)
                                        let d = hypot(p.x - loc.x, p.y - loc.y)
                                        if d < bestDist {
                                            bestDist = d
                                            bestID = item.id
                                        }
                                    }
                                    selectedID = bestID
                                }
                                if let idx = selectedIndex {
                                    items[idx].position = CGPoint(
                                        x: max(0.05, min(0.95, loc.x / max(size.width, 1))),
                                        y: max(0.05, min(0.95, loc.y / max(size.height, 1)))
                                    )
                                }
                            }
                    )
                }

                // Selected object controls
                if let idx = selectedIndex {
                    VStack(spacing: 8) {
                        HStack {
                            Text("Selected: \(items[idx].kind.rawValue)")
                                .font(.caption.bold())
                            Spacer()
                            if items[idx].kind == .emitter {
                                Button(items[idx].isWhiteLight ? "White Spectrum" : "Cyan Laser") {
                                    items[idx].isWhiteLight.toggle()
                                }
                                .font(.caption)
                                .buttonStyle(.bordered)
                            }
                            Button("Delete", role: .destructive) {
                                items.remove(at: idx)
                                selectedID = nil
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)
                        }
                        HStack {
                            Text("Angle").font(.caption)
                            Slider(value: $items[idx].angle, in: -.pi ... .pi)
                        }
                    }
                    .padding(10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                } else {
                    Text("Drag any laser, prism, mirror, or wall to move and rotate it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Add items & scenes
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button("+ Prism") {
                            let item = OpticalItem(kind: .prism, position: CGPoint(x: 0.5, y: 0.5), angle: 0, size: 0.18)
                            items.append(item)
                            selectedID = item.id
                        }
                        Button("+ Mirror") {
                            let item = OpticalItem(kind: .mirror, position: CGPoint(x: 0.5, y: 0.5), angle: 0.7, size: 0.25)
                            items.append(item)
                            selectedID = item.id
                        }
                        Button("+ Laser") {
                            let item = OpticalItem(kind: .emitter, position: CGPoint(x: 0.18, y: 0.5), angle: 0, size: 0.06, isWhiteLight: true)
                            items.append(item)
                            selectedID = item.id
                        }
                        Button("+ Wall") {
                            let item = OpticalItem(kind: .blocker, position: CGPoint(x: 0.5, y: 0.5), angle: 0, size: 0.2)
                            items.append(item)
                            selectedID = item.id
                        }
                    }
                    .buttonStyle(.bordered)
                }

                HStack(spacing: 8) {
                    Button("Prism") { items = OpticsPresets.newtonPrism(); selectedID = nil }
                    Button("Maze") { items = OpticsPresets.mirrorMaze(); selectedID = nil }
                    Button("Double Prism") { items = OpticsPresets.doublePrism(); selectedID = nil }
                    Spacer()
                    Text("Bounces: \(Int(maxBounces))").font(.caption.monospacedDigit())
                    Stepper("", value: $maxBounces, in: 2...20, step: 2).labelsHidden()
                }
                .font(.caption)
                .buttonStyle(.bordered)
            }
            .padding()
            .navigationTitle("RayTrace2D")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }
}
