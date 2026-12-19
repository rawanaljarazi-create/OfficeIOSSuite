import SwiftUI
import MetalKit
import simd

struct MetalViewport: UIViewRepresentable {
    let source: String
    let compileTrigger: Int
    let paramA: Float
    let paramB: Float
    let paused: Bool
    let onStatus: (String, Bool) -> Void
    let onFPS: (Double) -> Void

    final class Coordinator {
        var renderer: ShaderRenderer?
        var lastTrigger: Int = -1
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MTKView {
        let view = InteractiveMTKView()
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 60
        view.enableSetNeedsDisplay = false
        view.isPaused = false

        if let device = MTLCreateSystemDefaultDevice(),
           let renderer = ShaderRenderer(device: device) {
            view.device = device
            view.delegate = renderer
            renderer.onFPS = onFPS
            view.onTouch = { pos, active in
                renderer.touchPos = pos
                renderer.touchActive = active ? 1.0 : 0.0
            }
            context.coordinator.renderer = renderer
        }
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        guard let renderer = context.coordinator.renderer else { return }
        renderer.paramA = paramA
        renderer.paramB = paramB
        renderer.paused = paused

        if context.coordinator.lastTrigger != compileTrigger {
            context.coordinator.lastTrigger = compileTrigger
            let res = renderer.compile(source: source, pixelFormat: uiView.colorPixelFormat)
            DispatchQueue.main.async {
                switch res {
                case .success(let msg):
                    onStatus(msg, false)
                case .failure(let err):
                    onStatus(err.localizedDescription, true)
                }
            }
        }
    }
}

final class InteractiveMTKView: MTKView {
    var onTouch: ((SIMD2<Float>, Bool) -> Void)?

    private func sendTouch(_ touches: Set<UITouch>, active: Bool) {
        guard let t = touches.first, bounds.width > 0, bounds.height > 0 else { return }
        let loc = t.location(in: self)
        let u = Float(max(0, min(1, loc.x / bounds.width)))
        let v = Float(max(0, min(1, 1.0 - loc.y / bounds.height)))
        onTouch?(SIMD2<Float>(u, v), active)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        sendTouch(touches, active: true)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        sendTouch(touches, active: true)
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        sendTouch(touches, active: false)
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        sendTouch(touches, active: false)
    }
}

struct ContentView: View {
    @State private var selectedPreset = ShaderPresets.all[0]
    @State private var source = ShaderPresets.all[0].source
    @State private var compileTrigger = 0
    @State private var paramA: Float = 0.45
    @State private var paramB: Float = 0.50
    @State private var paused = false
    @State private var showEditor = false
    @State private var statusText = "Compiling..."
    @State private var isError = false
    @State private var fps: Double = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                MetalViewport(
                    source: source,
                    compileTrigger: compileTrigger,
                    paramA: paramA,
                    paramB: paramB,
                    paused: paused,
                    onStatus: { text, err in
                        statusText = text
                        isError = err
                    },
                    onFPS: { value in fps = value }
                )
                .frame(height: showEditor ? 230 : 380)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(.secondary.opacity(0.25), lineWidth: 1)
                )

                HStack {
                    Text(statusText)
                        .font(.caption.monospaced())
                        .foregroundStyle(isError ? .red : .secondary)
                        .lineLimit(2)
                    Spacer()
                    Text(String(format: "%.0f FPS", fps))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(ShaderPresets.all) { preset in
                            Button(preset.name) {
                                selectedPreset = preset
                                source = preset.source
                                compileTrigger += 1
                            }
                            .buttonStyle(.bordered)
                            .tint(selectedPreset.id == preset.id ? .blue : .secondary)
                        }
                    }
                }

                VStack(spacing: 6) {
                    HStack {
                        Text("Param A").font(.caption)
                        Slider(value: $paramA, in: 0...1)
                    }
                    HStack {
                        Text("Param B").font(.caption)
                        Slider(value: $paramB, in: 0...1)
                    }
                }

                if showEditor {
                    TextEditor(text: $source)
                        .font(.system(size: 12, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(.secondary.opacity(0.3), lineWidth: 1)
                        )
                }

                Spacer(minLength: 0)
            }
            .padding()
            .navigationTitle("MetalForge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(paused ? "Play" : "Pause") { paused.toggle() }
                    Button(showEditor ? "Hide Code" : "Edit MSL") { showEditor.toggle() }
                    if showEditor {
                        Button("Compile") { compileTrigger += 1 }
                            .bold()
                    }
                }
            }
        }
    }
}
