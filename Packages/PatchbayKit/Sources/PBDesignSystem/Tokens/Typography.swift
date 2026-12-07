import CoreText
import SwiftUI
import UIKit

/// Weights shipped with the app (static Geist and Geist Mono files).
public enum PBFontWeight: String, Sendable, CaseIterable {
    case regular = "Regular"
    case medium = "Medium"
    case semibold = "SemiBold"
    case bold = "Bold"
}

/// PATCHBAY typography: Geist for text, Geist Mono for technical data
/// (sizes, speeds, identifiers). Fonts are bundled in this package under
/// SIL OFL 1.1 (see Fonts/OFL.txt) and scale with Dynamic Type.
public enum PBTypography {
    /// Registers the bundled fonts with the process. Call once at launch,
    /// before any view uses them; later calls do nothing.
    @MainActor
    public static func registerFonts() {
        guard !registered else { return }
        registered = true
        let urls = Bundle.module.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts")
            ?? Bundle.module.urls(forResourcesWithExtension: "ttf", subdirectory: nil)
            ?? []
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        applyNavigationBarAppearance()
    }

    @MainActor private static var registered = false

    /// UIKit chrome (navigation titles) can't take SwiftUI fonts.
    @MainActor
    private static func applyNavigationBarAppearance() {
        let bar = UINavigationBar.appearance()
        if let large = UIFont(name: postScriptName(.bold, mono: false), size: 34) {
            bar.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large)]
        }
        if let inline = UIFont(name: postScriptName(.semibold, mono: false), size: 17) {
            bar.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: inline)]
        }
    }

    static func postScriptName(_ weight: PBFontWeight, mono: Bool) -> String {
        (mono ? "GeistMono-" : "Geist-") + weight.rawValue
    }

    /// Default point size and weight of each text style (iOS defaults at
    /// the Large content size; Dynamic Type scales from there).
    static func metrics(_ style: Font.TextStyle) -> (size: CGFloat, weight: PBFontWeight) {
        switch style {
        case .largeTitle: (34, .bold)
        case .title: (28, .semibold)
        case .title2: (22, .semibold)
        case .title3: (20, .medium)
        case .headline: (17, .semibold)
        case .callout: (16, .regular)
        case .subheadline: (15, .regular)
        case .footnote: (13, .regular)
        case .caption: (12, .regular)
        case .caption2: (11, .regular)
        default: (17, .regular)
        }
    }
}

public extension Font {
    /// Geist at a text style's size, scaling with Dynamic Type.
    static func pb(_ style: Font.TextStyle = .body, _ weight: PBFontWeight? = nil) -> Font {
        let metrics = PBTypography.metrics(style)
        return .custom(PBTypography.postScriptName(weight ?? metrics.weight, mono: false), size: metrics.size, relativeTo: style)
    }

    /// Geist at an explicit size, scaling relative to `style`.
    static func pb(size: CGFloat, _ weight: PBFontWeight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(PBTypography.postScriptName(weight, mono: false), size: size, relativeTo: style)
    }

    /// Geist Mono for numbers, sizes and identifiers.
    static func pbMono(_ style: Font.TextStyle = .body, _ weight: PBFontWeight = .regular) -> Font {
        .custom(PBTypography.postScriptName(weight, mono: true), size: PBTypography.metrics(style).size, relativeTo: style)
    }

    static func pbMono(size: CGFloat, _ weight: PBFontWeight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(PBTypography.postScriptName(weight, mono: true), size: size, relativeTo: style)
    }
}
