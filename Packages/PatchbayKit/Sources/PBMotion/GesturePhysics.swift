import Foundation

/// Resistance when a dragged element goes past its allowed range.
///
/// Movement inside the range follows the finger 1:1. Past the edge it keeps
/// moving but with growing resistance, and can never travel further than
/// `dimension`. This is the "sensação de resistência" from spec §2.3.
public enum RubberBand {
    /// Distance shown for a raw overshoot past an edge.
    /// - Parameters:
    ///   - overshoot: How far past the edge the finger is (≥ 0).
    ///   - dimension: Size of the container; the asymptotic maximum.
    ///   - coefficient: Stiffness of the band. 0.55 matches UIScrollView.
    public static func offset(for overshoot: Double, dimension: Double, coefficient: Double = 0.55) -> Double {
        guard overshoot > 0, dimension > 0 else { return 0 }
        return (1 - 1 / (overshoot * coefficient / dimension + 1)) * dimension
    }

    /// Maps a raw position into `range`, applying resistance on both sides.
    public static func clamp(_ value: Double, to range: ClosedRange<Double>, dimension: Double, coefficient: Double = 0.55) -> Double {
        if value < range.lowerBound {
            return range.lowerBound - offset(for: range.lowerBound - value, dimension: dimension, coefficient: coefficient)
        }
        if value > range.upperBound {
            return range.upperBound + offset(for: value - range.upperBound, dimension: dimension, coefficient: coefficient)
        }
        return value
    }
}

/// Where a flick would come to rest under exponential deceleration.
///
/// Used on release to decide which destination the user was throwing
/// toward, before handing the motion to a spring.
public enum DecayProjection {
    /// UIScrollView's "normal" deceleration rate, per millisecond.
    public static let normal = 0.998
    /// UIScrollView's "fast" deceleration rate, per millisecond.
    public static let fast = 0.99

    /// Distance travelled from `velocity` (units per second) until rest.
    public static func distance(velocity: Double, decelerationRate: Double = normal) -> Double {
        precondition(decelerationRate > 0 && decelerationRate < 1, "Deceleration rate must be in (0, 1)")
        return (velocity / 1000) * decelerationRate / (1 - decelerationRate)
    }

    /// Final resting position of a flick released at `position`.
    public static func project(position: Double, velocity: Double, decelerationRate: Double = normal) -> Double {
        position + distance(velocity: velocity, decelerationRate: decelerationRate)
    }

    /// The candidate closest to where the flick would land.
    public static func nearest(of candidates: [Double], position: Double, velocity: Double, decelerationRate: Double = normal) -> Double? {
        let landing = project(position: position, velocity: velocity, decelerationRate: decelerationRate)
        return candidates.min { abs($0 - landing) < abs($1 - landing) }
    }
}

/// Smooths noisy real progress (network transfers) for display.
///
/// It follows the real value with a critically damped spring, so jumps in
/// the reported progress become smooth motion, and it is clamped so the
/// displayed value **never runs ahead of the real one** (spec §2.5: "não
/// vamos fingir que o arquivo chegou").
public struct ProgressFollower: Sendable {
    public private(set) var displayed: Double
    public private(set) var velocity: Double = 0
    public var response: Double

    public init(start: Double = 0, response: Double = 0.35) {
        displayed = start
        self.response = response
    }

    /// Advances the follower by `deltaTime` toward the real progress.
    @discardableResult
    public mutating func update(actual: Double, deltaTime: Double) -> Double {
        let actual = min(max(actual, 0), 1)
        let solver = SpringSolver(
            parameters: SpringParameters(response: response, dampingRatio: 1),
            from: displayed,
            to: actual,
            initialVelocity: velocity
        )
        var next = solver.value(at: deltaTime, target: actual)
        var nextVelocity = solver.velocity(at: deltaTime)
        if next > actual {
            next = actual
            nextVelocity = 0
        }
        displayed = next
        velocity = nextVelocity
        return next
    }

    public mutating func reset(to value: Double = 0) {
        displayed = min(max(value, 0), 1)
        velocity = 0
    }
}
