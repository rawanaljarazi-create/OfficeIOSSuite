import Foundation
import Metal
import MetalKit
import simd

struct ShaderUniforms {
    var resolution: SIMD2<Float>
    var touch: SIMD2<Float>
    var time: Float
    var paramA: Float
    var paramB: Float
    var touchActive: Float
}

final class ShaderRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private var pipelineState: MTLRenderPipelineState?
    private var startTime = CACurrentMediaTime()
    private var lastFrameTime = CACurrentMediaTime()
    private var frameCount = 0

    var paramA: Float = 0.45
    var paramB: Float = 0.50
    var touchPos = SIMD2<Float>(0.5, 0.5)
    var touchActive: Float = 0.0
    var paused: Bool = false
    private var frozenTime: Float = 0.0

    var onFPS: ((Double) -> Void)?

    init?(device: MTLDevice) {
        self.device = device
        guard let queue = device.makeCommandQueue() else { return nil }
        self.commandQueue = queue
        super.init()
    }

    func compile(source: String, pixelFormat: MTLPixelFormat) -> Result<String, Error> {
        do {
            let options = MTLCompileOptions()
            options.fastMathEnabled = true
            let library = try device.makeLibrary(source: source, options: options)
            guard let vert = library.makeFunction(name: "vertex_main"),
                  let frag = library.makeFunction(name: "fragment_main") else {
                let err = NSError(
                    domain: "MetalForge",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Shader must define vertex_main and fragment_main."]
                )
                return .failure(err)
            }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vert
            desc.fragmentFunction = frag
            desc.colorAttachments[0].pixelFormat = pixelFormat
            self.pipelineState = try device.makeRenderPipelineState(descriptor: desc)
            return .success("Compiled on \(device.name)")
        } catch {
            return .failure(error)
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let pipeline = pipelineState,
              let drawable = view.currentDrawable,
              let passDesc = view.currentRenderPassDescriptor,
              let cmdBuf = commandQueue.makeCommandBuffer(),
              let encoder = cmdBuf.makeRenderCommandEncoder(descriptor: passDesc) else {
            return
        }

        let now = CACurrentMediaTime()
        if !paused {
            frozenTime = Float(now - startTime)
        }
        frameCount += 1
        if now - lastFrameTime >= 0.5 {
            let fps = Double(frameCount) / (now - lastFrameTime)
            frameCount = 0
            lastFrameTime = now
            DispatchQueue.main.async { [weak self] in
                self?.onFPS?(fps)
            }
        }

        var uniforms = ShaderUniforms(
            resolution: SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height)),
            touch: touchPos,
            time: frozenTime,
            paramA: paramA,
            paramB: paramB,
            touchActive: touchActive
        )

        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ShaderUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        cmdBuf.present(drawable)
        cmdBuf.commit()
    }
}
