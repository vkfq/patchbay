import PBDesignSystem
import PBHaptics
import SwiftUI

/// Device name, haptics and history.
struct SettingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var hapticsOn = HapticEngine.shared.isEnabled
    @State private var cleared = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    section("This device", footer: "Other devices see this name.") {
                        TextField("Name", text: $name)
                            .font(.pb(.body))
                            .textInputAutocapitalization(.words)
                            .submitLabel(.done)
                            .onSubmit { model.rename(name) }
                            .padding(16)
                    }

                    section("Feel", footer: nil) {
                        PhysicalToggle("Haptics", isOn: $hapticsOn)
                            .padding(16)
                    }

                    section("History", footer: "Removes the list only. Received files stay in Files.") {
                        HoldToConfirm("Hold to clear history", doneTitle: "History cleared", symbol: "trash", isConfirmed: $cleared) {
                            model.service.clearFinished()
                        }
                        .padding(16)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        model.rename(name)
                        dismiss()
                    }
                }
            }
        }
        .onAppear { name = model.deviceName }
        .onChange(of: hapticsOn) { _, on in HapticEngine.shared.isEnabled = on }
        .presentationDetents([.medium, .large])
    }

    private func section(_ title: String, footer: String?, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.pbMono(.caption, .medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            content()
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            if let footer {
                Text(footer)
                    .font(.pb(.footnote))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
            }
        }
    }
}
