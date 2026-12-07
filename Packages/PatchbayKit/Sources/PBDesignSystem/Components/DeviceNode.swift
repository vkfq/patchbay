import PBMotion
import PBRender
import SwiftUI

/// Connection state of a nearby device, as the orb shows it.
public enum DeviceNodeState: String, CaseIterable, Sendable {
    case idle, discovering, connecting, connected, failed

    public var label: String {
        switch self {
        case .idle: "Nearby"
        case .discovering: "Searching…"
        case .connecting: "Connecting…"
        case .connected: "Connected"
        case .failed: "Couldn't connect"
        }
    }
}

/// A device as a glass orb: sonar rings while searching, a light running
/// around it while connecting, a breathing glow when connected and a shake
/// when it fails. Callers play the haptics; the orb only draws.
public struct DeviceNode: View {
    private let symbol: String
    private let name: String
    private let state: DeviceNodeState
    private let size: CGFloat
    private let showsLabel: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shakes = 0

    public init(symbol: String, name: String, state: DeviceNodeState, size: CGFloat = 84, showsLabel: Bool = true) {
        self.symbol = symbol
        self.name = name
        self.state = state
        self.size = size
        self.showsLabel = showsLabel
    }

    private var tint: Color {
        switch state {
        case .idle: Color.secondary
        case .discovering: PBColor.info
        case .connecting: PBColor.accent
        case .connected: PBColor.success
        case .failed: PBColor.error
        }
    }

    private var animating: Bool {
        state == .discovering || state == .connecting || state == .connected
    }

    public var body: some View {
        VStack(spacing: 10) {
            TimelineView(.animation(paused: !animating)) { timeline in
                orb(time: timeline.date.timeIntervalSinceReferenceDate)
            }
            .frame(width: size * 1.9, height: size * 1.9)
            .keyframeAnimator(initialValue: CGFloat.zero, trigger: shakes) { content, x in
                content.offset(x: x)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(-9, duration: 0.06)
                    CubicKeyframe(8, duration: 0.07)
                    CubicKeyframe(-5, duration: 0.07)
                    CubicKeyframe(3, duration: 0.07)
                    SpringKeyframe(0, duration: 0.25, spring: .snappy)
                }
            }

            if showsLabel {
                VStack(spacing: 2) {
                    Text(name)
                        .font(.pb(.subheadline, .medium))
                    Text(state.label)
                        .font(.pb(.caption))
                        .foregroundStyle(state == .idle ? Color.secondary : tint)
                        .contentTransition(.opacity)
                }
            }
        }
        .animation(PatchbayMotion.fluid.animation, value: state)
        .onChange(of: state) { _, new in
            if new == .failed && !reduceMotion { shakes += 1 }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(state.label)
    }

    @ViewBuilder
    private func orb(time: TimeInterval) -> some View {
        let glow: Double = switch state {
        case .connected: 0.42 + 0.12 * sin(time * 2.2)
        case .failed: 0.4
        case .connecting: 0.25
        default: 0
        }

        ZStack {
            if state == .discovering && !reduceMotion {
                ForEach(0..<3, id: \.self) { ring in
                    let phase = (time / 2.4 + Double(ring) / 3).truncatingRemainder(dividingBy: 1)
                    Circle()
                        .stroke(PBColor.info.opacity(0.6 * (1 - phase)), lineWidth: 1.5)
                        .frame(width: size, height: size)
                        .scaleEffect(1 + phase * 0.85)
                }
            }

            Circle()
                .fill(tint.opacity(glow))
                .frame(width: size * 1.1, height: size * 1.1)
                .blur(radius: size * 0.22)

            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .medium))
                .foregroundStyle(state == .idle ? Color.primary : tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .glassEffect(.regular, in: .circle)

            // Connecting: a light orbits on a faint track outside the orb,
            // surging and easing a little instead of turning like a motor.
            let ring = size * 1.32
            let connecting = state == .connecting && !reduceMotion
            Circle()
                .stroke(tint.opacity(connecting ? 0.16 : 0), lineWidth: 1)
                .frame(width: ring, height: ring)
                .pbRimLight(
                    color: connecting ? tint : .clear,
                    cornerRadius: ring / 2,
                    phase: time / 1.5 + 0.07 * sin(time * 1.9) + 0.03 * sin(time * 4.3),
                    spread: 0.4,
                    width: 1.8,
                    haloRoom: size * 0.24
                )
        }
    }
}
