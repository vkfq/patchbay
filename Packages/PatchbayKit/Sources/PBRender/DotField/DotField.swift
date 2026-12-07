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

    // MARK: Look

    public var palette: DotPalette = .mono
    /// Motion blur: how much fast dots stretch along their velocity, 0…1.
    public var streak: Double = 0
    /// Persistence: how long dots leave trails, 0 (none) … 1 (long).
    public var trails: Double = 0
    /// Bloom strength, 0 (off) … 2.
    public var bloom: Double = 0
    /// Per-dot shimmer, 0…1.
    public var twinkle: Double = 0
    /// Colour multiplier; above 1 feeds the bloom.
    public var intensity: Double = 1
    /// Additive light (glows on dark backgrounds). Turn off on light
    /// backgrounds, where adding light washes dots out.
    public var additive = true

    /// Applies a complete look in one step.
    public func apply(_ look: DotLook) {
        palette = look.palette
        streak = look.streak
        trails = look.trails
        bloom = look.bloom
        twinkle = look.twinkle
        intensity = look.intensity
    }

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
