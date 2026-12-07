#if canImport(UIKit)
import Observation
import PBFoundation
import QuartzCore

/// A single animated number driven by the analytic spring, on its own clock.
///
/// Unlike a SwiftUI animation it can be read at any moment (`value`,
/// `velocity`), grabbed mid-flight without a jump (`stop()`), and relaunched
/// with the exact velocity it had, which is what physical gestures need.
/// It only consumes frames while moving.
@MainActor
@Observable
public final class SpringValue {
    public private(set) var value: Double
    public private(set) var target: Double

    @ObservationIgnored private let clock: any MotionClock
    @ObservationIgnored private var solver: SpringSolver?
    @ObservationIgnored private var startTime: TimeInterval = 0
    @ObservationIgnored private var settleTime: TimeInterval = 0
    @ObservationIgnored private var driver: FrameDriver?

    public init(_ value: Double, clock: any MotionClock = SystemMotionClock()) {
        self.value = value
        self.target = value
        self.clock = clock
    }

    public var isAnimating: Bool { solver != nil }

    /// Current velocity in units per second of the motion clock.
    public var velocity: Double {
        guard let solver else { return 0 }
        return solver.velocity(at: clock.now - startTime)
    }

    /// Jumps to `newValue` and stops any motion (e.g. following a finger).
    public func set(_ newValue: Double) {
        solver = nil
        stopDriver()
        value = newValue
        target = newValue
    }

    /// Springs from the current value to `newTarget`.
    /// - Parameter initialVelocity: Defaults to the current velocity, so
    ///   retargeting mid-flight is continuous.
    public func animate(to newTarget: Double, preset: MotionPreset, initialVelocity: Double? = nil) {
        let now = clock.now
        let v0 = initialVelocity ?? velocity
        if let solver {
            value = target + solver.displacement(at: now - startTime)
        }
        let next = preset.solver(from: value, to: newTarget, initialVelocity: v0)
        solver = next
        target = newTarget
        startTime = now
        settleTime = next.settlingTime()
        startDriver()
    }

    /// Freezes the motion where it is, keeping the current value.
    public func stop() {
        if let solver {
            value = target + solver.displacement(at: clock.now - startTime)
        }
        solver = nil
        stopDriver()
    }

    /// Samples the spring at the clock's current time. Called every frame;
    /// internal so tests can step it with a manual clock.
    func update() {
        guard let solver else {
            stopDriver()
            return
        }
        let t = clock.now - startTime
        if t >= settleTime {
            value = target
            self.solver = nil
            stopDriver()
        } else {
            value = target + solver.displacement(at: t)
        }
    }

    private func startDriver() {
        if driver == nil {
            driver = FrameDriver { [weak self] _ in self?.update() }
        }
        driver?.start()
    }

    private func stopDriver() {
        driver?.stop()
    }
}
#endif
