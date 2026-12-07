import CoreGraphics
import Observation
import simd

/// What the dots are doing.
public enum DotBehavior: String, CaseIterable, Sendable {
    /// Dots spring to their home positions and form the shape.
    case assemble
    /// Dots lose cohesion, drift and fade away.
    case dissolve
    /// Dots stream from the shape to `flowTarget`, looping (data flow).
    case flow
}

/// A field of dots that form shapes and move between behaviours.
///
/// This is the model: set its properties from SwiftUI and a `DotFieldView`
/// renders it with Metal. Business logic never talks to it directly; a
/// choreography maps state changes to these properties.
@MainActor
@Observable
public final class DotField {
    public var shape: DotShape
    public var behavior: DotBehavior = .assemble

    /// Distance between dots on the shape grid, in points.
    public var spacing: Double = 6
    /// Diameter of each dot, in points.
    public var pointSize: Double = 3.5
    /// Swirl strength, 0…1.
    public var noise: Double = 0.5
    /// Lock resting dots to the grid (dot-matrix look).
    public var snapsToGrid = true
    /// Spring that pulls dots home; same meaning as a MotionPreset.
    public var springResponse: Double = 0.4
    public var springDampingRatio: Double = 0.8
    /// Flow destination, in unit coordinates of the view (−0.5…0.5).
    public var flowTarget = CGPoint(x: 0.42, y: 0)
    /// Dot colour, linear RGBA 0…1.
    public var color = SIMD4<Float>(0.65, 0.55, 0.98, 1)
    /// Fraction of the view's shorter side the shape occupies.
    public var shapeScale: Double = 0.72

    /// Number of dots currently simulated (set by the renderer).
    public internal(set) var particleCount = 0

    @ObservationIgnored var pendingBurst: Float = 0

    public init(shape: DotShape) {
        self.shape = shape
    }

    /// Throws the dots outward from the centre; the spring brings them back.
    public func burst(strength: Double = 900) {
        pendingBurst = Float(strength)
    }

    /// Physical spring constants for unit mass.
    var stiffness: Float {
        let omega = 2 * Double.pi / max(springResponse, 0.05)
        return Float(omega * omega)
    }

    var damping: Float {
        Float(4 * Double.pi * springDampingRatio / max(springResponse, 0.05))
    }
}
