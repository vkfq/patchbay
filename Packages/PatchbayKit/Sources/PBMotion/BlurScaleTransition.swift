import SwiftUI

/// PATCHBAY's default enter/exit: content comes into focus out of a blur
/// while growing from slightly smaller, instead of a plain fade or slide.
///
/// With Reduce Motion on, the scale and offset are dropped; only the blur
/// and fade remain, so nothing moves.
public struct BlurScaleTransition: Transition {
    public var blur: CGFloat
    public var scale: CGFloat
    public var offset: CGSize

    public init(blur: CGFloat = 10, scale: CGFloat = 0.92, offset: CGSize = .zero) {
        self.blur = blur
        self.scale = scale
        self.offset = offset
    }

    public func body(content: Content, phase: TransitionPhase) -> some View {
        content.modifier(BlurScaleEffect(active: !phase.isIdentity, blur: blur, scale: scale, offset: offset))
    }
}

private struct BlurScaleEffect: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let active: Bool
    let blur: CGFloat
    let scale: CGFloat
    let offset: CGSize

    func body(content: Content) -> some View {
        let moves = active && !reduceMotion
        content
            .blur(radius: active ? blur : 0)
            .scaleEffect(moves ? scale : 1)
            .offset(moves ? offset : .zero)
            .opacity(active ? 0 : 1)
    }
}

public extension Transition where Self == BlurScaleTransition {
    /// Focus in from a blur, growing from 92 %.
    static var pbBlurScale: BlurScaleTransition { BlurScaleTransition() }

    static func pbBlurScale(blur: CGFloat = 10, scale: CGFloat = 0.92, y: CGFloat = 0) -> BlurScaleTransition {
        BlurScaleTransition(blur: blur, scale: scale, offset: CGSize(width: 0, height: y))
    }
}

/// Delays for items that enter one after another.
public enum Stagger {
    /// Delay of the item at `index`: `initial + index × step`.
    public static func delay(_ index: Double, step: Double = 0.035, initial: Double = 0) -> Double {
        initial + max(index, 0) * step
    }
}
