import SwiftUI

struct FluidLabView: View {
    @StateObject private var solver = FluidSolver()
    @State private var lastPoint: CGPoint?
    private let timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("FluidLab")
                        .font(.title2.bold())
                    Text("2D Navier-Stokes & Karman Vortex Sandbox")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(solver.isPaused ? "Resume" : "Pause") {
                    solver.isPaused.toggle()
                }
                .buttonStyle(.bordered)
                Button("Clear") {
                    solver.windTunnel = false
                    solver.clear(keepWalls: false)
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal)

            GeometryReader { geo in
                ZStack {
                    Color(red: 0.04, green: 0.05, blue: 0.09)
                    if let img = solver.frameImage {
                        Image(decorative: img, scale: 1.0)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: geo.size.width, height: geo.size.height)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let pt = value.location
                            let nx = Float(max(0, min(1, pt.x / max(1, geo.size.width))))
                            let ny = Float(max(0, min(1, pt.y / max(1, geo.size.height))))
                            var dx: Float = 0
                            var dy: Float = 0
                            if let prev = lastPoint {
                                dx = Float(pt.x - prev.x) * 1.4
                                dy = Float(pt.y - prev.y) * 1.4
                            }
                            lastPoint = pt
                            solver.handleTouch(nx: nx, ny: ny, dx: dx, dy: dy)
                        }
                        .onEnded { _ in
                            lastPoint = nil
                        }
                )
            }
            .padding(.horizontal)

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Picker("Brush", selection: $solver.brush) {
                        ForEach(FluidBrush.allCases) { b in
                            Text(b.rawValue).tag(b)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("Palette", selection: $solver.palette) {
                        ForEach(FluidPalette.allCases) { p in
                            Text(p.rawValue).tag(p)
                        }
                    }
                    .pickerStyle(.menu)
                }

                HStack(spacing: 10) {
                    Button("Twin Jets") { solver.loadTwinJets() }
                        .buttonStyle(.borderedProminent)
                    Button("Wind Tunnel") { solver.loadWindTunnel() }
                        .buttonStyle(.bordered)
                    Toggle("Tilt", isOn: $solver.tiltGravity)
                        .toggleStyle(.button)
                    Spacer()
                    Text(String(format: "Curl %.0f", solver.vorticity))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Slider(value: $solver.vorticity, in: 0...40)
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .padding(.top, 8)
        .onReceive(timer) { _ in
            solver.step()
        }
    }
}
