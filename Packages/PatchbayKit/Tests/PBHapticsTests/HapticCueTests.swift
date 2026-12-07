import Foundation
import Testing
@testable import PBHaptics

@Suite("HapticCue")
struct HapticCueTests {
    @Test("every profile builds a valid Core Haptics pattern", arguments: PatchbayHaptics.all)
    func buildsPattern(cue: HapticCue) throws {
        _ = try cue.makePattern()
    }

    @Test("duration covers the end of continuous events")
    func duration() {
        #expect(abs(PatchbayHaptics.success.duration - 0.42) < 1e-9)
        #expect(PatchbayHaptics.soft.duration == 0)
    }

    @Test("AHAP export is valid JSON with one entry per event and curve", arguments: PatchbayHaptics.all)
    func ahap(cue: HapticCue) throws {
        let data = try cue.ahapData()
        let document = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(document["Version"] as? Double == 1.0)
        let pattern = try #require(document["Pattern"] as? [[String: Any]])
        let expected = cue.events.count + (cue.intensityCurve.isEmpty ? 0 : 1)
        #expect(pattern.count == expected)
    }

    @Test("values out of range are clamped")
    func clamping() throws {
        let cue = HapticCue(name: "loud", events: [.transient(intensity: 3, sharpness: -1)])
        _ = try cue.makePattern()
        let text = String(decoding: try cue.ahapData(), as: UTF8.self)
        #expect(text.contains("\"ParameterValue\" : 1"))
        #expect(text.contains("\"ParameterValue\" : 0"))
    }

    @Test("cues round-trip through Codable")
    func codable() throws {
        let data = try JSONEncoder().encode(PatchbayHaptics.success)
        #expect(try JSONDecoder().decode(HapticCue.self, from: data) == PatchbayHaptics.success)
    }
}
