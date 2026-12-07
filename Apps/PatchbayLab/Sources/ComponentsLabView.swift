import PBDesignSystem
import PBHaptics
import PBMotion
import PBRender
import SwiftUI

/// Components Lab: the hero components built from what the other labs tuned.
struct ComponentsLabView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                LabSection("Physical toggle", footer: "Drag, flick or tap. Pull past the end to feel the rubber band.") {
                    ToggleSample()
                }
                LabSection("Hold to confirm", footer: "Hold until the dots reach the end. Let go early and it springs back.") {
                    HoldSample()
                }
                LabSection("Transfer mosaic", footer: "Tap a segment to focus it.") {
                    MosaicComponentSample()
                }
                LabSection("Device", footer: nil) {
                    DeviceSample()
                }
                LabSection("Dissolve to device", footer: "The file breaks into dots that stream into the device.") {
                    DissolveSample()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Components")
        .onAppear { HapticEngine.shared.prewarm() }
    }
}

// MARK: - Toggle

private struct ToggleSample: View {
    @State private var autoAccept = true
    @State private var visible = false

    var body: some View {
        VStack(spacing: 0) {
            row("Auto-accept from my devices", isOn: $autoAccept)
            Divider().padding(.leading, 18)
            row("Visible to everyone", isOn: $visible)
        }
        .background(Color(.secondarySystemGroupedBackground))
    }

    private func row(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            PhysicalToggle(title, isOn: isOn)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }
}

// MARK: - Hold

private struct HoldSample: View {
    @State private var confirmed = false

    var body: some View {
        HoldToConfirm("Hold to send 4 files", doneTitle: "Sent", isConfirmed: $confirmed) {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.8))
                confirmed = false
            }
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground))
    }
}

// MARK: - Mosaic

private struct MosaicComponentSample: View {
    @State private var progress = 0.62
    @State private var failed = false
    @State private var focused: String?

    private let segments = [
        MosaicSegment(name: "Images", share: 0.28, color: PBColor.accent, pattern: .dots),
        MosaicSegment(name: "Video", share: 0.22, color: PBColor.info, pattern: .diagonal),
        MosaicSegment(name: "Docs", share: 0.16, color: PBColor.success, pattern: .checker),
        MosaicSegment(name: "Audio", share: 0.12, color: PBColor.warning, pattern: .cross),
        MosaicSegment(name: "Archives", share: 0.12, color: Color(red: 0.95, green: 0.45, blue: 0.75), pattern: .dots),
        MosaicSegment(name: "Other", share: 0.10, color: .gray, pattern: .diagonal),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TransferMosaic(segments: segments, progress: progress, failed: failed, focused: $focused)
            HStack {
                Text(focused ?? (failed ? "Transfer failed" : "Transferring"))
                    .font(.subheadline.weight(.medium))
                    .contentTransition(.opacity)
                Spacer()
                Text("\(Int(progress * 100))%")
                    .font(.subheadline.monospacedDigit())
                    .contentTransition(.numericText(value: progress))
            }
            Slider(value: $progress, in: 0...1)
            Toggle("Error state", isOn: $failed)
                .onChange(of: failed) { _, value in
                    if value { HapticEngine.shared.play(PatchbayHaptics.warning) }
                }
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground))
    }
}

// MARK: - Device

private struct DeviceSample: View {
    @State private var state: DeviceNodeState = .discovering

