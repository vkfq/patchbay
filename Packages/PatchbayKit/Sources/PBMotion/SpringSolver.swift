import Foundation

/// Physical parameters of a damped spring with unit-free mass.
///
/// Designers tune `response` and `dampingRatio` (the same perceptual
/// parameters SwiftUI uses). The solver works on the physical
/// mass / stiffness / damping representation derived from them.
public struct SpringParameters: Sendable, Hashable, Codable {
    public var mass: Double
    public var stiffness: Double
    public var damping: Double

    public init(mass: Double = 1, stiffness: Double, damping: Double) {
        precondition(mass > 0 && stiffness > 0 && damping >= 0, "Invalid spring parameters")
        self.mass = mass
        self.stiffness = stiffness
        self.damping = damping
    }

    /// - Parameters:
    ///   - response: Period of the undamped oscillation, in seconds.
    ///   - dampingRatio: `1` is critically damped, below `1` overshoots.
    public init(response: Double, dampingRatio: Double, mass: Double = 1) {
        precondition(response > 0 && dampingRatio >= 0, "Invalid spring parameters")
        let angularFrequency = 2 * Double.pi / response
        self.init(
            mass: mass,
            stiffness: angularFrequency * angularFrequency * mass,
            damping: 4 * Double.pi * dampingRatio * mass / response
        )
    }

    public var naturalFrequency: Double { (stiffness / mass).squareRoot() }
    public var dampingRatio: Double { damping / (2 * (stiffness * mass).squareRoot()) }
    public var response: Double { 2 * Double.pi / naturalFrequency }
}

/// Closed-form solution of a damped harmonic oscillator.
///
/// Being analytic (not integrated step by step) it is exact at any time,
/// independent of frame rate, and can be sampled backwards or forwards,
/// which is what scrubbing in the Motion Playground needs.
public struct SpringSolver: Sendable, Hashable {
    public let parameters: SpringParameters
    /// Offset from the target at `t = 0`.
    public let initialDisplacement: Double
    public let initialVelocity: Double

    private enum Regime: Hashable {
        case underdamped(decay: Double, dampedFrequency: Double, b: Double)
        case critical(decay: Double, b: Double)
        case overdamped(r1: Double, r2: Double, c1: Double, c2: Double)
    }

    private let regime: Regime

    public init(parameters: SpringParameters, from value: Double, to target: Double, initialVelocity: Double = 0) {
        self.init(parameters: parameters, displacement: value - target, initialVelocity: initialVelocity)
    }

    public init(parameters: SpringParameters, displacement: Double, initialVelocity: Double = 0) {
        self.parameters = parameters
        self.initialDisplacement = displacement
        self.initialVelocity = initialVelocity

        let omega = parameters.naturalFrequency
        let zeta = parameters.dampingRatio
        let a = displacement
        let v = initialVelocity

        if abs(zeta - 1) < 1e-6 {
            regime = .critical(decay: omega, b: v + omega * a)
        } else if zeta < 1 {
            let decay = zeta * omega
            let dampedFrequency = omega * (1 - zeta * zeta).squareRoot()
            regime = .underdamped(decay: decay, dampedFrequency: dampedFrequency, b: (v + decay * a) / dampedFrequency)
        } else {
            let root = (zeta * zeta - 1).squareRoot()
            let r1 = -omega * (zeta - root)
            let r2 = -omega * (zeta + root)
            let c2 = (r1 * a - v) / (r1 - r2)
            regime = .overdamped(r1: r1, r2: r2, c1: a - c2, c2: c2)
        }
    }

    /// Offset from the target at time `t` (seconds).
    public func displacement(at t: Double) -> Double {
        let a = initialDisplacement
        switch regime {
        case let .underdamped(decay, wd, b):
            return exp(-decay * t) * (a * cos(wd * t) + b * sin(wd * t))
        case let .critical(decay, b):
            return exp(-decay * t) * (a + b * t)
        case let .overdamped(r1, r2, c1, c2):
            return c1 * exp(r1 * t) + c2 * exp(r2 * t)
        }
    }

    /// Velocity at time `t` (units per second).
    public func velocity(at t: Double) -> Double {
        let a = initialDisplacement
        switch regime {
        case let .underdamped(decay, wd, b):
            let envelope = exp(-decay * t)
            return envelope * ((b * wd - decay * a) * cos(wd * t) - (decay * b + a * wd) * sin(wd * t))
        case let .critical(decay, b):
            return exp(-decay * t) * (b - decay * (a + b * t))
        case let .overdamped(r1, r2, c1, c2):
            return c1 * r1 * exp(r1 * t) + c2 * r2 * exp(r2 * t)
        }
    }

    /// Value at time `t` for a spring heading to `target`.
    public func value(at t: Double, target: Double) -> Double {
        target + displacement(at: t)
    }

    /// First time after which the spring stays within `epsilon` of rest
    /// (both position and velocity), capped at `limit`.
    ///
    /// This is what the spec's "180–260 ms" profile ranges should be
    /// measured against: springs have no fixed duration, only a settling time.
    public func settlingTime(epsilon: Double = 0.001, step: Double = 1.0 / 240.0, limit: Double = 10) -> Double {
        // Scale epsilon to the size of the motion so that small and large
        // moves settle "visually" at the same point.
        let scale = max(abs(initialDisplacement), abs(initialVelocity) / max(parameters.naturalFrequency, 1e-9), 1e-9)
        let threshold = epsilon * scale
        var lastUnsettled = 0.0
        var t = 0.0
        while t <= limit {
            if abs(displacement(at: t)) > threshold || abs(velocity(at: t)) > threshold * parameters.naturalFrequency {
                lastUnsettled = t
            }
            t += step
        }
        return min(lastUnsettled + step, limit)
    }
}
