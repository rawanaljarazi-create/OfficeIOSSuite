import SwiftUI

struct PathBenchView: View {
    @StateObject private var engine = PathEngine()
    @State private var selectedTool: BrushTool = .wall

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                // Algorithm picker & action buttons
                HStack(spacing: 8) {
                    Picker("Algorithm", selection: $engine.algorithm) {
                        ForEach(PathAlgorithm.allCases) { algo in
                            Text(algo.rawValue).tag(algo)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.horizontal)

                HStack(spacing: 8) {
                    Button {
                        if engine.isRunning { engine.resetSearch() }
                        else { engine.startSearch() }
                    } label: {
                        Label(engine.isRunning ? "Stop" : "Run", systemImage: engine.isRunning ? "stop.fill" : "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(engine.isRunning ? .red : .mint)

                    Menu("Generate") {
                        Button("Recursive Maze") { engine.generateRecursiveMaze() }
                        Button("Weighted Terrain") { engine.generateWeightedField() }
                        Button("Clear Board") { engine.clearBoard() }
                    }
                    .buttonStyle(.bordered)

                    Toggle("Diag", isOn: $engine.allowDiagonal)
                        .toggleStyle(.button)
                        .font(.caption)
                }
                .padding(.horizontal)

                // Interactive Canvas Grid
                GeometryReader { geo in
                    let cellW = geo.size.width / CGFloat(engine.cols)
                    let cellH = geo.size.height / CGFloat(engine.rows)
                    let pathSet = Set(engine.path)

                    Canvas { ctx, size in
                        for r in 0..<engine.rows {
                            for c in 0..<engine.cols {
                                let pt = GridPoint(r: r, c: c)
                                let rect = CGRect(
                                    x: CGFloat(c) * cellW + 0.5,
                                    y: CGFloat(r) * cellH + 0.5,
                                    width: max(1, cellW - 1),
                                    height: max(1, cellH - 1)
                                )
                                let color: Color
                                if pt == engine.start { color = .green }
                                else if pt == engine.goal { color = .pink }
                                else if pathSet.contains(pt) { color = .yellow }
                                else if engine.frontier.contains(pt) { color = .cyan }
                                else if engine.visited.contains(pt) { color = Color.blue.opacity(0.45) }
                                else {
                                    switch engine.grid[r][c] {
                                    case .empty: color = Color.white.opacity(0.06)
                                    case .wall: color = Color.white.opacity(0.75)
                                    case .mud: color = Color.brown.opacity(0.65)
                                    case .water: color = Color.teal.opacity(0.55)
                                    }
                                }
                                ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
                            }
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                let c = Int(v.location.x / cellW)
                                let r = Int(v.location.y / cellH)
                                engine.applyTool(selectedTool, r: r, c: c)
                            }
                    )
                }
                .aspectRatio(CGFloat(engine.cols) / CGFloat(engine.rows), contentMode: .fit)
                .padding(.horizontal)

                // Brush tools
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(BrushTool.allCases) { tool in
                            Button(tool.label) { selectedTool = tool }
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(
                                    selectedTool == tool ? Color.mint : Color.white.opacity(0.1),
                                    in: Capsule()
                                )
                                .foregroundStyle(selectedTool == tool ? .black : .primary)
                        }
                    }
                    .padding(.horizontal)
                }

                // Telemetry status bar
                Text(engine.statusText)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 8)
            }
            .navigationTitle("PathBench")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
