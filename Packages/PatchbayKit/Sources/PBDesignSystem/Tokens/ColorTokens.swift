import SwiftUI
import UIKit

/// Semantic colors from the specification (§01 Paleta de cores).
///
/// Neutral ramps (Porcelain, Obsidian, Graphite…) have no hex values in the
/// spec yet; they are defined with the design direction in M2.
public enum PBColor {
    public static let success = Color(light: 0x27865C, dark: 0x64D6A0)
    public static let warning = Color(light: 0xB77925, dark: 0xF1BC69)
    public static let error = Color(light: 0xC54E58, dark: 0xFF7885)
    /// Primary product color.
    public static let accent = Color(light: 0x795DDE, dark: 0xA78BFA)
    /// Connections and data flow.
    public static let info = Color(light: 0x4D9ED8, dark: 0x69C9EF)
}

extension Color {
    /// A color that resolves per appearance.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(rgb: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: alpha
        )
    }
}
