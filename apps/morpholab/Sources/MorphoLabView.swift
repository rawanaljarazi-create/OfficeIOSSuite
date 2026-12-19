import SwiftUI

struct MorphoLabView: View {
    @StateObject private var engine = MorphoEngine()
    private let timer = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("MorphoLab")
                        .font(.title2.bold())
                    Text("Gray-Scott Reaction-Diffusion & Automata")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("Gen \(engine.generation)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)

            Picker("Mode", selection: $engine.mode) {
                ForEach(MorphoMode.allCases) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                ZStack {
                    Color(red: 0.04, green: 0.05, blue: 0.08)
                    if let img = engine.frameImage {
                        Image(decorative: img, scale: 1.0)
                            .resizable()
                            .interpolation(engine.mode == .reactionDiffusion ? .high : .none)
                            .frame(width: side, height: side)
                    }
                }
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let xOff = (geo.size.width - side) / 2
                            let yOff = (geo.size.height - side) / 2
                            let nx = Float(max(0, min(1, (value.location.x - xOff) / max(1, side))))
                            let ny = Float(max(0, min(1, (value.location.y - yOff) / max(1, side))))
                            engine.paint(nx: nx, ny: ny)
                        }
                )
            }
            .padding(.horizontal)

            if engine.mode == .reactionDiffusion {
                VStack(spacing: 6) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(RDPreset.allCases) { preset in
                                Button(preset.rawValue) {
                                    engine.rdPreset = preset
                                }
                                .buttonStyle(.bordered)
                                .tint(engine.rdPreset == preset ? .cyan : .secondary)
                            }
                        }
                    }
                    HStack {
                        Text(String(format: "Feed %.4f", engine.feed))
                            .font(.caption.monospacedDigit())
                        Slider(value: $engine.feed, in: 0.015...0.085)
                    }
                    HStack {
                        Text(String(format: "Kill %.4f", engine.kill))
                            .font(.caption.monospacedDigit())
                        Slider(value: $engine.kill, in: 0.045...0.070)
                    }
                }
                .padding(.horizontal)
            }

            HStack(spacing: 10) {
                Button(engine.isPaused ? "Resume" : "Pause") {
                    engine.isPaused.toggle()
                }
                .buttonStyle(.borderedProminent)
                Button("Seed Preset") {
                    engine.resetCurrentMode()
                }
                .buttonStyle(.bordered)
                Button("Clear") {
                    engine.clear()
                }
                .buttonStyle(.bordered)
                Spacer()
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .padding(.top, 8)
        .onReceive(timer) { _ in
            engine.step()
        }
    }
}
