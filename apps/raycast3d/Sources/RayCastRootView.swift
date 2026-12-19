import SwiftUI

struct RayCastRootView: View {
    @StateObject private var engine = RayCastEngine()
    @State private var mode = 0 // 0 = Play 3D, 1 = Map Editor
    @State private var brushMaterial = 2
    @State private var lastTick = Date()

    var collectedCount: Int { engine.orbs.filter { $0.collected }.count }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                HStack {
                    Picker("Mode", selection: $mode) {
                        Text("3D Explore").tag(0)
                        Text("Map Editor").tag(1)
                    }
                    .pickerStyle(.segmented)

                    Menu("Maps") {
                        ForEach(LevelPresets.all) { p in
                            Button(p.name) { engine.load(p) }
                        }
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal)

                if mode == 0 {
                    play3DView
                } else {
                    mapEditorView
                }
            }
            .navigationTitle("RayCast3D")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var play3DView: some View {
        VStack(spacing: 12) {
            TimelineView(.animation) { timeline in
                Canvas { ctx, size in
                    render3D(ctx: &ctx, size: size)
                }
                .onChange(of: timeline.date) { now in
                    let dt = now.timeIntervalSince(lastTick)
                    lastTick = now
                    engine.update(dt: dt)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 340)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .gesture(
                DragGesture()
                    .onChanged { v in
                        engine.turnRate = Double(v.velocity.width) * 0.002
                    }
                    .onEnded { _ in engine.turnRate = 0 }
            )
            .overlay(alignment: .topLeading) {
                Text("ORBS \(collectedCount)/\(engine.orbs.count)")
                    .font(.caption.bold().monospaced())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(10)
            }
            .padding(.horizontal)

            // Touch D-Pad + Turn Controls
            HStack(spacing: 24) {
                VStack(spacing: 6) {
                    holdButton(icon: "arrow.up") { engine.moveForward = $0 ? 1 : 0 }
                    HStack(spacing: 6) {
                        holdButton(icon: "arrow.left") { engine.strafe = $0 ? -1 : 0 }
                        holdButton(icon: "arrow.down") { engine.moveForward = $0 ? -1 : 0 }
                        holdButton(icon: "arrow.right") { engine.strafe = $0 ? 1 : 0 }
                    }
                }
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        holdButton(icon: "rotate.left") { engine.turnRate = $0 ? -1 : 0 }
                        holdButton(icon: "rotate.right") { engine.turnRate = $0 ? 1 : 0 }
                    }
                    Toggle("Minimap", isOn: $engine.showMinimap)
                        .font(.caption)
                        .frame(width: 110)
                }
            }
            .padding(.bottom, 12)
        }
    }

    private func holdButton(icon: String, onHold: @escaping (Bool) -> Void) -> some View {
        Image(systemName: icon)
            .font(.title3.bold())
            .frame(width: 54, height: 48)
            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in onHold(true) }
                    .onEnded { _ in onHold(false) }
            )
    }

    private var mapEditorView: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                materialChip(0, "Empty", .black)
                materialChip(1, "Brick", .red)
                materialChip(2, "Cyber", .cyan)
                materialChip(3, "Stone", .gray)
                materialChip(4, "Neon", .purple)
            }
            .padding(.horizontal)

            let cols = Array(repeating: GridItem(.flexible(), spacing: 2), count: 16)
            LazyVGrid(columns: cols, spacing: 2) {
                ForEach(0..<256, id: \.self) { i in
                    let r = i / 16
                    let c = i % 16
                    let val = engine.grid[r][c]
                    let isBorder = r == 0 || r == 15 || c == 0 || c == 15
                    Rectangle()
                        .fill(tileColor(val))
                        .aspectRatio(1, contentMode: .fit)
                        .cornerRadius(2)
                        .onTapGesture {
                            if !isBorder {
                                engine.grid[r][c] = brushMaterial
                            }
                        }
                }
            }
            .padding(.horizontal)

            Text("Tap any interior cell to paint walls, then switch back to 3D Explore.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    private func materialChip(_ id: Int, _ label: String, _ color: Color) -> some View {
        Button {
            brushMaterial = id
        } label: {
            Text(label)
                .font(.caption.bold())
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(brushMaterial == id ? color.opacity(0.85) : Color.white.opacity(0.1), in: Capsule())
                .foregroundStyle(brushMaterial == id ? .white : .secondary)
        }
        .buttonStyle(.plain)
    }

    private func tileColor(_ v: Int) -> Color {
        switch v {
        case 1: return .red.opacity(0.75)
        case 2: return .cyan.opacity(0.8)
        case 3: return .gray.opacity(0.75)
        case 4: return .purple.opacity(0.85)
        default: return Color.white.opacity(0.06)
        }
    }

    private func render3D(ctx: inout GraphicsContext, size: CGSize) {
        let w = size.width
        let h = size.height
        let halfH = h / 2

        // Sky & floor gradients
        ctx.fill(
            Path(CGRect(x: 0, y: 0, width: w, height: halfH)),
            with: .linearGradient(Gradient(colors: [Color(red: 0.04, green: 0.06, blue: 0.14), Color(red: 0.10, green: 0.13, blue: 0.24)]),
                                  startPoint: .zero, endPoint: CGPoint(x: 0, y: halfH))
        )
        ctx.fill(
            Path(CGRect(x: 0, y: halfH, width: w, height: halfH)),
            with: .linearGradient(Gradient(colors: [Color(red: 0.05, green: 0.06, blue: 0.09), Color(red: 0.14, green: 0.16, blue: 0.22)]),
                                  startPoint: CGPoint(x: 0, y: halfH), endPoint: CGPoint(x: 0, y: h))
        )

        let cols = 120
        let colW = w / CGFloat(cols)
        var zBuf = [Double](repeating: 100.0, count: cols)

        for i in 0..<cols {
            let camX = (2.0 * Double(i) / Double(cols)) - 1.0
            let rayAngle = engine.angle + atan(camX * tan(engine.fov / 2.0))
            let rayDX = cos(rayAngle)
            let rayDY = sin(rayAngle)

            var mapX = Int(floor(engine.playerX))
            var mapY = Int(floor(engine.playerY))
            let deltaX = abs(1.0 / (rayDX == 0 ? 1e-9 : rayDX))
            let deltaY = abs(1.0 / (rayDY == 0 ? 1e-9 : rayDY))

            var stepX = 0
            var stepY = 0
            var sideDistX = 0.0
            var sideDistY = 0.0

            if rayDX < 0 { stepX = -1; sideDistX = (engine.playerX - Double(mapX)) * deltaX }
            else { stepX = 1; sideDistX = (Double(mapX) + 1.0 - engine.playerX) * deltaX }

            if rayDY < 0 { stepY = -1; sideDistY = (engine.playerY - Double(mapY)) * deltaY }
            else { stepY = 1; sideDistY = (Double(mapY) + 1.0 - engine.playerY) * deltaY }

            var hit = 0
            var side = 0
            var steps = 0
            while hit == 0 && steps < 40 {
                steps += 1
                if sideDistX < sideDistY {
                    sideDistX += deltaX
                    mapX += stepX
                    side = 0
                } else {
                    sideDistY += deltaY
                    mapY += stepY
                    side = 1
                }
                if mapY >= 0 && mapY < 16 && mapX >= 0 && mapX < 16 {
                    hit = engine.grid[mapY][mapX]
                } else {
                    hit = 1
                }
            }

            let rawDist = (side == 0) ? (sideDistX - deltaX) : (sideDistY - deltaY)
            let perpDist = max(0.08, rawDist * cos(rayAngle - engine.angle))
            zBuf[i] = perpDist

            let wallX = (side == 0) ? (engine.playerY + rawDist * rayDY) : (engine.playerX + rawDist * rayDX)
            let texX = wallX - floor(wallX)
            let lineH = min(h * 2.0, h / perpDist)
            let top = halfH - lineH / 2
            let rect = CGRect(x: CGFloat(i) * colW, y: top, width: colW + 0.6, height: lineH)
            ctx.fill(Path(rect), with: .color(engine.wallColor(material: hit, side: side, dist: perpDist, texX: texX)))
        }

        // Draw collectible glowing orbs sorted back-to-front
        let visibleOrbs = engine.orbs.filter { !$0.collected }.sorted {
            let d1 = pow($0.x - engine.playerX, 2) + pow($0.y - engine.playerY, 2)
            let d2 = pow($1.x - engine.playerX, 2) + pow($1.y - engine.playerY, 2)
            return d1 > d2
        }
        for orb in visibleOrbs {
            let dx = orb.x - engine.playerX
            let dy = orb.y - engine.playerY
            let dist = sqrt(dx * dx + dy * dy)
            var relAngle = atan2(dy, dx) - engine.angle
            while relAngle > .pi { relAngle -= 2 * .pi }
            while relAngle < -.pi { relAngle += 2 * .pi }
            if abs(relAngle) < engine.fov * 0.75 && dist > 0.25 {
                let screenX = (0.5 + tan(relAngle) / (2.0 * tan(engine.fov / 2.0))) * w
                let colIdx = Int(screenX / colW)
                if colIdx >= 0 && colIdx < cols && dist < zBuf[colIdx] {
                    let r = min(44.0, (h * 0.22) / dist)
                    let orbRect = CGRect(x: screenX - r / 2, y: halfH - r / 2, width: r, height: r)
                    ctx.fill(Path(ellipseIn: orbRect), with: .color(.yellow))
                }
            }
        }

        // Minimap overlay
        if engine.showMinimap {
            let cell: CGFloat = 5.5
            let pad: CGFloat = 10
            let ox = w - cell * 16 - pad
            let oy = pad
            ctx.fill(Path(CGRect(x: ox - 3, y: oy - 3, width: cell * 16 + 6, height: cell * 16 + 6)),
                     with: .color(Color.black.opacity(0.65)))
            for r in 0..<16 {
                for c in 0..<16 {
                    if engine.grid[r][c] != 0 {
                        ctx.fill(Path(CGRect(x: ox + CGFloat(c) * cell, y: oy + CGFloat(r) * cell, width: cell - 0.5, height: cell - 0.5)),
                                 with: .color(tileColor(engine.grid[r][c])))
                    }
                }
            }
            let px = ox + CGFloat(engine.playerX) * cell
            let py = oy + CGFloat(engine.playerY) * cell
            ctx.fill(Path(ellipseIn: CGRect(x: px - 2.5, y: py - 2.5, width: 5, height: 5)), with: .color(.white))
            var dir = Path()
            dir.move(to: CGPoint(x: px, y: py))
            dir.addLine(to: CGPoint(x: px + CGFloat(cos(engine.angle)) * 10, y: py + CGFloat(sin(engine.angle)) * 10))
            ctx.stroke(dir, with: .color(.yellow), lineWidth: 1.5)
        }
    }
}
