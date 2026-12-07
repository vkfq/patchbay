import CoreHaptics
import Foundation
import Observation

/// PATCHBAY's haptic layer over Core Haptics.
///
/// - Survives the system stopping the engine (app backgrounded, audio
///   session interrupted, idle shutdown) by restarting on demand.
/// - Can be prewarmed so the first tap of a screen has no start-up delay.
/// - Respects an in-app on/off switch (spec §7.2), independent of the
///   system haptics setting.
/// - Applies a calibrated sync offset so tactile and visual events line up
///   on a given device (measured in the Haptic Lab).
@MainActor
@Observable
public final class HapticEngine {
    public static let shared = HapticEngine()

    public var isEnabled = true
    /// Delay added to every haptic, in seconds, to align with visuals.
    /// Negative values are applied by delaying the visual side instead.
    public var syncOffset: TimeInterval = 0
    public private(set) var lastError: String?

    public let isSupported: Bool

    @ObservationIgnored private var engine: CHHapticEngine?
    @ObservationIgnored private var needsStart = true
    @ObservationIgnored private var patternCache: [HapticCue: CHHapticPattern] = [:]

    public init() {
        isSupported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    }

    /// Creates and starts the engine ahead of time.
    public func prewarm() {
        guard isSupported else { return }
        _ = startIfNeeded()
    }

    /// Plays `cue` now (plus the sync offset).
    public func play(_ cue: HapticCue) {
        play(cue, after: 0)
    }

    /// Plays `cue` after `delay` seconds, measured on the haptic engine's
    /// own clock so scheduled sequences stay tight.
    public func play(_ cue: HapticCue, after delay: TimeInterval) {
        guard isEnabled, isSupported, let engine = startIfNeeded() else { return }
        do {
            let pattern = try pattern(for: cue)
            let player = try engine.makePlayer(with: pattern)
            let wait = max(0, delay + syncOffset)
            try player.start(atTime: wait > 0 ? engine.currentTime + wait : CHHapticTimeImmediate)
        } catch {
            lastError = error.localizedDescription
            // A failed start usually means the engine was stopped under us;
            // the next play will recreate it.
            needsStart = true
        }
    }

    /// Stops the engine to save power. It restarts on the next `play`.
    public func shutdown() {
        engine?.stop()
        needsStart = true
    }

    private func pattern(for cue: HapticCue) throws -> CHHapticPattern {
        if let cached = patternCache[cue] { return cached }
        let pattern = try cue.makePattern()
        patternCache[cue] = pattern
        return pattern
    }

    private func startIfNeeded() -> CHHapticEngine? {
        if engine == nil {
            do {
                let engine = try CHHapticEngine()
                engine.playsHapticsOnly = true
                engine.isAutoShutdownEnabled = true
                engine.stoppedHandler = { [weak self] _ in
                    guard let self else { return }
                    Task { @MainActor in self.needsStart = true }
                }
                engine.resetHandler = { [weak self] in
                    guard let self else { return }
                    Task { @MainActor in self.needsStart = true }
                }
                self.engine = engine
                needsStart = true
            } catch {
                lastError = error.localizedDescription
                return nil
            }
        }
        guard let engine else { return nil }
        if needsStart {
            do {
                try engine.start()
                needsStart = false
            } catch {
                lastError = error.localizedDescription
                return nil
            }
        }
        return engine
    }
}
