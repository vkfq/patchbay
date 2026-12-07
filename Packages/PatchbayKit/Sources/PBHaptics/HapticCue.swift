import CoreHaptics
import Foundation

/// One tactile event inside a cue.
public struct HapticEvent: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Codable {
        /// A short tap.
        case transient
        /// A sustained vibration lasting `duration`.
        case continuous
    }

    public var kind: Kind
    /// Start time relative to the cue, in seconds.
    public var time: Double
    /// Only used by continuous events.
    public var duration: Double
    /// 0…1, strength.
    public var intensity: Double
    /// 0…1, from round/soft (0) to crisp/precise (1).
    public var sharpness: Double

    public static func transient(at time: Double = 0, intensity: Double, sharpness: Double) -> HapticEvent {
        HapticEvent(kind: .transient, time: time, duration: 0, intensity: intensity, sharpness: sharpness)
    }

    public static func continuous(at time: Double = 0, duration: Double, intensity: Double, sharpness: Double) -> HapticEvent {
        HapticEvent(kind: .continuous, time: time, duration: duration, intensity: intensity, sharpness: sharpness)
    }
}

/// A point of an intensity envelope applied over the whole cue.
public struct HapticCurvePoint: Sendable, Hashable, Codable {
    public var time: Double
    /// Multiplier on event intensity, 0…1.
    public var value: Double

    public init(time: Double, value: Double) {
        self.time = time
        self.value = value
    }
}

/// A reusable tactile pattern: the haptic counterpart of a motion preset.
///
/// Cues are plain data so they can be tuned in the Haptic Lab, exported as
/// AHAP and versioned with the design tokens.
public struct HapticCue: Sendable, Hashable, Codable, Identifiable {
    public var name: String
    public var events: [HapticEvent]
    public var intensityCurve: [HapticCurvePoint]

    public var id: String { name }

    public init(name: String, events: [HapticEvent], intensityCurve: [HapticCurvePoint] = []) {
        self.name = name
        self.events = events
        self.intensityCurve = intensityCurve
    }

    /// Time at which the last event ends.
    public var duration: Double {
        events.map { $0.time + ($0.kind == .continuous ? $0.duration : 0) }.max() ?? 0
    }

    public func makePattern() throws -> CHHapticPattern {
        let hapticEvents = events.map { event in
            CHHapticEvent(
                eventType: event.kind == .transient ? .hapticTransient : .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(event.intensity.clamped01)),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(event.sharpness.clamped01)),
                ],
                relativeTime: event.time,
                duration: event.kind == .continuous ? event.duration : 0
            )
        }
        var curves: [CHHapticParameterCurve] = []
        if !intensityCurve.isEmpty {
            curves.append(CHHapticParameterCurve(
                parameterID: .hapticIntensityControl,
                controlPoints: intensityCurve.map {
                    CHHapticParameterCurve.ControlPoint(relativeTime: $0.time, value: Float($0.value.clamped01))
                },
                relativeTime: 0
            ))
        }
        return try CHHapticPattern(events: hapticEvents, parameterCurves: curves)
    }

    /// The cue as an Apple Haptic and Audio Pattern (AHAP) JSON document.
    public func ahapData() throws -> Data {
        var pattern: [[String: Any]] = events.map { event in
            var body: [String: Any] = [
                "Time": event.time,
                "EventType": event.kind == .transient ? "HapticTransient" : "HapticContinuous",
                "EventParameters": [
                    ["ParameterID": "HapticIntensity", "ParameterValue": event.intensity.clamped01],
                    ["ParameterID": "HapticSharpness", "ParameterValue": event.sharpness.clamped01],
                ],
            ]
            if event.kind == .continuous {
                body["EventDuration"] = event.duration
            }
            return ["Event": body]
        }
        if !intensityCurve.isEmpty {
            pattern.append(["ParameterCurve": [
                "ParameterID": "HapticIntensityControl",
                "Time": 0.0,
                "ParameterCurveControlPoints": intensityCurve.map { ["Time": $0.time, "ParameterValue": $0.value.clamped01] },
            ]])
        }
        let document: [String: Any] = [
            "Version": 1.0,
            "Metadata": ["Project": "PATCHBAY", "Description": name],
            "Pattern": pattern,
        ]
        return try JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys])
    }
}

extension Double {
    var clamped01: Double { Swift.min(Swift.max(self, 0), 1) }
}
