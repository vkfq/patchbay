import Foundation
import PBFoundation
import PBHaptics
import SwiftUI

/// One moment of a choreography: a state change (optionally animated) or a
/// haptic, at a time measured from the start of the sheet.
public struct Beat {
    public enum Kind {
        case action(animation: Animation?, perform: @MainActor () -> Void)
        case haptic(HapticCue)
    }

    public let time: TimeInterval
    public let kind: Kind

    /// Runs `perform` at `time`, inside `withAnimation(animation)` if given.
    public static func at(
        _ time: TimeInterval,
        animation: Animation? = nil,
        _ perform: @escaping @MainActor () -> Void
    ) -> Beat {
        Beat(time: time, kind: .action(animation: animation, perform: perform))
    }

    /// Plays `haptic` at `time`.
    public static func at(_ time: TimeInterval, haptic: HapticCue) -> Beat {
        Beat(time: time, kind: .haptic(haptic))
    }
}

@resultBuilder
public enum CueSheetBuilder {
    public static func buildExpression(_ beat: Beat) -> [Beat] { [beat] }
    public static func buildBlock(_ parts: [Beat]...) -> [Beat] { parts.flatMap { $0 } }
    public static func buildOptional(_ part: [Beat]?) -> [Beat] { part ?? [] }
    public static func buildEither(first: [Beat]) -> [Beat] { first }
    public static func buildEither(second: [Beat]) -> [Beat] { second }
    public static func buildArray(_ parts: [[Beat]]) -> [Beat] { parts.flatMap { $0 } }
}

/// A score for one choreographed moment (a transfer leaving, a device
/// connecting): what changes, what you feel, and exactly when.
///
/// Beats at the same time run in the order they are written.
public struct CueSheet {
    public let name: String
    public let beats: [Beat]

    public init(_ name: String, @CueSheetBuilder _ beats: () -> [Beat]) {
        self.name = name
        self.beats = beats()
            .enumerated()
            .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
            .map(\.element)
    }

    /// Time of the last beat.
    public var duration: TimeInterval { beats.last?.time ?? 0 }
}

/// Plays cue sheets frame by frame on a `MotionClock`.
///
/// Beats fire on the display frame they fall in, so visual changes never
/// drift the way chained `Task.sleep` calls do. Haptics are handed to Core
/// Haptics slightly ahead of time with the exact remaining delay, so they
/// land on the visual beat instead of up to a frame late.
@MainActor
@Observable
public final class Choreographer {
    public private(set) var isPlaying = false
    public private(set) var sheetName: String?
    /// Time since the current sheet started (updated every frame).
    public private(set) var elapsed: TimeInterval = 0

    /// How early haptics are scheduled on the haptic engine's clock.
    @ObservationIgnored public var hapticLookahead: TimeInterval = 0.025

    @ObservationIgnored private let clock: any MotionClock
    @ObservationIgnored private let playHaptic: @MainActor (HapticCue, TimeInterval) -> Void
    @ObservationIgnored private let drivesItself: Bool
    @ObservationIgnored private var driver: FrameDriver?
    @ObservationIgnored private var sheet: CueSheet?
    @ObservationIgnored private var start: TimeInterval = 0
    @ObservationIgnored private var next = 0
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var completion: (@MainActor () -> Void)?

    /// - Parameters:
    ///   - clock: time source; a `ScaledMotionClock` gives slow motion.
    ///   - haptics: plays a cue after a delay; defaults to `HapticEngine`.
    ///   - drivesItself: run on display frames. Tests pass `false` and call
    ///     `tick()` after moving a manual clock.
    public init(
        clock: any MotionClock = SystemMotionClock(),
        haptics: (@MainActor (HapticCue, TimeInterval) -> Void)? = nil,
        drivesItself: Bool = true
    ) {
        self.clock = clock
        self.playHaptic = haptics ?? { cue, delay in HapticEngine.shared.play(cue, after: delay) }
        self.drivesItself = drivesItself
    }

    /// Starts `sheet`, replacing whatever was playing. Beats at time 0 run
    /// immediately, in this call.
    public func play(_ sheet: CueSheet, completion: (@MainActor () -> Void)? = nil) {
        cancel()
        generation += 1
        self.sheet = sheet
        self.completion = completion
        start = clock.now
        next = 0
        elapsed = 0
        sheetName = sheet.name
        isPlaying = true
        tick()
        if isPlaying, drivesItself {
            if driver == nil {
                driver = FrameDriver { [weak self] _ in self?.tick() }
            }
            driver?.start()
        }
    }

    /// Stops the current sheet; beats not yet reached never run.
    public func cancel() {
        driver?.stop()
        sheet = nil
        completion = nil
        isPlaying = false
        sheetName = nil
    }

    /// Fires every beat that is due. Called once per frame.
    func tick() {
        guard let sheet else { return }
        let now = clock.now - start
        elapsed = now
        let current = generation

        while next < sheet.beats.count {
            let beat = sheet.beats[next]
            let lead: TimeInterval
            if case .haptic = beat.kind { lead = hapticLookahead } else { lead = 0 }
            // Clock values are large (host time), so `now` carries rounding
            // error; without the tolerance a beat can slip a whole frame.
            guard beat.time <= now + lead + 1e-6 else { break }
            next += 1
            fire(beat, now: now)
            // A beat may cancel the sheet or start another one.
            guard current == generation, self.sheet != nil else { return }
        }

        if next >= sheet.beats.count { finish() }
    }

    private func fire(_ beat: Beat, now: TimeInterval) {
        switch beat.kind {
        case .haptic(let cue):
            playHaptic(cue, max(0, beat.time - now))
        case .action(let animation, let perform):
            if let animation {
                withAnimation(animation) { perform() }
            } else {
                perform()
            }
        }
    }

    private func finish() {
        driver?.stop()
        let completion = completion
        self.completion = nil
        sheet = nil
        isPlaying = false
        completion?()
    }
}
