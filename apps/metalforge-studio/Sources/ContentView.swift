import SwiftUI
import MetalKit

struct MetalCanvasView: UIViewRepresentable {
    @ObservedObject var engine: MetalEngine

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: engine.device)
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 120
        view.delegate = engine
        view.enableSetNeedsDisplay = false
        view.isPaused = false
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {}
}

struct ContentView: View {
    @StateObject private var engine = MetalEngine()
    @State private var selectedPreset = ShaderPresets.all[0]
    @State private var sourceCode = ShaderPresets.all[0].source
    @State private var tab = 0
    @State private var benchResult: BenchmarkResult? = nil
    @State private var saveNotice: String? = nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                MetalCanvasView(engine: engine)
                    .frame(height: 290)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                let w = max(UIScreen.main.bounds.width, 1)
                                engine.touch = SIMD2<Float>(
                                    Float(min(max(v.location.x / w, 0), 1)),
                                    Float(min(max(v.location.y / 290.0, 0), 1))
                                )
                            }
                    )
                    .overlay(alignment: .topTrailing) {
                        Text("\(engine.fps) FPS · \(engine.device.name)")
                            .font(.caption.monospaced())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(8)
                    }

                Picker("Mode", selection: $tab) {
                    Text("Presets").tag(0)
                    Text("MSL Editor").tag(1)
                    Text("GPU Bench").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(12)

                if tab == 0 {
                    List {
                        Section("Shaders") {
                            ForEach(ShaderPresets.all) { p in
                                Button {
                                    selectedPreset = p
                                    sourceCode = p.source
                                    engine.compile(source: p.source)
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading) {
                                            Text(p.name).font(.headline)
                                            Text(p.summary).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if p.id == selectedPreset.id {
                                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Section("Uniform Sliders") {
                            sliderRow("Param X", value: Binding(get: { engine.params.x }, set: { engine.params.x = $0 }))
                            sliderRow("Param Y", value: Binding(get: { engine.params.y }, set: { engine.params.y = $0 }))
                            sliderRow("Param Z", value: Binding(get: { engine.params.z }, set: { engine.params.z = $0 }))
                        }
                    }
                } else if tab == 1 {
                    VStack(spacing: 8) {
                        if let err = engine.compileError {
                            Text(err)
                                .font(.caption.monospaced())
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12)
                        }
                        TextEditor(text: $sourceCode)
                            .font(.system(size: 12, design: .monospaced))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .padding(.horizontal, 8)
                        HStack {
                            Button("Compile Live") {
                                engine.compile(source: sourceCode)
                            }
                            .buttonStyle(.borderedProminent)
                            Button("Save .metal") {
                                saveShaderToFiles()
                            }
                            .buttonStyle(.bordered)
                            if let note = saveNotice {
                                Text(note).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.bottom, 10)
                    }
                } else {
                    VStack(spacing: 14) {
                        Button("Run FP32 FMA Compute Benchmark") {
                            benchResult = engine.runComputeBenchmark()
                        }
                        .buttonStyle(.borderedProminent)
                        if let r = benchResult {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("GPU: \(r.deviceName)").font(.headline)
                                Text(String(format: "Throughput: %.1f GFLOPS", r.gflops))
                                Text(String(format: "Dispatch time: %.2f ms", r.elapsedMs))
                                Text("Max threads/group: \(r.maxThreadsPerGroup)")
                                Text("Recommended working set: \(r.recommendedMaxWorkingSetMB) MB")
                            }
                            .font(.subheadline.monospaced())
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                            .padding(.horizontal)
                        }
                        Spacer()
                    }
                    .padding(.top, 12)
                }
            }
            .navigationTitle("MetalForge")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { engine.compile(source: sourceCode) }
        }
    }

    private func sliderRow(_ title: String, value: Binding<Float>) -> some View {
        HStack {
            Text(title).font(.caption.monospaced()).frame(width: 68, alignment: .leading)
            Slider(value: value, in: 0...1)
        }
    }

    private func saveShaderToFiles() {
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = dir.appendingPathComponent("\(selectedPreset.id)-\(Int(Date().timeIntervalSince1970)).metal")
        do {
            try sourceCode.write(to: url, atomically: true, encoding: .utf8)
            saveNotice = "Saved to Files: \(url.lastPathComponent)"
        } catch {
            saveNotice = "Save failed: \(error.localizedDescription)"
        }
    }
}
