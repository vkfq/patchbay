import Foundation
import QuartzCore
import Synchronization

/// The single time source for motion, rendering and haptics.
///
/// Every engine reads time from a `MotionClock` instead of calling
/// `CACurrentMediaTime()` directly. That gives the Motion Playground slow
/// motion, pause and frame-by-frame scrubbing, and gives tests a
/// deterministic timeline.
public protocol MotionClock: Sendable {
    /// Current time on the motion timeline, in seconds.
    var now: TimeInterval { get }
}

/// Host time, as used by Core Animation and display links.
public struct SystemMotionClock: MotionClock {
    public init() {}

    public var now: TimeInterval { CACurrentMediaTime() }
}

/// A clock that only moves when told to. Intended for tests and for
/// frame-by-frame scrubbing.
public final class ManualMotionClock: MotionClock {
    private let time: Mutex<TimeInterval>

    public init(start: TimeInterval = 0) {
        time = Mutex(start)
    }

    public var now: TimeInterval {
        time.withLock { $0 }
    }

    public func advance(by delta: TimeInterval) {
        time.withLock { $0 += delta }
    }

    public func set(_ value: TimeInterval) {
        time.withLock { $0 = value }
    }
}

/// Wraps another clock and plays it back at a variable rate.
///
/// A rate of `0` pauses the timeline, `0.1` is 10× slow motion. Changing the
/// rate never makes time jump: the scaled time is re-anchored at the moment
/// of the change.
public final class ScaledMotionClock: MotionClock {
    private struct State {
        var anchorSource: TimeInterval
        var anchorScaled: TimeInterval
        var rate: Double
    }

    private let source: any MotionClock
    private let state: Mutex<State>

    public init(source: any MotionClock = SystemMotionClock(), rate: Double = 1) {
        self.source = source
        let start = source.now
        state = Mutex(State(anchorSource: start, anchorScaled: start, rate: max(0, rate)))
    }

    public var now: TimeInterval {
        let sourceNow = source.now
        return state.withLock { state in
            state.anchorScaled + (sourceNow - state.anchorSource) * state.rate
        }
    }

    public var rate: Double {
        state.withLock { $0.rate }
    }

    public func setRate(_ newRate: Double) {
        let sourceNow = source.now
        state.withLock { state in
            state.anchorScaled += (sourceNow - state.anchorSource) * state.rate
            state.anchorSource = sourceNow
            state.rate = max(0, newRate)
        }
    }
}
