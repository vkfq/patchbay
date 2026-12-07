import CoreHaptics

// Haptic Engine module (Core Haptics). Implemented in M1, step 4:
// resilient engine (prewarm, stopped/reset handling), haptic cues, AHAP
// import/export and per-device sync calibration.

public enum HapticCapabilities {
    /// Whether this device has a Taptic Engine that supports Core Haptics.
    public static var isSupported: Bool {
        CHHapticEngine.capabilitiesForHardware().supportsHaptics
    }
}
