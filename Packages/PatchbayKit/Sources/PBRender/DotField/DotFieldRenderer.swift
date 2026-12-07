import Dispatch
import Metal
import MetalKit
import QuartzCore

/// Simulates and draws a `DotField` each frame: one compute pass, one draw.
///
/// - One preallocated particle buffer, no per-frame allocation.
/// - At most one frame in flight, so the CPU can rewrite home positions
///   between frames without racing the GPU. If the GPU is still busy the
///   frame is skipped rather than blocking the main thread.
@MainActor
final class DotFieldRenderer: NSObject, @preconcurrency MTKViewDelegate {
    static let capacity = 16_384

    let model: DotField
    private let context: RenderContext
    private let simulate: any MTLComputePipelineState
    private let render: any MTLRenderPipelineState
    private let particles: any MTLBuffer
    private let inFlight = DispatchSemaphore(value: 1)

    private var activeCount = 0
    private var startTime: CFTimeInterval = 0
    private var lastFrame: CFTimeInterval = 0
    private var homesKey: HomesKey?

    private struct HomesKey: Equatable {
        var shape: DotShape
        var spacing: Double
        var side: Double
    }

    init(model: DotField, context: RenderContext, pixelFormat: MTLPixelFormat) throws {
        self.model = model
        self.context = context
        simulate = try context.computePipeline("dotfield_simulate")
        render = try context.pointPipeline(vertex: "dotfield_vertex", fragment: "dotfield_fragment", pixelFormat: pixelFormat)
        guard let buffer = context.device.makeBuffer(
            length: MemoryLayout<DotParticle>.stride * Self.capacity,
            options: .storageModeShared
        ) else { throw RenderError.bufferAllocation }
        particles = buffer
        super.init()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let viewSize = view.bounds.size
        guard viewSize.width > 0, viewSize.height > 0 else { return }
        guard inFlight.wait(timeout: .now()) == .success else { return }

        updateHomesIfNeeded(viewSize: viewSize)

        let now = CACurrentMediaTime()
        if startTime == 0 { startTime = now }
        let dt = lastFrame == 0 ? 1.0 / 60.0 : min(now - lastFrame, 1.0 / 30.0)
        lastFrame = now

        guard activeCount > 0,
              let commandBuffer = context.queue.makeCommandBuffer(),
              let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable
        else {
            inFlight.signal()
            return
        }

        var uniforms = makeUniforms(dt: Float(dt), time: Float(now - startTime), viewSize: viewSize, scale: Float(view.contentScaleFactor))
        var count = UInt32(activeCount)
        model.pendingBurst = 0

        if let compute = commandBuffer.makeComputeCommandEncoder() {
            compute.setComputePipelineState(simulate)
            compute.setBuffer(particles, offset: 0, index: 0)
            compute.setBytes(&uniforms, length: MemoryLayout<DotUniforms>.stride, index: 1)
            compute.setBytes(&count, length: MemoryLayout<UInt32>.stride, index: 2)
            let width = min(simulate.maxTotalThreadsPerThreadgroup, 256)
            compute.dispatchThreads(
                MTLSize(width: activeCount, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: width, height: 1, depth: 1)
            )
            compute.endEncoding()
        }

        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
            encoder.setRenderPipelineState(render)
            encoder.setVertexBuffer(particles, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<DotUniforms>.stride, index: 1)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<DotUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: activeCount)
            encoder.endEncoding()
        }

        let semaphore = inFlight
        commandBuffer.addCompletedHandler { _ in semaphore.signal() }
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func makeUniforms(dt: Float, time: Float, viewSize: CGSize, scale: Float) -> DotUniforms {
        var u = DotUniforms()
        let width = Float(viewSize.width)
        let height = Float(viewSize.height)
        let noise = Float(model.noise)

        u.timing = SIMD4(dt, time, Float(model.pointSize) * scale, scale)
        u.spring = SIMD4(model.stiffness, model.damping, 0, model.snapsToGrid ? Float(model.spacing) : 0)
        u.flow = SIMD4(Float(model.flowTarget.x) * width, Float(model.flowTarget.y) * height, width, height)
        u.color = model.color

        switch model.behavior {
        case .assemble:
            u.forces = SIMD4(1, noise * 0.12, 2.5, model.pendingBurst)
            u.extra = SIMD4(0, 0, 0, 0.012)
        case .dissolve:
            u.forces = SIMD4(0, noise + 0.15, 1.1, model.pendingBurst)
            u.extra = SIMD4(Float(min(viewSize.width, viewSize.height)) * 0.6, 70, -90, 0.01)
        case .flow:
            u.forces = SIMD4(0, noise * 0.25, 3.2, model.pendingBurst)
            u.spring.z = 1
            u.extra = SIMD4(0, 0, 0, 0.015)
        }
        return u
    }

    /// Re-samples the shape when it, the spacing or the view size changes,
    /// and hands each particle a new home. Extra particles fade out instead
    /// of popping; new ones spawn where existing dots are.
    private func updateHomesIfNeeded(viewSize: CGSize) {
        let side = Double(min(viewSize.width, viewSize.height)) * model.shapeScale
        let key = HomesKey(shape: model.shape, spacing: model.spacing, side: side.rounded())
        guard key != homesKey else { return }
        homesKey = key

        var homes = DotFieldShapes.points(for: model.shape, side: CGFloat(side), spacing: CGFloat(model.spacing))
        guard !homes.isEmpty else { return }
        homes.shuffle()
        homes = Array(homes.prefix(Self.capacity))

        let buffer = particles.contents().bindMemory(to: DotParticle.self, capacity: Self.capacity)
        let previousCount = activeCount
        let newCount = max(previousCount, homes.count)
        let halfWidth = Float(viewSize.width) / 2
        let halfHeight = Float(viewSize.height) / 2

        for i in 0..<newCount {
            let home = homes[i % homes.count]
            let visible: Float = i < homes.count ? 1 : 0
            if i < previousCount {
                buffer[i].home = home
                buffer[i].targetVisibility = visible
            } else {
                let spawn: SIMD2<Float>
                if previousCount > 0 {
                    spawn = buffer[Int.random(in: 0..<previousCount)].position
                } else {
                    spawn = SIMD2(Float.random(in: -halfWidth...halfWidth), Float.random(in: -halfHeight...halfHeight))
                }
                buffer[i] = DotParticle(
                    position: spawn,
                    velocity: .zero,
                    home: home,
                    seed: Float.random(in: 0...1),
                    visibility: 0,
                    targetVisibility: visible
                )
            }
        }
        activeCount = newCount
        model.particleCount = homes.count
    }
}
