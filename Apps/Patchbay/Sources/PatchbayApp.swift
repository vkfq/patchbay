import PBDesignSystem
import SwiftUI

/// The distributed PATCHBAY app, built from the components proven in the
/// Lab: find nearby devices and move files between them, verified.
@main
struct PatchbayApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: AppModel

    init() {
        PBTypography.registerFonts()
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(model)
                .font(.pb())
                .tint(PBColor.accent)
                .onAppear { model.start() }
        }
        .onChange(of: scenePhase) { _, phase in model.scenePhaseChanged(phase) }
    }
}
