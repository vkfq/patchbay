import Foundation
import Metal
import Testing
@testable import PBRender

@Suite("Shader pipeline")
struct ShaderPipelineTests {
    @Test("package ships a compiled metallib")
    func metallibIsBundled() {
        #expect(PBShaders.bundle.url(forResource: "default", withExtension: "metallib") != nil)
    }

    @Test("metallib loads and exposes the validation shader")
    func libraryLoads() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            // No GPU in this environment; the bundle check above still ran.
            return
        }
        let library = try PBShaders.makeLibrary(device: device)
        for name in ["pbPassthrough", "pbRimLight", "pbDither", "pbHoloSweep", "pbRipple"] {
            #expect(library.functionNames.contains(name), "missing \(name)")
        }
    }
}
