import Foundation
import Metal
import SwiftUI

/// Entry point to the shaders compiled into this package.
public enum PBShaders {
    /// Bundle holding the package's `default.metallib`.
    public static var bundle: Bundle { .module }

    /// For SwiftUI `[[stitchable]]` effects:
    /// `.colorEffect(PBShaders.library.pbPassthrough())`.
    public static var library: ShaderLibrary { .bundle(.module) }

    /// For MTKView / compute pipelines.
    public static func makeLibrary(device: any MTLDevice) throws -> any MTLLibrary {
        try device.makeDefaultLibrary(bundle: .module)
    }
}
