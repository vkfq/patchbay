import PBHaptics
import PBMotion
import PBRender
import SwiftUI

/// A button for consequential actions: hold it until the dot fill reaches
/// the end. Letting go early springs it back. Ticks mark the quarters.
///
/// VoiceOver activates it directly, without holding.
public struct HoldToConfirm: View {
    private let title: String
    private let doneTitle: String
    private let symbol: String
    private let duration: Double
    @Binding private var isConfirmed: Bool
    private let onConfirm: () -> Void

    @State private var progress = 0.0
    @State private var holding = false
    @State private var startedAt: Date?
    @State private var ticks: Task<Void, Never>?

    public init(
        _ title: String,
        doneTitle: String,
        symbol: String = "hand.tap.fill",
        duration: Double = 1.1,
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
        HStack(spacing: 10) {
            Image(systemName: isConfirmed ? "checkmark" : symbol)
                .contentTransition(.symbolEffect(.replace))
            Text(isConfirmed ? doneTitle : title)
                .contentTransition(.opacity)
        }
        .font(.headline)
        .foregroundStyle(isConfirmed ? Color.white : Color.primary)
        .frame(maxWidth: .infinity)
        .frame(height: 58)
        .background {
            ZStack(alignment: .leading) {
                shape.fill(Color.secondary.opacity(0.18))
                GeometryReader { geometry in
                    DitherFill(tint: PBColor.accent, pattern: .dots, cell: 5)
                        .frame(width: geometry.size.width * progress)
                }
                shape.fill(PBColor.success)
                    .opacity(isConfirmed ? 1 : 0)
            }
            .clipShape(shape)
        }
        .contentShape(shape)
        .scaleEffect(holding ? 0.97 : 1)
        .onLongPressGesture(minimumDuration: duration, maximumDistance: 40) {
            complete()
        } onPressingChanged: { pressing in
            if pressing { begin() } else { release() }
        }
        .onChange(of: isConfirmed) { _, confirmed in
            if !confirmed {
                withAnimation(PatchbayMotion.fluid.animation) { progress = 0 }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isConfirmed ? doneTitle : title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { complete() }
    }

    private func begin() {
        guard !isConfirmed else { return }
        startedAt = .now
        withAnimation(PatchbayMotion.precise.animation) { holding = true }
        withAnimation(.linear(duration: duration)) { progress = 1 }
        HapticEngine.shared.play(PatchbayHaptics.soft)
        ticks?.cancel()
        let step = duration / 4
        ticks = Task { @MainActor in
            for _ in 1...3 {
                try? await Task.sleep(for: .seconds(step))
                if Task.isCancelled { return }
                HapticEngine.shared.play(PatchbayHaptics.tick)
            }
        }
    }

    private func release() {
        ticks?.cancel()
        guard !isConfirmed else { return }
        // The gesture may report the release just before it reports success.
        if let startedAt, Date.now.timeIntervalSince(startedAt) >= duration - 0.05 { return }
        withAnimation(PatchbayMotion.fluid.animation) {
            progress = 0
            holding = false
        }
    }

    private func complete() {
        guard !isConfirmed else { return }
        ticks?.cancel()
        withAnimation(PatchbayMotion.fluid.animation) {
            isConfirmed = true
            holding = false
            progress = 1
        }
        HapticEngine.shared.play(PatchbayHaptics.success)
        onConfirm()
    }
}
