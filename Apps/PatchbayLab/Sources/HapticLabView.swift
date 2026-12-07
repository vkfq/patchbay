import PBDesignSystem
import PBHaptics
import PBMotion
import SwiftUI

/// Haptic Lab: play the spec's profiles, design a tap, calibrate how the
/// haptic lines up with the screen, and feel detents on a ruler.
struct HapticLabView: View {
    @State private var haptics = HapticEngine.shared
    @AppStorage("haptics.enabled") private var enabled = true
    @AppStorage("haptics.syncOffsetMs") private var syncOffsetMs = 0.0

    var body: some View {
        List {
            if !haptics.isSupported {
                Section {
                    Label("This device has no Taptic Engine for Core Haptics.", systemImage: "exclamationmark.triangle")
                }
            }

            Section {
                Toggle("Haptics", isOn: $enabled)
            } footer: {
                Text("In-app switch, independent of the system setting.")
            }

            Section("Profiles") {
                ProfileGrid(haptics: haptics)
            }

            Section {
                SyncCalibrator(haptics: haptics, offsetMs: $syncOffsetMs)
            } header: {
                Text("Sync")
            } footer: {
                Text("Tap repeatedly. Move the slider until the flash and the tap feel like one event. Positive delays the haptic, negative delays the flash.")
            }

            Section("Detents") {
                DetentRuler(haptics: haptics)
            }

            Section("Designer") {
                TapDesigner(haptics: haptics)
            }

            if let error = haptics.lastError {
                Section("Last error") {
                    Text(error).font(.footnote.monospaced()).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Haptic Lab")
        .onAppear {
            haptics.isEnabled = enabled
            haptics.syncOffset = max(0, syncOffsetMs / 1000)
            haptics.prewarm()
        }
        .onChange(of: enabled) { _, value in haptics.isEnabled = value }
        .onChange(of: syncOffsetMs) { _, value in haptics.syncOffset = max(0, value / 1000) }
    }
}

// MARK: - Profiles

private struct ProfileGrid: View {
    let haptics: HapticEngine
    @State private var flashing: String?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
            ForEach(PatchbayHaptics.all) { cue in
                Button {
                    haptics.play(cue)
                    flashing = cue.name
                    withAnimation(PatchbayMotion.fluid.animation.delay(cue.duration)) {
                        flashing = nil
                    }
                } label: {
                    VStack(spacing: 6) {
                        PatternGlyph(cue: cue)
                            .frame(height: 22)
                        Text(cue.name.capitalized)
                            .font(.footnote.weight(.medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(flashing == cue.name ? PBColor.accent.opacity(0.25) : Color.secondary.opacity(0.08))
                    )
                    .scaleEffect(flashing == cue.name ? 0.96 : 1)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Plays the \(cue.name) haptic")
            }
        }
        .padding(.vertical, 4)
    }
}

/// Draws a cue's events as dots on a timeline (height = intensity), in the
/// product's dot language.
private struct PatternGlyph: View {
    let cue: HapticCue

    var body: some View {
        Canvas { context, size in
            let span = max(cue.duration, 0.2)
            for event in cue.events {
                let x = size.width * 0.1 + size.width * 0.8 * event.time / span
                let height = size.height * (0.3 + 0.7 * event.intensity)
                let dotCount = event.kind == .continuous ? max(2, Int(event.duration / 0.03)) : 1
                for i in 0..<dotCount {
                    let dx = event.kind == .continuous ? size.width * 0.8 * (Double(i) * 0.03) / span : 0
                    let rect = CGRect(x: x + dx - 1.5, y: (size.height - height) / 2, width: 3, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(.primary.opacity(0.4 + 0.6 * event.sharpness)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Sync

private struct SyncCalibrator: View {
    let haptics: HapticEngine
    @Binding var offsetMs: Double
    @State private var flash = false

    var body: some View {
        VStack(spacing: 14) {
            Button {
                fire()
            } label: {
                Circle()
                    .fill(flash ? PBColor.accent : Color.secondary.opacity(0.15))
                    .frame(width: 96, height: 96)
                    .overlay(Text("Tap").font(.headline).foregroundStyle(flash ? .white : .primary))
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)

            HStack {
                Text("Offset")
                Slider(value: $offsetMs, in: -60...60, step: 5)
                Text("\(Int(offsetMs)) ms")
                    .font(.callout.monospacedDigit())
                    .frame(width: 56, alignment: .trailing)
            }
        }
        .padding(.vertical, 8)
    }

    private func fire() {
        haptics.play(PatchbayHaptics.rigid)
        let visualDelay = max(0, -offsetMs / 1000)
        Task { @MainActor in
            if visualDelay > 0 {
                try? await Task.sleep(for: .milliseconds(Int(visualDelay * 1000)))
            }
            flash = true
            try? await Task.sleep(for: .milliseconds(90))
            withAnimation(.easeOut(duration: 0.25)) { flash = false }
        }
    }
}

// MARK: - Detents

private struct DetentRuler: View {
    let haptics: HapticEngine
    @State private var index = 0

    private let spacing: CGFloat = 14
    private let count = 120

    var body: some View {
        VStack(spacing: 8) {
            Text("\(index)")
                .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText(value: Double(index)))
                .animation(PatchbayMotion.precise.animation, value: index)

            GeometryReader { geometry in
                let inset = geometry.size.width / 2
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .bottom, spacing: spacing - 2) {
                        ForEach(0...count, id: \.self) { i in
                            Capsule()
                                .fill(i == index ? PBColor.accent : Color.secondary.opacity(i % 10 == 0 ? 0.8 : 0.35))
                                .frame(width: 2, height: i % 10 == 0 ? 28 : (i % 5 == 0 ? 20 : 12))
                        }
                    }
                    .padding(.horizontal, inset)
                }
                .onScrollGeometryChange(for: Int.self) { geometry in
                    Int((geometry.contentOffset.x / spacing).rounded())
                } action: { _, newValue in
                    let clamped = min(max(newValue, 0), count)
                    guard clamped != index else { return }
                    index = clamped
                    haptics.play(PatchbayHaptics.tick)
                }
            }
            .frame(height: 36)
        }
        .padding(.vertical, 8)
        .accessibilityElement()
        .accessibilityLabel("Ruler")
        .accessibilityValue("\(index)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: index = min(index + 1, count)
            case .decrement: index = max(index - 1, 0)
            @unknown default: break
            }
        }
    }
}

// MARK: - Designer

private struct TapDesigner: View {
    let haptics: HapticEngine
    @State private var intensity = 0.6
    @State private var sharpness = 0.5

    private var cue: HapticCue {
        HapticCue(name: "custom", events: [.transient(intensity: intensity, sharpness: sharpness)])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            slider("Intensity", value: $intensity)
            slider("Sharpness", value: $sharpness)
            HStack {
                Button("Play") { haptics.play(cue) }
                    .buttonStyle(.borderedProminent)
                    .tint(PBColor.accent)
                Spacer()
                if let data = try? cue.ahapData() {
                    ShareLink(item: String(decoding: data, as: UTF8.self)) {
                        Label("AHAP", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func slider(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title).frame(width: 84, alignment: .leading)
            Slider(value: value, in: 0...1)
            Text(value.wrappedValue, format: .number.precision(.fractionLength(2)))
                .font(.callout.monospacedDigit())
                .frame(width: 40, alignment: .trailing)
        }
    }
}
