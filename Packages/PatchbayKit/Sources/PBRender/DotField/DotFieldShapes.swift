import CoreGraphics
import UIKit

/// Something a DotField can draw itself as.
public enum DotShape: Hashable, Sendable {
    /// An SF Symbol, e.g. `"sun.max.fill"`.
    case symbol(String)
    /// A line of text.
    case text(String)
    /// A ring, useful as a neutral "device" silhouette.
    case ring
}

/// Turns shapes into home positions on a regular grid (the dot-matrix look).
public enum DotFieldShapes {
    /// Samples `shape` inside a square of `side` points centred on the
    /// origin, one dot every `spacing` points where the shape is opaque.
    /// Returned coordinates are points, origin at the centre, y down.
    @MainActor
    public static func points(for shape: DotShape, side: CGFloat, spacing: CGFloat) -> [SIMD2<Float>] {
        let size = max(Int(side.rounded()), 8)
        let spacing = max(spacing, 1)
        guard let mask = alphaMask(for: shape, size: size) else { return [] }

        var points: [SIMD2<Float>] = []
        let half = CGFloat(size) / 2
        var y = spacing / 2
        while y < CGFloat(size) {
            var x = spacing / 2
            while x < CGFloat(size) {
                let index = Int(y) * size + Int(x)
                if mask[index] > 127 {
                    points.append(SIMD2(Float(x - half), Float(y - half)))
                }
                x += spacing
            }
            y += spacing
        }
        return points
    }

    /// Renders the shape at 1 pixel per point and returns its alpha channel.
    @MainActor
    static func alphaMask(for shape: DotShape, size: Int) -> [UInt8]? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { _ in
            draw(shape, in: bounds)
        }
        guard let cgImage = image.cgImage else { return nil }

        var pixels = [UInt8](repeating: 0, count: size * size)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
            ) else { return false }
            context.draw(cgImage, in: bounds)
            return true
        }
        return drawn ? pixels : nil
    }

    @MainActor
    private static func draw(_ shape: DotShape, in bounds: CGRect) {
        switch shape {
        case let .symbol(name):
            let configuration = UIImage.SymbolConfiguration(pointSize: bounds.height * 0.7, weight: .bold)
            guard let symbol = UIImage(systemName: name, withConfiguration: configuration)?
                .withTintColor(.black, renderingMode: .alwaysOriginal) else { return }
            let fit = aspectFit(symbol.size, in: bounds.insetBy(dx: bounds.width * 0.08, dy: bounds.height * 0.08))
            symbol.draw(in: fit)

        case let .text(string):
            let fontSize = bounds.width / CGFloat(max(string.count, 1)) * 1.2
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .heavy),
                .foregroundColor: UIColor.black,
            ]
            let text = NSAttributedString(string: string, attributes: attributes)
            let textSize = text.size()
            text.draw(at: CGPoint(x: bounds.midX - textSize.width / 2, y: bounds.midY - textSize.height / 2))

        case .ring:
            let inset = bounds.width * 0.14
            let path = UIBezierPath(ovalIn: bounds.insetBy(dx: inset, dy: inset))
            path.lineWidth = bounds.width * 0.1
            UIColor.black.setStroke()
            path.stroke()
        }
    }

    private static func aspectFit(_ size: CGSize, in rect: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return rect }
        let scale = min(rect.width / size.width, rect.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(x: rect.midX - fitted.width / 2, y: rect.midY - fitted.height / 2, width: fitted.width, height: fitted.height)
    }
}
