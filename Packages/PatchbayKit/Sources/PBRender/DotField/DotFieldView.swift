import MetalKit
import PBFoundation
import SwiftUI

/// Renders a `DotField` in a transparent Metal layer that composites over
/// any SwiftUI background. Purely decorative for accessibility: the
/// component that uses it must describe its meaning.
public struct DotFieldView: UIViewRepresentable {
    let field: DotField

    public init(field: DotField) {
        self.field = field
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.framebufferOnly = true
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.preferredFramesPerSecond = FrameDriver.maximumFramesPerSecond
        view.isAccessibilityElement = false

        guard let renderContext = RenderContext.shared else { return view }
        view.device = renderContext.device
        do {
            let renderer = try DotFieldRenderer(model: field, context: renderContext, pixelFormat: view.colorPixelFormat)
            context.coordinator.renderer = renderer
            view.delegate = renderer
        } catch {
            context.coordinator.error = error
        }
        return view
    }

    public func updateUIView(_ uiView: MTKView, context: Context) {}

    public static func dismantleUIView(_ uiView: MTKView, coordinator: Coordinator) {
        uiView.isPaused = true
        uiView.delegate = nil
    }

    @MainActor
    public final class Coordinator {
        var renderer: DotFieldRenderer?
        var error: (any Error)?
    }
}
