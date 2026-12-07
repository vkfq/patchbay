import simd

/// GPU particle. Layout must match `Particle` in DotField.metal (40 bytes).
struct DotParticle {
    var position: SIMD2<Float>
    var velocity: SIMD2<Float>
    var home: SIMD2<Float>
    var seed: Float
    var visibility: Float
    var targetVisibility: Float
    var pad: Float = 0
}

/// Per-frame parameters. Layout must match `DotUniforms` in DotField.metal.
/// Every field is a float4 so Swift and Metal agree without padding rules.
struct DotUniforms {
    /// dt (s), time (s), point size (px), content scale
    var timing: SIMD4<Float> = .zero
    /// assemble weight, noise weight, drag, burst impulse (pt/s)
    var forces: SIMD4<Float> = .zero
    /// stiffness, damping, flow weight, grid cell (pt, 0 = off)
    var spring: SIMD4<Float> = .zero
    /// flow target xy (pt), view size xy (pt)
    var flow: SIMD4<Float> = .zero
    /// fade distance (pt, 0 = off), wind xy (pt/s²), noise scale
    var extra: SIMD4<Float> = .zero
    /// rgb, alpha (mono palette)
    var color: SIMD4<Float> = .zero
    /// palette (0 mono, 1 spectrum, 2 holographic), streak, twinkle, intensity
    var look: SIMD4<Float> = .zero
}
