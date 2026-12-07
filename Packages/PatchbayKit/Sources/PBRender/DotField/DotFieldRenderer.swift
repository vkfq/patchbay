import Dispatch
import Metal
import MetalKit
import MetalPerformanceShaders
import QuartzCore

/// Simulates and draws a `DotField` each frame.
///
/// 1. Compute: integrate every particle.
/// 2. Scene: draw velocity-stretched dots into an HDR texture. With trails
///    on, the previous frame is faded instead of cleared.
/// 3. Bloom: downsample to half resolution and blur (MPS).
/// 4. Composite: scene + bloom into the drawable, premultiplied.
///
/// One preallocated particle buffer and textures rebuilt only on resize, so
/// there is no per-frame allocation. At most one frame is in flight, so the
/// CPU can rewrite home positions between frames; if the GPU is still busy
/// the frame is skipped rather than blocking the main thread.
@MainActor
final class DotFieldRenderer: NSObject, @preconcurrency MTKViewDelegate {
    static let capacity = 16_384
    static let scenePixelFormat: MTLPixelFormat = .rgba16Float

    let model: DotField
    private let context: RenderContext
    private let simulate: any MTLComputePipelineState
    private let dotsAdditive: any MTLRenderPipelineState
    private let dotsOver: any MTLRenderPipelineState
    private let fade: any MTLRenderPipelineState
    private let composite: any MTLRenderPipelineState
    private let particles: any MTLBuffer
    private let downsample: MPSImageBilinearScale
    private var blur: MPSImageGaussianBlur
    private var blurSigma: Float = 0
    private let inFlight = DispatchSemaphore(value: 1)

