import PBFoundation
import Testing
@testable import PBMotion

@Suite("RubberBand")
struct RubberBandTests {
    @Test("inside the range the value is untouched")
    func inside() {
        #expect(RubberBand.clamp(40, to: 0...100, dimension: 300) == 40)
    }

    @Test("past the edge it resists but keeps moving")
    func resists() {
        let small = RubberBand.clamp(120, to: 0...100, dimension: 300)
        let large = RubberBand.clamp(200, to: 0...100, dimension: 300)
        #expect(small > 100 && small < 120)
        #expect(large > small && large < 200)
    }

    @Test("never travels further than the dimension")
    func bounded() {
        #expect(RubberBand.offset(for: 1_000_000, dimension: 300) < 300)
        #expect(RubberBand.clamp(-1_000_000, to: 0...100, dimension: 300) > -300)
    }
}

@Suite("DecayProjection")
struct DecayProjectionTests {
    @Test("a flick projects in its direction, proportional to speed")
    func projection() {
        let slow = DecayProjection.distance(velocity: 500)
        let fast = DecayProjection.distance(velocity: 1500)
        #expect(slow > 0)
        #expect(abs(fast - 3 * slow) < 1e-9)
        #expect(DecayProjection.distance(velocity: -500) == -slow)
    }

    @Test("picks the destination the user threw toward")
    func nearest() {
        // Released near the left anchor but flicked hard to the right.
        let target = DecayProjection.nearest(of: [0, 300], position: 80, velocity: 1200)
        #expect(target == 300)
        // Same position, gentle release: stays left.
        #expect(DecayProjection.nearest(of: [0, 300], position: 80, velocity: 50) == 0)
    }
}

@Suite("ProgressFollower")
struct ProgressFollowerTests {
    @Test("never shows more than the real progress")
    func neverLeads() {
        var follower = ProgressFollower()
        let reports: [Double] = [0.1, 0.1, 0.5, 0.5, 0.52, 0.9, 0.9, 1.0]
        for actual in reports {
            for _ in 0..<10 {
                let shown = follower.update(actual: actual, deltaTime: 1.0 / 120)
                #expect(shown <= actual + 1e-12)
            }
        }
    }

    @Test("reaches the real progress smoothly")
    func converges() {
        var follower = ProgressFollower()
        var previous = 0.0
        for _ in 0..<240 {
            let shown = follower.update(actual: 0.8, deltaTime: 1.0 / 120)
            #expect(shown >= previous - 1e-12)
            previous = shown
        }
        #expect(abs(previous - 0.8) < 1e-3)
    }
}

@Suite("SpringValue")
@MainActor
struct SpringValueTests {
    @Test("animates to the target on its clock and stops")
    func reachesTarget() {
        let clock = ManualMotionClock()
        let spring = SpringValue(0, clock: clock)
        spring.animate(to: 100, preset: PatchbayMotion.fluid)
        clock.advance(by: 0.1)
        spring.update()
        #expect(spring.value > 0 && spring.value < 100)
        clock.advance(by: 5)
        spring.update()
        #expect(spring.value == 100)
        #expect(!spring.isAnimating)
    }

    @Test("grabbing mid-flight freezes without a jump")
    func stopKeepsPosition() {
        let clock = ManualMotionClock()
        let spring = SpringValue(0, clock: clock)
        spring.animate(to: 100, preset: PatchbayMotion.fluid)
        clock.advance(by: 0.08)
        spring.update()
        let shown = spring.value
        spring.stop()
        #expect(spring.value == shown)
        clock.advance(by: 1)
        spring.update()
        #expect(spring.value == shown)
    }

    @Test("retargeting keeps the current velocity")
    func retargetIsContinuous() {
        let clock = ManualMotionClock()
        let spring = SpringValue(0, clock: clock)
        spring.animate(to: 100, preset: PatchbayMotion.fluid)
        clock.advance(by: 0.05)
        spring.update()
        let velocityBefore = spring.velocity
        let valueBefore = spring.value
        spring.animate(to: -50, preset: PatchbayMotion.fluid)
        #expect(abs(spring.velocity - velocityBefore) < 1e-6)
        #expect(spring.value == valueBefore)
    }
}
