import Foundation
import PBHaptics
import PBMotion
import PBRender
import SwiftUI

/// A button for consequential actions: hold it until the dots reach the end.
///
/// It behaves like stretching an elastic: the fill rushes at first and gets
/// slower the further it goes, the button sinks and strains near the end,
/// and haptic ticks come faster and harder. Letting go early hands the
/// current position and speed to a real spring that snaps it back.
///
/// VoiceOver activates it directly, without holding.
public struct HoldToConfirm: View {
    private enum Motion: Equatable {
        case idle
        case holding(start: Date)
        case releasing(start: Date, spring: SpringSolver)
        case done
    }

    private let title: String
    private let doneTitle: String
    private let symbol: String
    private let duration: Double
    @Binding private var isConfirmed: Bool
    private let onConfirm: () -> Void

    @State private var motion: Motion = .idle
    @State private var completions = 0
    @State private var choreography: Task<Void, Never>?

    /// How hard the elastic pulls back as it stretches (1 = linear).
    private static let resistance = 2.3
    /// Snap-back spring: a little looser than `fluid`, so it overshoots.
    private static let snapBack = SpringParameters(response: 0.42, dampingRatio: 0.58)

    public init(
        _ title: String,
        doneTitle: String,
        symbol: String = "hand.tap.fill",
        duration: Double = 1.3,
        isConfirmed: Binding<Bool>,
        onConfirm: @escaping () -> Void = {}
    ) {
        self.title = title
        self.doneTitle = doneTitle
        self.symbol = symbol
        self.duration = duration
        self._isConfirmed = isConfirmed
        self.onConfirm = onConfirm
    }

