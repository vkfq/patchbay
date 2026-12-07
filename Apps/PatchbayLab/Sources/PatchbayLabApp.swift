import PBDesignSystem
import SwiftUI

/// PATCHBAY LAB / 001 — Motion Playground.
/// Internal development tool; never shipped to users.
@main
struct PatchbayLabApp: App {
    var body: some Scene {
        WindowGroup {
            LabHomeView()
                .overlay(alignment: .topTrailing) {
                    PerformanceHUD()
                        .padding(.trailing, 12)
                        .allowsHitTesting(false)
                }
        }
    }
}
