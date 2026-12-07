import SwiftUI

/// A named spring tuned in the Motion Playground.
///
/// `response` and `dampingRatio` are the designer-facing parameters. The
/// same preset drives SwiftUI animations (`animation`) and custom engines
/// (`parameters` / `solver`), so both stay physically identical.
public struct MotionPreset: Sendable, Hashable, Codable {
    public var name: String
    /// Period of the undamped oscillation, in seconds.
    public var response: Double
    /// `1` is critically damped; values below `1` overshoot.
    public var dampingRatio: Double

    public init(name: String, response: Double, dampingRatio: Double) {
        self.name = name
        self.response = response
        self.dampingRatio = dampingRatio
    }

    public var parameters: SpringParameters {
        SpringParameters(response: response, dampingRatio: dampingRatio)
    }

    public var spring: Spring {
        Spring(response: response, dampingRatio: dampingRatio)
    }

    public var animation: Animation {
        .spring(spring)
    }

    public func solver(from value: Double, to target: Double, initialVelocity: Double = 0) -> SpringSolver {
        SpringSolver(parameters: parameters, from: value, to: target, initialVelocity: initialVelocity)
    }
}

/// Starting presets from the specification (§2.2), to be retuned on device
/// in the Physics Lab. The spec's `damping` values are read as damping
/// ratios; `blendDuration` is dropped (springs retarget with velocity).
public enum PatchbayMotion {
    /// Buttons, selectors, small controls, immediate feedback.
    public static let precise = MotionPreset(name: "precise", response: 0.24, dampingRatio: 0.88)
    /// Cards, morphing, menus, expansion and layout changes.
    /// Tuned on device (iPhone 15, Physics Lab, 2026-12-07).
    public static let fluid = MotionPreset(name: "fluid", response: 0.40, dampingRatio: 0.80)
    /// Special transformations, particles, transfer completion.
    public static let cinematic = MotionPreset(name: "cinematic", response: 0.68, dampingRatio: 0.76)

    public static let all: [MotionPreset] = [precise, fluid, cinematic]
}
