/// How dots are coloured.
public enum DotPalette: Int, CaseIterable, Sendable {
    /// One colour (the product accent).
    case mono = 0
    /// Spectral sweep across the shape, drifting over time.
    case spectrum = 1
    /// Lavender, ice and white flecks.
    case holographic = 2
}

/// A named combination of colour, light and motion-blur settings.
public struct DotLook: Sendable, Hashable {
    public var name: String
    public var palette: DotPalette
    public var streak: Double
    public var trails: Double
    public var bloom: Double
    public var twinkle: Double
    public var intensity: Double

    public init(name: String, palette: DotPalette, streak: Double, trails: Double, bloom: Double, twinkle: Double, intensity: Double) {
        self.name = name
        self.palette = palette
        self.streak = streak
        self.trails = trails
        self.bloom = bloom
        self.twinkle = twinkle
        self.intensity = intensity
    }

    /// Flat accent dots: calm states, light mode.
    public static let clean = DotLook(name: "Clean", palette: .mono, streak: 0, trails: 0, bloom: 0, twinkle: 0, intensity: 1)
    /// Rainbow dot-matrix with glow: activity, listening, data flow.
    public static let spectrum = DotLook(name: "Spectrum", palette: .spectrum, streak: 0.6, trails: 0.45, bloom: 0.9, twinkle: 0.2, intensity: 1.35)
    /// Sparkling iridescent dust: dissolves, completions.
    public static let holographic = DotLook(name: "Holo", palette: .holographic, streak: 0.5, trails: 0.6, bloom: 1.1, twinkle: 0.85, intensity: 1.5)

    public static let all: [DotLook] = [clean, spectrum, holographic]
}