    private var scene: (any MTLTexture)?
    private var bloomHalf: (any MTLTexture)?
    private var bloomBlurred: (any MTLTexture)?
    private var sceneIsUndefined = true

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
        dotsAdditive = try context.renderPipeline(vertex: "dotfield_vertex", fragment: "dotfield_fragment", pixelFormat: Self.scenePixelFormat, blend: .additive)
        dotsOver = try context.renderPipeline(vertex: "dotfield_vertex", fragment: "dotfield_fragment", pixelFormat: Self.scenePixelFormat, blend: .over)
        fade = try context.renderPipeline(vertex: "fullscreen_vertex", fragment: "dotfield_fade_fragment", pixelFormat: Self.scenePixelFormat, blend: .fade)
        composite = try context.renderPipeline(vertex: "fullscreen_vertex", fragment: "dotfield_composite_fragment", pixelFormat: pixelFormat, blend: .replace)
        guard let buffer = context.device.makeBuffer(
            length: MemoryLayout<DotParticle>.stride * Self.capacity,
            options: .storageModeShared
        ) else { throw RenderError.bufferAllocation }
        particles = buffer
        downsample = MPSImageBilinearScale(device: context.device)
        blur = MPSImageGaussianBlur(device: context.device, sigma: 1)
        super.init()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        scene = nil
    }

    func draw(in view: MTKView) {
        let viewSize = view.bounds.size
        let drawableSize = view.drawableSize
        guard viewSize.width > 0, viewSize.height > 0, drawableSize.width > 0, drawableSize.height > 0 else { return }
        guard inFlight.wait(timeout: .now()) == .success else { return }

        updateHomesIfNeeded(viewSize: viewSize)
        ensureTextures(drawableSize: drawableSize)

        let now = CACurrentMediaTime()
        if startTime == 0 { startTime = now }
        let dt = lastFrame == 0 ? 1.0 / 60.0 : min(now - lastFrame, 1.0 / 30.0)
        lastFrame = now

        guard activeCount > 0,
              let scene, let bloomHalf, let bloomBlurred,
              let commandBuffer = context.queue.makeCommandBuffer(),
              let screenPass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable
        else {
            inFlight.signal()
            return
        }

        let scale = Float(view.contentScaleFactor)
        var uniforms = makeUniforms(dt: Float(dt), time: Float(now - startTime), viewSize: viewSize, scale: scale)
        var count = UInt32(activeCount)
        model.pendingBurst = 0

        // 1. Simulate.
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

        // 2. Scene.
        let trails = model.trails > 0.001 && !sceneIsUndefined
        let scenePass = MTLRenderPassDescriptor()
        scenePass.colorAttachments[0].texture = scene
        scenePass.colorAttachments[0].loadAction = trails ? .load : .clear
        scenePass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        scenePass.colorAttachments[0].storeAction = .store
        sceneIsUndefined = false
        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: scenePass) {
            if trails {
                // Keep a fraction of the last frame, frame-rate independent.
                let keepPerSixtieth = 0.94 * model.trails
                var amount = Float(1 - pow(keepPerSixtieth, dt * 60))
                encoder.setRenderPipelineState(fade)
                encoder.setFragmentBytes(&amount, length: MemoryLayout<Float>.stride, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            encoder.setRenderPipelineState(model.additive ? dotsAdditive : dotsOver)
            encoder.setVertexBuffer(particles, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<DotUniforms>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: activeCount)
            encoder.endEncoding()
        }

        // 3. Bloom.
        var bloomIntensity = Float(model.bloom)
        if bloomIntensity > 0 {
            let sigma = Float(5 * scale / 2)
            if sigma != blurSigma {
                blur = MPSImageGaussianBlur(device: context.device, sigma: sigma)
                blur.edgeMode = .clamp
                blurSigma = sigma
            }
            downsample.encode(commandBuffer: commandBuffer, sourceTexture: scene, destinationTexture: bloomHalf)
            blur.encode(commandBuffer: commandBuffer, sourceTexture: bloomHalf, destinationTexture: bloomBlurred)
        }

        // 4. Composite.
        screenPass.colorAttachments[0].loadAction = .clear
        screenPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: screenPass) {
            encoder.setRenderPipelineState(composite)
            encoder.setFragmentTexture(scene, index: 0)
            encoder.setFragmentTexture(bloomIntensity > 0 ? bloomBlurred : scene, index: 1)
            encoder.setFragmentBytes(&bloomIntensity, length: MemoryLayout<Float>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        }

        let semaphore = inFlight
        commandBuffer.addCompletedHandler { _ in semaphore.signal() }
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func ensureTextures(drawableSize: CGSize) {
        let width = Int(drawableSize.width)
        let height = Int(drawableSize.height)
        if let scene, scene.width == width, scene.height == height { return }

        let sceneDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.scenePixelFormat, width: width, height: height, mipmapped: false
        )
        sceneDescriptor.usage = [.renderTarget, .shaderRead]
        sceneDescriptor.storageMode = .private
        scene = context.device.makeTexture(descriptor: sceneDescriptor)

        let halfDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.scenePixelFormat, width: max(width / 2, 1), height: max(height / 2, 1), mipmapped: false
        )
        halfDescriptor.usage = [.shaderRead, .shaderWrite]
        halfDescriptor.storageMode = .private
        bloomHalf = context.device.makeTexture(descriptor: halfDescriptor)
        bloomBlurred = context.device.makeTexture(descriptor: halfDescriptor)
        sceneIsUndefined = true
    }

    private func makeUniforms(dt: Float, time: Float, viewSize: CGSize, scale: Float) -> DotUniforms {
        var u = DotUniforms()
        let width = Float(viewSize.width)
        let height = Float(viewSize.height)
        let noise = Float(model.noise)

        u.timing = SIMD4(dt, time, Float(model.pointSize), scale)
        u.spring = SIMD4(model.stiffness, model.damping, 0, model.snapsToGrid ? Float(model.spacing) : 0)
        u.flow = SIMD4(Float(model.flowTarget.x) * width, Float(model.flowTarget.y) * height, width, height)
        u.color = model.color
        u.look = SIMD4(Float(model.palette.rawValue), Float(model.streak), Float(model.twinkle), Float(model.intensity))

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
