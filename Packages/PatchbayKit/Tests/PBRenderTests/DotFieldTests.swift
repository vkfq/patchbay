import CoreGraphics
import Metal
import Testing
@testable import PBRender

@Suite("DotField")
@MainActor
struct DotFieldTests {
    @Test("Swift and Metal struct layouts agree")
    func layouts() {
        #expect(MemoryLayout<DotParticle>.stride == 40)
        #expect(MemoryLayout<DotUniforms>.stride == 96)
    }

    @Test("shapes sample into dots inside their square", arguments: [
        DotShape.symbol("sun.max.fill"), .symbol("moon.fill"), .text("PATCHBAY"), .ring,
    ])
    func sampling(shape: DotShape) {
        let side: CGFloat = 240
        let points = DotFieldShapes.points(for: shape, side: side, spacing: 6)
        #expect(points.count > 50, "\(shape) produced \(points.count) dots")
        for point in points {
            #expect(abs(point.x) <= Float(side / 2) && abs(point.y) <= Float(side / 2))
        }
    }

    @Test("halving the spacing roughly quadruples the dots")
    func density() {
        let coarse = DotFieldShapes.points(for: .ring, side: 240, spacing: 8).count
        let fine = DotFieldShapes.points(for: .ring, side: 240, spacing: 4).count
        let ratio = Double(fine) / Double(coarse)
        #expect(ratio > 3 && ratio < 5, "ratio \(ratio)")
    }

    @Test("dots lie on the spacing grid")
    func grid() {
        let spacing: Float = 6
        for point in DotFieldShapes.points(for: .ring, side: 240, spacing: CGFloat(spacing)) {
            let offset = (point.x + 120 - spacing / 2) / spacing
            #expect(abs(offset - offset.rounded()) < 1e-3)
        }
    }

    @Test("pipelines build from the package library")
    func pipelines() throws {
        guard let context = RenderContext() else { return }  // no GPU here
        _ = try context.computePipeline("dotfield_simulate")
        _ = try context.pointPipeline(vertex: "dotfield_vertex", fragment: "dotfield_fragment", pixelFormat: .bgra8Unorm)
    }
}
