import CoreGraphics
import Foundation

/// Arc-length parametrisation of a rounded rectangle's outline, so effects
/// can travel around a card at constant speed and loop without a jump.
public enum RoundedRectPath {
    /// Total outline length.
    public static func perimeter(size: CGSize, cornerRadius: CGFloat) -> CGFloat {
        let (ix, iy, r) = insets(size: size, cornerRadius: cornerRadius)
        return 4 * ix + 4 * iy + 2 * .pi * r
    }

    /// Point on the outline at `fraction` (any real number; wraps every 1),
    /// relative to the rectangle's centre, y down, clockwise, starting at
    /// the top of the right edge.
    public static func point(at fraction: Double, size: CGSize, cornerRadius: CGFloat) -> CGPoint {
        let (ix, iy, r) = insets(size: size, cornerRadius: cornerRadius)
        let hw = size.width / 2
        let hh = size.height / 2
        let arc = .pi * r / 2
        let wrapped = fraction - floor(fraction)
        var s = CGFloat(wrapped) * perimeter(size: size, cornerRadius: cornerRadius)

        // Right edge, going down.
        if s <= 2 * iy { return CGPoint(x: hw, y: -iy + s) }
        s -= 2 * iy
        // Bottom-right corner.
        if s <= arc { return corner(CGPoint(x: ix, y: iy), r, s / max(r, 0.0001)) }
        s -= arc
        // Bottom edge, going left.
        if s <= 2 * ix { return CGPoint(x: ix - s, y: hh) }
        s -= 2 * ix
        // Bottom-left corner.
        if s <= arc { return corner(CGPoint(x: -ix, y: iy), r, .pi / 2 + s / max(r, 0.0001)) }
        s -= arc
        // Left edge, going up.
        if s <= 2 * iy { return CGPoint(x: -hw, y: iy - s) }
        s -= 2 * iy
        // Top-left corner.
        if s <= arc { return corner(CGPoint(x: -ix, y: -iy), r, .pi + s / max(r, 0.0001)) }
        s -= arc
        // Top edge, going right.
        if s <= 2 * ix { return CGPoint(x: -ix + s, y: -hh) }
        s -= 2 * ix
        // Top-right corner.
        return corner(CGPoint(x: ix, y: -iy), r, 1.5 * .pi + min(s, arc) / max(r, 0.0001))
    }

    private static func insets(size: CGSize, cornerRadius: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
        let r = max(0, min(cornerRadius, size.width / 2, size.height / 2))
        return (size.width / 2 - r, size.height / 2 - r, r)
    }

    private static func corner(_ center: CGPoint, _ radius: CGFloat, _ angle: CGFloat) -> CGPoint {
        CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    }
}
