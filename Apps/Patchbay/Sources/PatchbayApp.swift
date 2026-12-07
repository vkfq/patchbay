import PBDesignSystem
import SwiftUI

/// The distributed PATCHBAY app. Intentionally empty until the Motion
/// Playground milestone (M1) has produced the components it will be built on.
@main
struct PatchbayApp: App {
    init() {
        PBTypography.registerFonts()
    }

    var body: some Scene {
        WindowGroup {
            Text("PATCHBAY")
                .font(.pb(.largeTitle, .semibold))
                .foregroundStyle(PBColor.accent)
        }
    }
}
