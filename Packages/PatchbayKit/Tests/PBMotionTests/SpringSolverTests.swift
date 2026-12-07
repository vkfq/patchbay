import SwiftUI
import Testing
@testable import PBMotion

@Suite("SpringSolver")
struct SpringSolverTests {
    static let regimes: [Double] = [0.3, 0.76, 1.0, 1.6]

    @Test("starts at the initial value and velocity", arguments: regimes)
    func initialConditions(dampingRatio: Double) {
        let params = SpringParameters(response: 0.4, dampingRatio: dampingRatio)
        let solver = SpringSolver(parameters: params, from: 10, to: 110, initialVelocity: 250)
        #expect(abs(solver.value(at: 0, target: 110) - 10) < 1e-9)
        #expect(abs(solver.velocity(at: 0) - 250) < 1e-6)
    }

    @Test("comes to rest at the target", arguments: regimes)
    func convergesToTarget(dampingRatio: Double) {
        let params = SpringParameters(response: 0.4, dampingRatio: dampingRatio)
        let solver = SpringSolver(parameters: params, from: 0, to: 1, initialVelocity: 3)
        #expect(abs(solver.value(at: 8, target: 1) - 1) < 1e-4)
        #expect(abs(solver.velocity(at: 8)) < 1e-3)
    }

    @Test("velocity is the derivative of position", arguments: regimes)
    func velocityMatchesDerivative(dampingRatio: Double) {
        let params = SpringParameters(response: 0.5, dampingRatio: dampingRatio)
        let solver = SpringSolver(parameters: params, displacement: -1, initialVelocity: 2)
        let h = 1e-6
        for t in stride(from: 0.0, through: 1.5, by: 0.05) {
            let numeric = (solver.displacement(at: t + h) - solver.displacement(at: t - h)) / (2 * h)
            #expect(abs(numeric - solver.velocity(at: t)) < 1e-4, "t = \(t)")
        }
    }

    @Test("underdamped overshoots, critical and overdamped do not")
    func overshoot() {
        func peak(_ ratio: Double) -> Double {
            let solver = SpringSolver(parameters: SpringParameters(response: 0.4, dampingRatio: ratio), from: 0, to: 1)
            return stride(from: 0.0, through: 3, by: 0.001).map { solver.value(at: $0, target: 1) }.max() ?? 0
        }
        #expect(peak(0.5) > 1.05)
        #expect(peak(1.0) <= 1 + 1e-9)
        #expect(peak(1.5) <= 1 + 1e-9)
    }

    @Test("response and damping ratio round-trip through physical parameters")
    func parameterRoundTrip() {
        let params = SpringParameters(response: 0.42, dampingRatio: 0.82)
        #expect(abs(params.response - 0.42) < 1e-12)
        #expect(abs(params.dampingRatio - 0.82) < 1e-12)
    }

    @Test("matches SwiftUI's Spring", arguments: PatchbayMotion.all)
    func matchesSwiftUI(preset: MotionPreset) {
        let solver = preset.solver(from: 0, to: 1)
        for t in stride(from: 0.0, through: 1.5, by: 0.02) {
            let ours = solver.value(at: t, target: 1)
            let swiftUI = preset.spring.value(target: 1.0, time: t)
            #expect(abs(ours - swiftUI) < 1e-3, "t = \(t), ours = \(ours), SwiftUI = \(swiftUI)")
        }
    }

    @Test("settling time grows with response and is finite")
    func settlingTime() {
        let fast = PatchbayMotion.precise.solver(from: 0, to: 1).settlingTime()
        let slow = PatchbayMotion.cinematic.solver(from: 0, to: 1).settlingTime()
        #expect(fast > 0 && fast < slow && slow < 10)
    }
}
