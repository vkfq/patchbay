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

    /// Point-sprite pipeline with premultiplied alpha, for transparent
    /// overlays composited by Core Animation.
    public func pointPipeline(vertex: String, fragment: String, pixelFormat: MTLPixelFormat) throws -> any MTLRenderPipelineState {
        guard let vertexFunction = library.makeFunction(name: vertex) else { throw RenderError.missingFunction(vertex) }
        guard let fragmentFunction = library.makeFunction(name: fragment) else { throw RenderError.missingFunction(fragment) }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = pixelFormat
        attachment.isBlendingEnabled = true
        attachment.rgbBlendOperation = .add
        attachment.alphaBlendOperation = .add
        attachment.sourceRGBBlendFactor = .one
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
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
