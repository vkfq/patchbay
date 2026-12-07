import PBFoundation
import PBHaptics
import Testing
@testable import PBDesignSystem

@Suite("Choreographer")
@MainActor
struct ChoreographerTests {
    final class Log {
        var events: [String] = []
        var haptics: [(name: String, delay: Double)] = []
    }

    let clock = ManualMotionClock(start: 100)
    let log = Log()

    func makeChoreographer() -> Choreographer {
        let log = log
        return Choreographer(
            clock: clock,
            haptics: { cue, delay in log.haptics.append((cue.name, delay)) },
            drivesItself: false
        )
    }

    @Test("beats at time zero run inside play, in written order")
    func immediateBeats() {
        let choreographer = makeChoreographer()
        let log = log
        choreographer.play(CueSheet("t") {
            Beat.at(0) { log.events.append("a") }
            Beat.at(0) { log.events.append("b") }
            Beat.at(1) { log.events.append("late") }
        })
        #expect(log.events == ["a", "b"])
        #expect(choreographer.isPlaying)
    }

    @Test("beats fire when their time is reached, sorted by time")
    func ordering() {
        let choreographer = makeChoreographer()
        let log = log
        choreographer.play(CueSheet("t") {
            Beat.at(0.5) { log.events.append("half") }
            Beat.at(0.2) { log.events.append("fifth") }
        })
        clock.advance(by: 0.1)
        choreographer.tick()
        #expect(log.events.isEmpty)
        clock.advance(by: 0.15)
        choreographer.tick()
        #expect(log.events == ["fifth"])
        clock.advance(by: 1)
        choreographer.tick()
        #expect(log.events == ["fifth", "half"])
        #expect(!choreographer.isPlaying)
    }

    @Test("haptics go out early with the exact remaining delay")
    func hapticLookahead() {
        let choreographer = makeChoreographer()
        choreographer.hapticLookahead = 0.025
        choreographer.play(CueSheet("t") {
            Beat.at(0.5, haptic: PatchbayHaptics.tick)
        })
        clock.advance(by: 0.48)
        choreographer.tick()
        #expect(log.haptics.count == 1)
        #expect(log.haptics.first?.name == "tick")
        #expect(abs((log.haptics.first?.delay ?? 0) - 0.02) < 0.0001)
    }

    @Test("cancel stops pending beats and skips completion")
    func cancelling() {
        let choreographer = makeChoreographer()
        let log = log
        choreographer.play(CueSheet("t") {
            Beat.at(1) { log.events.append("never") }
        }, completion: { log.events.append("done") })
        choreographer.cancel()
        clock.advance(by: 2)
        choreographer.tick()
        #expect(log.events.isEmpty)
        #expect(!choreographer.isPlaying)
    }

    @Test("completion runs once after the last beat")
    func completion() {
        let choreographer = makeChoreographer()
        let log = log
        choreographer.play(CueSheet("t") {
            Beat.at(0.3) { log.events.append("beat") }
        }, completion: { log.events.append("done") })
        clock.advance(by: 0.3)
        choreographer.tick()
        choreographer.tick()
        #expect(log.events == ["beat", "done"])
    }

    @Test("a beat can start another sheet")
    func reentrant() {
        let choreographer = makeChoreographer()
        let log = log
        let second = CueSheet("second") {
            Beat.at(0) { log.events.append("second") }
            Beat.at(1) { log.events.append("second.late") }
        }
        choreographer.play(CueSheet("first") {
            Beat.at(0.1) { choreographer.play(second) }
            Beat.at(0.1) { log.events.append("first.skipped") }
        })
        clock.advance(by: 0.1)
        choreographer.tick()
        #expect(log.events == ["second"])
        #expect(choreographer.sheetName == "second")
    }
}
