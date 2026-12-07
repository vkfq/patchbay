import SwiftUI

/// Category textures for dot mosaics (shader `pbDither`).
public enum DitherPattern: Int, CaseIterable, Sendable {
    case dots = 0
    case diagonal = 1
    case checker = 2
    case cross = 3
    /// Flickering noise: the error state.
    case noise = 4
}

public extension View {
    /// Comet of light travelling around a rounded-rectangle card.
    ///
    /// - Parameters:
    ///   - phase: head position as a fraction of the perimeter, clockwise
    ///     from the top of the right edge. It wraps, so drive it with an
    ///     ever-increasing value (`time / period`) for a seamless loop at
    ///     constant speed.
    ///   - spread: tail length as a fraction of the perimeter; `1` or more
    ///     lights the whole ring.
    func pbRimLight(
        color: Color,
        cornerRadius: CGFloat,
        phase: Double,
        spread: Double = 0.35,
        width: CGFloat = 1.6,
        haloRoom: CGFloat = 28
    ) -> some View {
        let head = phase - phase.rounded(.down)
        // The shader needs the halo's full size: `visualEffect` reports the
        // frame of the view it is attached to, so it goes on the rectangle
        // *before* the negative padding grows it past the card. (Attached
        // after, it saw only the card's size and drew the light inset by
        // `haloRoom`, over the card's content.)
        return overlay {
            Rectangle()
                .visualEffect { content, proxy in
                    content.colorEffect(PBShaders.library.pbRimLight(
                        .float2(proxy.size),
                        .float2(CGSize(width: proxy.size.width - haloRoom * 2, height: proxy.size.height - haloRoom * 2)),
                        .float(cornerRadius),
                        .color(color),
                        .float(head),
                        .float(spread),
                        .float(width)
                    ))
                }
                .padding(-haloRoom)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// Diagonal holographic band crossing the view; `progress` 0 → 1.
    func pbHoloSweep(progress: Double, cell: CGFloat = 5) -> some View {
        visualEffect { content, proxy in
            content.layerEffect(
                PBShaders.library.pbHoloSweep(.float2(proxy.size), .float(progress), .float(cell)),
                maxSampleOffset: CGSize(width: 6, height: 0),
                isEnabled: progress > 0 && progress < 1
            )
        }
    }

    /// Ripple from `origin`, `elapsed` seconds after the impact.
    func pbRipple(origin: CGPoint, elapsed: TimeInterval, amplitude: CGFloat = 10) -> some View {
        distortionEffect(
            PBShaders.library.pbRipple(
                .float2(origin),
                .float(elapsed),
                .float(amplitude),
                .float(16),
                .float(7),
                .float(1100)
            ),
            maxSampleOffset: CGSize(width: amplitude, height: amplitude),
            isEnabled: elapsed > 0 && elapsed < 2
        )
    }
}

/// A rectangle filled with an animated dot texture.
public struct DitherFill: View {
    let tint: Color
    let pattern: DitherPattern
    let cell: CGFloat
    let fill: Double
    let emphasis: Double

    public init(tint: Color, pattern: DitherPattern, cell: CGFloat = 5, fill: Double = 1, emphasis: Double = 1) {
        self.tint = tint
        self.pattern = pattern
        self.cell = cell
        self.fill = fill
        self.emphasis = emphasis
    }

    public var body: some View {
        TimelineView(.animation) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
            Rectangle()
                .visualEffect { content, proxy in
                    content.colorEffect(PBShaders.library.pbDither(
                        .float2(proxy.size),
                        .color(tint),
                        .float(cell),
                        .float(Float(pattern.rawValue)),
                        .float(fill),
                        .float(time),
                        .float(emphasis)
                    ))
                }
        }
        .accessibilityHidden(true)
    }
}
