import Foundation
import MetalKit
import CoreMotion
import simd

struct ShaderUniforms {
    var time: Float
    var resolution: SIMD2<Float>
    var touch: SIMD2<Float>
    var accel: SIMD3<Float>
    var params: SIMD4<Float>
}

struct BenchmarkResult {
    let deviceName: String
    let gflops: Double
    let elapsedMs: Double
    let maxThreadsPerGroup: Int
    let recommendedMaxWorkingSetMB: Int
}

final class MetalEngine: NSObject, ObservableObject, MTKViewDelegate {
    let device: MTLDevice
    let commandQueue: MTLCommandQueue
    private var pipeline: MTLRenderPipelineState?
    private let motion = CMMotionManager()
    private var startTime = CACurrentMediaTime()
    private var frameCount = 0
    private var lastFPSCheck = CACurrentMediaTime()

    @Published var compileError: String? = nil
    @Published var fps: Int = 0
    @Published var params: SIMD4<Float> = SIMD4<Float>(0.45, 0.5, 0.35, 0.5)
    var touch: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    private var accel: SIMD3<Float> = SIMD3<Float>(0, 0, 0)

    override init() {
        guard let dev = MTLCreateSystemDefaultDevice(),
              let q = dev.makeCommandQueue() else {
            fatalError("Metal is unavailable on this device.")
        }
        self.device = dev
        self.commandQueue = q
        super.init()
        if motion.isAccelerometerAvailable {
            motion.accelerometerUpdateInterval = 1.0 / 30.0
            motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
                guard let a = data?.acceleration else { return }
                self?.accel = SIMD3<Float>(Float(a.x), Float(a.y), Float(a.z))
            }
        }
    }

    func compile(source: String, pixelFormat: MTLPixelFormat = .bgra8Unorm) {
        do {
            let lib = try device.makeLibrary(source: source, options: nil)
            guard let vs = lib.makeFunction(name: "fullscreen_vs"),
                  let fs = lib.makeFunction(name: "main_fs") else {
                compileError = "Missing fullscreen_vs or main_fs entry point."
                return
            }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vs
            desc.fragmentFunction = fs
            desc.colorAttachments[0].pixelFormat = pixelFormat
            pipeline = try device.makeRenderPipelineState(descriptor: desc)
            compileError = nil
        } catch {
            compileError = error.localizedDescription
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let pipe = pipeline,
              let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let cb = commandQueue.makeCommandBuffer(),
              let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return }

        var u = ShaderUniforms(
            time: Float(CACurrentMediaTime() - startTime),
            resolution: SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height)),
            touch: touch,
            accel: accel,
            params: params
        )
        enc.setRenderPipelineState(pipe)
        enc.setFragmentBytes(&u, length: MemoryLayout<ShaderUniforms>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cb.present(drawable)
        cb.commit()

        frameCount += 1
        let now = CACurrentMediaTime()
        if now - lastFPSCheck >= 0.5 {
            let measured = Int(Double(frameCount) / (now - lastFPSCheck))
            frameCount = 0
            lastFPSCheck = now
            DispatchQueue.main.async { self.fps = measured }
        }
    }

    func runComputeBenchmark() -> BenchmarkResult? {
        let kernelSrc = """
        #include <metal_stdlib>
        using namespace metal;
        kernel void fma_bench(device float4* out [[buffer(0)]], uint gid [[thread_position_in_grid]]) {
            float4 a = float4(1.0001f, 0.9999f, 1.0002f, 0.9998f);
            float4 b = float4(0.9997f, 1.0003f, 0.9996f, 1.0004f);
            float4 acc = float4(float(gid & 255) * 0.001f);
            for (int i = 0; i < 2048; i++) {
                acc = fma(acc, a, b);
                acc = fma(acc, b, a);
            }
            out[gid] = acc;
        }
        """
        guard let lib = try? device.makeLibrary(source: kernelSrc, options: nil),
              let fn = lib.makeFunction(name: "fma_bench"),
              let cps = try? device.makeComputePipelineState(function: fn) else { return nil }

        let count = 262_144
        guard let buf = device.makeBuffer(length: count * MemoryLayout<SIMD4<Float>>.stride, options: .storageModePrivate),
              let cb = commandQueue.makeCommandBuffer(),
              let enc = cb.makeComputeCommandEncoder() else { return nil }

        let t0 = CACurrentMediaTime()
        enc.setComputePipelineState(cps)
        enc.setBuffer(buf, offset: 0, index: 0)
        let tg = MTLSize(width: cps.threadExecutionWidth * 4, height: 1, depth: 1)
        let grid = MTLSize(width: count, height: 1, depth: 1)
        enc.dispatchThreads(grid, threadsPerThreadgroup: tg)
        enc.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        let elapsed = max(CACurrentMediaTime() - t0, 1e-6)
        // 2048 iterations * 2 fma * 2 flops * 4 lanes = 32,768 FLOPs per thread
        let totalFlops = Double(count) * 32_768.0
        let gflops = (totalFlops / elapsed) / 1e9
        return BenchmarkResult(
            deviceName: device.name,
            gflops: gflops,
            elapsedMs: elapsed * 1000.0,
            maxThreadsPerGroup: cps.maxTotalThreadsPerThreadgroup,
            recommendedMaxWorkingSetMB: Int(device.recommendedMaxWorkingSetSize / (1024 * 1024))
        )
    }
}