    public var body: some View {
        let shape = Capsule()
        TimelineView(.animation(paused: isStatic)) { timeline in
            let now = timeline.date
            let fill = progress(at: now)
            let depth = motion == .done ? 0 : min(max(fill, 0), 1)

            HStack(spacing: 10) {
                Image(systemName: isConfirmed ? "checkmark" : symbol)
                    .contentTransition(.symbolEffect(.replace))
                Text(isConfirmed ? doneTitle : title)
                    .contentTransition(.opacity)
            }
            .font(.pb(.headline))
            .foregroundStyle(isConfirmed ? Color.white : Color.primary)
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background {
                ZStack {
                    shape.fill(Color.secondary.opacity(0.16))
                    DitherFill(tint: PBColor.accent, pattern: .dots, cell: 5, fill: max(fill, 0))
                    shape.fill(PBColor.success)
                        .opacity(isConfirmed ? 1 : 0)
                }
                .clipShape(shape)
            }
            .scaleEffect(CGFloat(1 - 0.05 * depth))
            .offset(x: strain(depth: depth, at: now))
        }
        .keyframeAnimator(initialValue: CGFloat(1), trigger: completions) { content, scale in
            content.scaleEffect(scale)
        } keyframes: { _ in
            KeyframeTrack {
                SpringKeyframe(1.05, duration: 0.12, spring: .snappy)
                SpringKeyframe(1.0, duration: 0.5, spring: .bouncy)
            }
        }
        .contentShape(shape)
        .onLongPressGesture(minimumDuration: duration, maximumDistance: 40) {
            complete()
        } onPressingChanged: { pressing in
            if pressing { begin() } else { release() }
        }
        .onChange(of: isConfirmed) { _, confirmed in
            if !confirmed, motion == .done { snapBack(from: 1, velocity: 0) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isConfirmed ? doneTitle : title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { complete() }
    }

    // MARK: Physics

    private var isStatic: Bool {
        switch motion {
        case .idle, .done: true
        case .holding, .releasing: false
        }
    }

    private func progress(at date: Date) -> Double {
        switch motion {
        case .idle: 0
        case .holding(let start): Self.stretch(date.timeIntervalSince(start) / duration)
        case .releasing(let start, let spring): spring.value(at: date.timeIntervalSince(start), target: 0)
        case .done: 1
        }
    }

    /// Fill reached after `u` of the hold (0…1): fast at first, then each
    /// step costs more, like pulling an elastic.
    static func stretch(_ u: Double) -> Double {
        1 - pow(1 - min(max(u, 0), 1), resistance)
    }

    /// Fill speed per second at `u` of the hold.
    private func stretchVelocity(_ u: Double) -> Double {
        Self.resistance * pow(1 - min(max(u, 0), 1), Self.resistance - 1) / duration
    }

    /// Hold time (0…1) at which the fill reaches `progress`.
    private static func time(for progress: Double) -> Double {
        1 - pow(1 - progress, 1 / resistance)
    }

    /// A faint, irregular tremor that only shows under high tension.
    private func strain(depth: Double, at date: Date) -> CGFloat {
        guard case .holding = motion else { return 0 }
        let t = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000)
        let shake = sin(t * 47 + sin(t * 13) * 2) * 0.7 + sin(t * 71) * 0.3
        return CGFloat(pow(depth, 4) * 1.4 * shake)
    }

    // MARK: Phases

    private func begin() {
        guard !isConfirmed else { return }
        let start = Date.now
        // Grabbing it mid snap-back catches it where it is.
        let caught = max(progress(at: start), 0)
        let offset = Self.time(for: min(caught, 0.95)) * duration
        motion = .holding(start: start.addingTimeInterval(-offset))
        HapticEngine.shared.play(PatchbayHaptics.soft)
        scheduleTensionTicks(after: caught, elapsed: offset)
    }

    private func release() {
        choreography?.cancel()
        guard case .holding(let start) = motion, !isConfirmed else { return }
        let u = Date.now.timeIntervalSince(start) / duration
        // The gesture may report the release just before it reports success.
        if u >= 1 - 0.05 / duration { return }
        snapBack(from: Self.stretch(u), velocity: stretchVelocity(u))
        HapticEngine.shared.play(PatchbayHaptics.soft)
    }

    private func snapBack(from value: Double, velocity: Double) {
        let spring = SpringSolver(parameters: Self.snapBack, from: value, to: 0, initialVelocity: velocity)
        let start = Date.now
        motion = .releasing(start: start, spring: spring)
        choreography?.cancel()
        choreography = Task { @MainActor in
            try? await Task.sleep(for: .seconds(spring.settlingTime()))
            guard !Task.isCancelled, motion == .releasing(start: start, spring: spring) else { return }
            motion = .idle
        }
    }

    private func complete() {
        guard !isConfirmed else { return }
        choreography?.cancel()
        motion = .done
        completions += 1
        withAnimation(PatchbayMotion.fluid.animation) { isConfirmed = true }
        HapticEngine.shared.play(PatchbayHaptics.success)
        onConfirm()
    }

    /// Ticks at fixed fill levels: since the fill slows down, they arrive
    /// further apart in time while getting stronger, like rising tension.
    private func scheduleTensionTicks(after caught: Double, elapsed: Double) {
        let levels: [(progress: Double, intensity: Double, sharpness: Double)] = [
            (0.30, 0.30, 0.40), (0.55, 0.40, 0.50), (0.72, 0.52, 0.60),
            (0.84, 0.64, 0.72), (0.92, 0.78, 0.84), (0.97, 0.92, 0.95),
        ]
        let duration = self.duration
        choreography?.cancel()
        choreography = Task { @MainActor in
            var clock = elapsed
            for (index, level) in levels.enumerated() where level.progress > caught {
                let at = Self.time(for: level.progress) * duration
                try? await Task.sleep(for: .seconds(max(at - clock, 0)))
                if Task.isCancelled { return }
                clock = at
                HapticEngine.shared.play(HapticCue(
                    name: "hold.tension.\(index)",
                    events: [.transient(intensity: level.intensity, sharpness: level.sharpness)]
                ))
            }
        }
    }
}