    var body: some View {
        VStack(spacing: 16) {
            DeviceNode(symbol: "macbook", name: "Studio MacBook", state: state)
            Picker("State", selection: $state) {
                ForEach(DeviceNodeState.allCases, id: \.self) { value in
                    Text(value.rawValue.capitalized).tag(value)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: state) { _, new in
                switch new {
                case .connected: HapticEngine.shared.play(PatchbayHaptics.pulse)
                case .failed: HapticEngine.shared.play(PatchbayHaptics.warning)
                case .connecting: HapticEngine.shared.play(PatchbayHaptics.soft)
                default: HapticEngine.shared.play(PatchbayHaptics.tick)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground))
    }
}

// MARK: - Dissolve to device

private struct DissolveSample: View {
    enum Phase { case ready, sending, delivered }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var field = DotField(shape: .symbol("doc.fill"))
    @State private var phase: Phase = .ready
    @State private var device: DeviceNodeState = .idle
    @State private var dotsVisible = false
    @State private var run: Task<Void, Never>?

    private let stageHeight: CGFloat = 260
    private let deviceInset: CGFloat = 62

    var body: some View {
        VStack(spacing: 14) {
            GeometryReader { geometry in
                ZStack {
                    DotFieldView(field: field)
                        .opacity(dotsVisible ? 1 : 0)
                        .allowsHitTesting(false)

                    fileCard
                        .scaleEffect(phase == .ready ? 1 : 0.86)
                        .blur(radius: phase == .ready ? 0 : 14)
                        .opacity(phase == .ready ? 1 : 0)

                    DeviceNode(symbol: "ipad", name: "iPad", state: device, size: 56, showsLabel: false)
                        .position(x: geometry.size.width - deviceInset, y: geometry.size.height / 2)

                    if phase == .delivered {
                        Text("Delivered to iPad")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(PBColor.success)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, 18)
                            .transition(.pbBlurScale(y: 8))
                    }
                }
                .onAppear { aim(width: geometry.size.width) }
                .onChange(of: geometry.size.width) { _, width in aim(width: width) }
            }
            .frame(height: stageHeight)
            .background(colorScheme == .dark ? Color.black : Color(white: 0.96))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            Button(phase == .delivered ? "Reset" : "Send") {
                if phase == .delivered { reset() } else { send() }
            }
            .buttonStyle(.borderedProminent)
            .tint(PBColor.accent)
            .disabled(phase == .sending)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .onChange(of: colorScheme, initial: true) { _, scheme in
            let rgba: SIMD4<Float> = scheme == .dark
                ? SIMD4<Float>(0xA7, 0x8B, 0xFA, 0xFF)
                : SIMD4<Float>(0x79, 0x5D, 0xDE, 0xFF)
            field.color = rgba / 255
            field.additive = scheme == .dark
            field.apply(scheme == .dark ? .spectrum : .clean)
            field.shapeScale = 0.42
            field.spacing = 5
        }
        .onDisappear { run?.cancel() }
    }

    private var fileCard: some View {
        VStack(spacing: 8) {
            Image(systemName: "doc.fill")
                .font(.system(size: 54))
                .foregroundStyle(PBColor.accent)
            Text("Design review.pdf")
                .font(.caption.weight(.medium))
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
    }

    /// Points the dot stream at the device orb (unit coordinates, centre 0).
    private func aim(width: CGFloat) {
        guard width > 0 else { return }
        field.flowTarget = CGPoint(x: (width - deviceInset) / width - 0.5, y: 0)
    }

    private func send() {
        run?.cancel()
        HapticEngine.shared.play(PatchbayHaptics.soft)
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.25)) {
                phase = .delivered
                device = .connected
            }
            HapticEngine.shared.play(PatchbayHaptics.success)
            return
        }

        field.behavior = .assemble
        withAnimation(.easeOut(duration: 0.3)) {
            phase = .sending
            dotsVisible = true
            device = .connecting
        }
        run = Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.45))
            guard !Task.isCancelled else { return }
            field.behavior = .flow
            HapticEngine.shared.play(PatchbayHaptics.fluid)

            try? await Task.sleep(for: .seconds(1.7))
            guard !Task.isCancelled else { return }
            field.behavior = .dissolve
            withAnimation(PatchbayMotion.fluid.animation) {
                device = .connected
                phase = .delivered
            }
            HapticEngine.shared.play(PatchbayHaptics.success)

            try? await Task.sleep(for: .seconds(0.9))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.5)) { dotsVisible = false }
        }
    }

    private func reset() {
        run?.cancel()
        field.behavior = .assemble
        dotsVisible = false
        HapticEngine.shared.play(PatchbayHaptics.tick)
        withAnimation(PatchbayMotion.fluid.animation) {
            phase = .ready
            device = .idle
        }
    }
}
