import Testing
import UIKit
@testable import PBDesignSystem

@Suite("Typography")
@MainActor
struct TypographyTests {
    @Test("every Geist weight is bundled and loads after registration")
    func fontsRegister() {
        PBTypography.registerFonts()
        for mono in [false, true] {
            for weight in PBFontWeight.allCases {
                let name = PBTypography.postScriptName(weight, mono: mono)
                #expect(UIFont(name: name, size: 17) != nil, "missing \(name)")
            }
        }
    }

    @Test("registering twice is harmless")
    func idempotent() {
        PBTypography.registerFonts()
        PBTypography.registerFonts()
        #expect(UIFont(name: "Geist-Regular", size: 12) != nil)
    }
}
