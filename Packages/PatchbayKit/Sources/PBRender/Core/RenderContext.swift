import Metal

/// Shared Metal objects: one device, one queue, one library, and pipelines
/// built once and reused by every view (spec §3.2: no per-frame allocation).
@MainActor
public final class RenderContext {
    public static let shared: RenderContext? = RenderContext()

    public let device: any MTLDevice
    public let queue: any MTLCommandQueue
    public let library: any MTLLibrary

    private var computePipelines: [String: any MTLComputePipelineState] = [:]

    public init?(device: (any MTLDevice)? = MTLCreateSystemDefaultDevice()) {
        guard let device,
              let queue = device.makeCommandQueue(),
              let library = try? PBShaders.makeLibrary(device: device)
        else { return nil }
        self.device = device
        self.queue = queue
        self.library = library
    }

    public func computePipeline(_ name: String) throws -> any MTLComputePipelineState {
        if let cached = computePipelines[name] { return cached }
        guard let function = library.makeFunction(name: name) else {
            throw RenderError.missingFunction(name)
        }
        let pipeline = try device.makeComputePipelineState(function: function)
        computePipelines[name] = pipeline
        return pipeline
    }

    /// How a pipeline combines its output with what is already in the target.
    public enum Blend: Sendable {
        /// Overwrite.
        case replace
        /// Premultiplied "over": normal transparency.
        case over
        /// Light adds up: overlapping dots glow.
        case additive
        /// Scales the target by (1 − source alpha): fading trails.
        case fade
    }

    public func renderPipeline(vertex: String, fragment: String, pixelFormat: MTLPixelFormat, blend: Blend) throws -> any MTLRenderPipelineState {
        guard let vertexFunction = library.makeFunction(name: vertex) else { throw RenderError.missingFunction(vertex) }
        guard let fragmentFunction = library.makeFunction(name: fragment) else { throw RenderError.missingFunction(fragment) }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = pixelFormat

        let factors: (source: MTLBlendFactor, destination: MTLBlendFactor)?
        switch blend {
        case .replace: factors = nil
        case .over: factors = (.one, .oneMinusSourceAlpha)
        case .additive: factors = (.one, .one)
        case .fade: factors = (.zero, .oneMinusSourceAlpha)
        }
        if let factors {
            attachment.isBlendingEnabled = true
            attachment.rgbBlendOperation = .add
            attachment.alphaBlendOperation = .add
            attachment.sourceRGBBlendFactor = factors.source
            attachment.sourceAlphaBlendFactor = factors.source
            attachment.destinationRGBBlendFactor = factors.destination
            attachment.destinationAlphaBlendFactor = factors.destination
        }
        return try device.makeRenderPipelineState(descriptor: descriptor)
    }
}

public enum RenderError: Error, CustomStringConvertible {
    case missingFunction(String)
    case bufferAllocation

    public var description: String {
        switch self {
        case let .missingFunction(name): "Metal function '\(name)' not found in the package library"
        case .bufferAllocation: "Could not allocate a Metal buffer"
        }
    }
}
