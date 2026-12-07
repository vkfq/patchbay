import PBHaptics
import PBMotion
import PBRender
import SwiftUI

/// One category of a transfer: what share of the bytes it is and how it
/// looks in the mosaic.
public struct MosaicSegment: Identifiable, Sendable {
    public let name: String
    public let share: Double
    public let color: Color
    public let pattern: DitherPattern
    public var id: String { name }

    public init(name: String, share: Double, color: Color, pattern: DitherPattern) {
        self.name = name
        self.share = share
        self.color = color
        self.pattern = pattern
    }
}

/// Transfer progress as a strip of dot textures, one per category, filling
/// left to right. Tapping a segment focuses it; a failure turns the whole
/// strip into flickering error noise.
public struct TransferMosaic: View {
    private let segments: [MosaicSegment]
    private let progress: Double
    private let failed: Bool
    @Binding private var focused: String?

    public init(segments: [MosaicSegment], progress: Double, failed: Bool = false, focused: Binding<String?>) {
        self.segments = segments
        self.progress = progress
        self.failed = failed
        self._focused = focused
    }

    public var body: some View {
        let total = max(segments.reduce(0) { $0 + $1.share }, 0.0001)
        let gaps = CGFloat(max(segments.count - 1, 0)) * 3
        GeometryReader { geometry in
            HStack(spacing: 3) {
                ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                    let share = segment.share / total
                    let start = segments.prefix(index).reduce(0) { $0 + $1.share } / total
                    let local = min(max((progress - start) / share, 0), 1)
                    DitherFill(
                        tint: failed ? PBColor.error : segment.color,
                        pattern: failed ? .noise : segment.pattern,
                        cell: 5,
                        fill: local,
                        emphasis: focused == nil || focused == segment.name ? 1 : 0.3
                    )
                    .frame(width: max(0, (geometry.size.width - gaps) * share))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(PatchbayMotion.precise.animation) {
                            focused = focused == segment.name ? nil : segment.name
                        }
                        HapticEngine.shared.play(PatchbayHaptics.tick)
                    }
                }
            }
        }
        .frame(height: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Transfer progress")
        .accessibilityValue(failed ? "Failed" : "\(Int(progress * 100)) percent")
    }
}
