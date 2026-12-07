import Testing
@testable import PBFoundation

@Suite("MotionClock")
struct MotionClockTests {
    @Test("manual clock only moves when advanced")
    func manualClock() {
        let clock = ManualMotionClock(start: 5)
        #expect(clock.now == 5)
        clock.advance(by: 0.25)
        #expect(clock.now == 5.25)
        clock.set(1)
        #expect(clock.now == 1)
    }

    @Test("scaled clock plays back at its rate")
    func scaledRate() {
        let source = ManualMotionClock(start: 100)
        let clock = ScaledMotionClock(source: source, rate: 0.5)
        source.advance(by: 2)
        #expect(clock.now == 101)
    }

    @Test("changing the rate never makes time jump")
    func rateChangeIsContinuous() {
        let source = ManualMotionClock(start: 0)
        let clock = ScaledMotionClock(source: source, rate: 1)
        source.advance(by: 1)
        let before = clock.now
        clock.setRate(0.1)
        #expect(clock.now == before)
        source.advance(by: 1)
        #expect(abs(clock.now - (before + 0.1)) < 1e-12)
    }

    @Test("rate zero pauses the timeline")
    func pause() {
        let source = ManualMotionClock(start: 0)
        let clock = ScaledMotionClock(source: source, rate: 1)
        source.advance(by: 1)
        clock.setRate(0)
        source.advance(by: 5)
        #expect(clock.now == 1)
    }
}
