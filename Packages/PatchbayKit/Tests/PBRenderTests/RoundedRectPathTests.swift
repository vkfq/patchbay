import CoreGraphics
import Testing
@testable import PBRender

@Suite("Rounded rect path")
struct RoundedRectPathTests {
    let size = CGSize(width: 220, height: 110)
    let radius: CGFloat = 22

    @Test("perimeter matches the closed-form outline length")
    func perimeter() {
        let straight: CGFloat = 2 * 176 + 2 * 66
        let corners: CGFloat = 2 * CGFloat.pi * 22
        let measured = RoundedRectPath.perimeter(size: size, cornerRadius: radius)
        #expect(abs(measured - (straight + corners)) < 0.001)
    }

    @Test("loops without a jump")
    func seamlessWrap() {
        let start = RoundedRectPath.point(at: 0, size: size, cornerRadius: radius)
        let justBefore = RoundedRectPath.point(at: 0.99999, size: size, cornerRadius: radius)
        let nextLap = RoundedRectPath.point(at: 1, size: size, cornerRadius: radius)
        #expect(hypot(start.x - justBefore.x, start.y - justBefore.y) < 0.05)
        #expect(hypot(start.x - nextLap.x, start.y - nextLap.y) < 0.0001)
    }

    @Test("moves at constant speed along the outline")
    func constantSpeed() {
        let steps = 2000
        let expected = RoundedRectPath.perimeter(size: size, cornerRadius: radius) / CGFloat(steps)
        var previous = RoundedRectPath.point(at: 0, size: size, cornerRadius: radius)
        for i in 1...steps {
            let point = RoundedRectPath.point(at: Double(i) / Double(steps), size: size, cornerRadius: radius)
            let step = hypot(point.x - previous.x, point.y - previous.y)
            // Chords on the corners are a hair shorter than the arc.
            #expect(step <= expected * 1.0001 && step >= expected * 0.99)
            previous = point
        }
    }

    @Test("every point lies on the outline")
    func onOutline() {
        for i in 0..<400 {
            let p = RoundedRectPath.point(at: Double(i) / 400, size: size, cornerRadius: radius)
            let q = CGPoint(x: abs(p.x) - (size.width / 2 - radius), y: abs(p.y) - (size.height / 2 - radius))
            let outside: CGFloat = hypot(max(q.x, 0), max(q.y, 0))
            let inside: CGFloat = min(max(q.x, q.y), 0)
            let distance: CGFloat = outside + inside - radius
            #expect(abs(distance) < 0.001)
        }
    }
}
