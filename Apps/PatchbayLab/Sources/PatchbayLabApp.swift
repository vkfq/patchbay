import PBDesignSystem
import SwiftUI

/// PATCHBAY LAB / 001 — Motion Playground.
/// Internal development tool; never shipped to users.
@main
struct PatchbayLabApp: App {
    init() {
        PBTypography.registerFonts()
    }

    var body: some Scene {
        WindowGroup {
            LabHomeView()
                .font(.pb())
                .overlay(alignment: .topTrailing) {
                    PerformanceHUD()
                        .padding(.trailing, 12)
                        .allowsHitTesting(false)
                }
        }
    }
}
