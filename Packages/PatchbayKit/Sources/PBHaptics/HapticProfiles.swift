/// Haptic profiles from spec §4.1, as starting points to tune on device in
/// the Haptic Lab. Intentions, not guarantees: the same pattern feels
/// different across Taptic Engine generations.
public enum PatchbayHaptics {
    /// Light touch: pressing controls.
    /// Designed on device in the Haptic Lab (iPhone 15, 2026-12-07).
    public static let soft = HapticCue(name: "soft", events: [
        .transient(intensity: 0.40, sharpness: 0.10),
    ])

    /// Defined impact: confirming a selection.
    public static let rigid = HapticCue(name: "rigid", events: [
        .transient(intensity: 0.9, sharpness: 0.85),
    ])

    /// Detent: one per tick of a ruler or step of a value.
    public static let tick = HapticCue(name: "tick", events: [
        .transient(intensity: 0.5, sharpness: 0.9),
    ])

    /// Progressive swell: dragging elements.
    public static let fluid = HapticCue(
        name: "fluid",
        events: [.continuous(duration: 0.32, intensity: 0.6, sharpness: 0.3)],
        intensityCurve: [
            HapticCurvePoint(time: 0, value: 0.15),
            HapticCurvePoint(time: 0.14, value: 1),
            HapticCurvePoint(time: 0.32, value: 0),
        ]
    )

    /// Short double pulse: connection established.
    public static let pulse = HapticCue(name: "pulse", events: [
        .transient(at: 0, intensity: 0.75, sharpness: 0.5),
        .transient(at: 0.09, intensity: 0.45, sharpness: 0.5),
    ])

    /// Rising confirmation that settles: transfer completed.
    public static let success = HapticCue(
        name: "success",
        events: [
            .transient(at: 0, intensity: 0.5, sharpness: 0.6),
            .transient(at: 0.11, intensity: 0.85, sharpness: 0.75),
            .continuous(at: 0.2, duration: 0.22, intensity: 0.35, sharpness: 0.15),
        ],
        intensityCurve: [
            HapticCurvePoint(time: 0.2, value: 1),
            HapticCurvePoint(time: 0.42, value: 0),
        ]
    )

    /// Two hard knocks and a dull tail: connection failure.
    public static let warning = HapticCue(name: "warning", events: [
        .transient(at: 0, intensity: 0.95, sharpness: 0.9),
        .transient(at: 0.12, intensity: 0.95, sharpness: 0.9),
        .continuous(at: 0.24, duration: 0.12, intensity: 0.5, sharpness: 0.1),
    ])

    public static let all: [HapticCue] = [soft, rigid, tick, fluid, pulse, success, warning]
}
