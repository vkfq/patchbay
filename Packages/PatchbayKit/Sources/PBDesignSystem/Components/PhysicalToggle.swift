import PBHaptics
import PBMotion
import SwiftUI

/// A switch with a physical knob: it follows the finger, rubber-bands past
/// the ends, can be flicked, and lands with a spring. Tapping toggles it.
///
/// VoiceOver sees a standard `Toggle`.
public struct PhysicalToggle: View {
    @Binding private var isOn: Bool
    private let title: String
    private let tint: Color

    @State private var dragProgress: Double?
    @State private var dragStart: Double = 0
    @State private var pressed = false
    @State private var sideOn: Bool?

    private let width: CGFloat = 62
    private let height: CGFloat = 36
    private let inset: CGFloat = 3

    public init(_ title: String, isOn: Binding<Bool>, tint: Color = PBColor.accent) {
        self._isOn = isOn
        self.title = title
        self.tint = tint
    }

    public var body: some View {
        let progress = dragProgress ?? (isOn ? 1 : 0)
        let shown = Self.rubberBand(progress)
        let fill = min(max(progress, 0), 1)
        let knobHeight = height - inset * 2
        let knobWidth = knobHeight + (pressed ? 8 : 0)
        let travel = width - inset * 2 - knobWidth

        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.secondary.opacity(0.22))
            Capsule()
                .fill(tint)
                .opacity(fill)
            Capsule()
                .fill(Color.white)
                .frame(width: knobWidth, height: knobHeight)
                .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                .offset(x: inset + travel * shown)
        }
        .frame(width: width, height: height)
        .contentShape(Capsule())
        .gesture(drag)
        .accessibilityRepresentation {
            Toggle(title, isOn: $isOn)
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragProgress == nil {
                    dragStart = isOn ? 1 : 0
                    sideOn = isOn
                    withAnimation(PatchbayMotion.precise.animation) { pressed = true }
                }
                let progress = dragStart + Double(value.translation.width / (width - height))
                dragProgress = progress
                let side = progress > 0.5
                if side != sideOn {
                    sideOn = side
                    HapticEngine.shared.play(PatchbayHaptics.tick)
                }
            }
            .onEnded { value in
                let target: Bool
                if abs(value.translation.width) > 4 {
                    // Flicks count: project where the knob would coast to.
                    let velocity = Double(value.velocity.width / (width - height))
                    target = (dragProgress ?? dragStart) + velocity * 0.12 > 0.5
                } else {
                    target = !isOn
                }
                let changed = target != isOn
                withAnimation(PatchbayMotion.fluid.animation) {
                    isOn = target
                    dragProgress = nil
                    pressed = false
                }
                HapticEngine.shared.play(changed ? PatchbayHaptics.rigid : PatchbayHaptics.soft)
            }
    }

    /// Past either end the knob keeps moving, but less and less.
    static func rubberBand(_ progress: Double) -> Double {
        func band(_ x: Double) -> Double { (1 - 1 / (x * 0.55 + 1)) * 0.35 }
        if progress < 0 { return -band(-progress) }
        if progress > 1 { return 1 + band(progress - 1) }
        return progress
    }
}
