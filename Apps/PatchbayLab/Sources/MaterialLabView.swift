import PBDesignSystem
import PBHaptics
import PBMotion
import PBRender
import SwiftUI

/// Material Lab: native Liquid Glass next to PATCHBAY's own surface shaders.
struct MaterialLabView: View {
    var body: some View {
        List {
            Section {
                GlassSample()
                    .listRowInsets(EdgeInsets())
            } header: {
                Text("Liquid Glass (native)")
            } footer: {
                Text("System glass refracts whatever is behind it. Used for chrome and floating controls.")
            }

            Section("Rim light") {
                RimLightSample()
            }

            Section {
                MosaicSample()
            } header: {
                Text("Transfer mosaic")
            } footer: {
                Text("Each category has its own dot texture. Tap a segment to focus it.")
            }

            Section("Holographic sweep") {
                HoloSweepSample()
            }

            Section {
                RippleSample()
            } header: {
                Text("Ripple")
            } footer: {
                Text("Tap anywhere on the card.")
            }
        }
        .navigationTitle("Material Lab")
        .onAppear { HapticEngine.shared.prewarm() }
    }
}

// MARK: - Liquid Glass

private struct GlassSample: View {
    @State private var expanded = false
    @Namespace private var glass

    var body: some View {
        ZStack {
            DitherFill(tint: PBColor.accent, pattern: .dots, cell: 9)
                .overlay(LinearGradient(colors: [PBColor.info.opacity(0.5), .clear, PBColor.accent.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing))

            GlassEffectContainer(spacing: 16) {
                HStack(spacing: 16) {
                    Label("Workstation", systemImage: "desktopcomputer")
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .glassEffectID("panel", in: glass)

                    if expanded {
                        Image(systemName: "arrow.up.arrow.down")
                            .frame(width: 48, height: 48)
                            .glassEffect(.regular.interactive(), in: .circle)
                            .glassEffectID("action", in: glass)
                    }
                }
            }
            .onTapGesture {
                withAnimation(PatchbayMotion.fluid.animation) { expanded.toggle() }
                HapticEngine.shared.play(PatchbayHaptics.soft)
            }
        }
        .frame(height: 200)
        .clipped()
    }
}

// MARK: - Rim light

private struct RimLightSample: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var on = true
    @State private var spread = 0.35
    /// Seconds per lap.
    @State private var period = 3.0

    private var light: Color {
        // Warm amber in light mode, lavender in dark (reference 1).
        colorScheme == .dark ? Color(red: 0.72, green: 0.66, blue: 1.0) : Color(red: 1.0, green: 0.72, blue: 0.25)
    }

    var body: some View {
        VStack(spacing: 18) {
            TimelineView(.animation(paused: !on)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.background.secondary)
                    .frame(width: 220, height: 110)
                    .overlay {
                        Label("Auto-connect", systemImage: on ? "bolt.horizontal.fill" : "bolt.horizontal")
                            .font(.pb(.headline))
                    }
                    .pbRimLight(
                        color: on ? light : .clear,
                        cornerRadius: 22,
                        phase: (t / period).truncatingRemainder(dividingBy: 1),
                        spread: spread
                    )
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .onTapGesture {
                on.toggle()
                HapticEngine.shared.play(on ? PatchbayHaptics.rigid : PatchbayHaptics.soft)
            }

            HStack {
                Text("Tail")
                Slider(value: $spread, in: 0.08...1)
                Text(spread >= 1 ? "ring" : "\(Int(spread * 100))%")
                    .font(.pb(.caption).monospacedDigit())
                    .frame(width: 40, alignment: .trailing)
            }
            HStack {
                Text("Lap")
                Slider(value: $period, in: 1.2...8)
                Text(period.formatted(.number.precision(.fractionLength(1))) + "s")
                    .font(.pb(.caption).monospacedDigit())
                    .frame(width: 40, alignment: .trailing)
            }
        }
    }
}

// MARK: - Mosaic

private struct MosaicSample: View {
    struct Category: Identifiable {
        let name: String
        let share: Double
        let color: Color
        let pattern: DitherPattern
        var id: String { name }
    }

    @State private var fill = 0.7
    @State private var focused: String?
    @State private var failed = false

    private let categories: [Category] = [
        Category(name: "Images", share: 0.28, color: PBColor.accent, pattern: .dots),
        Category(name: "Video", share: 0.22, color: PBColor.info, pattern: .diagonal),
        Category(name: "Docs", share: 0.16, color: PBColor.success, pattern: .checker),
        Category(name: "Audio", share: 0.12, color: PBColor.warning, pattern: .cross),
        Category(name: "Archives", share: 0.12, color: Color(red: 0.95, green: 0.45, blue: 0.75), pattern: .dots),
        Category(name: "Other", share: 0.10, color: .gray, pattern: .diagonal),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GeometryReader { geometry in
                HStack(spacing: 3) {
                    ForEach(Array(categories.enumerated()), id: \.element.id) { index, category in
                        let start = categories.prefix(index).reduce(0) { $0 + $1.share }
                        let local = min(max((fill - start) / category.share, 0), 1)
                        DitherFill(
                            tint: failed ? PBColor.error : category.color,
                            pattern: failed ? .noise : category.pattern,
                            cell: 5,
                            fill: local,
                            emphasis: focused == nil || focused == category.name ? 1 : 0.3
                        )
                        .frame(width: max(0, (geometry.size.width - 15) * category.share))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(PatchbayMotion.precise.animation) {
                                focused = focused == category.name ? nil : category.name
                            }
                            HapticEngine.shared.play(PatchbayHaptics.tick)
                        }
                    }
                }
            }
            .frame(height: 44)

            HStack {
                Text(focused ?? (failed ? "Transfer failed" : "Transferring"))
                    .font(.pb(.subheadline, .medium))
                    .contentTransition(.opacity)
                Spacer()
                Text("\(Int(fill * 100))%")
                    .font(.pb(.subheadline).monospacedDigit())
                    .contentTransition(.numericText(value: fill))
            }

            Slider(value: $fill, in: 0...1)
            Toggle("Error state", isOn: $failed)
                .onChange(of: failed) { _, value in
                    if value { HapticEngine.shared.play(PatchbayHaptics.warning) }
                }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Transfer mosaic")
        .accessibilityValue(failed ? "Failed" : "\(Int(fill * 100)) percent")
    }
}

// MARK: - Holographic sweep

private struct HoloSweepSample: View {
    @State private var start: Date?
    @State private var done = false
    private let duration = 1.2

    var body: some View {
        VStack(spacing: 14) {
            TimelineView(.animation(paused: start == nil)) { timeline in
                let progress = start.map { min(timeline.date.timeIntervalSince($0) / duration, 1) } ?? 0
                card
                    .pbHoloSweep(progress: progress)
                    .onChange(of: progress >= 1) { _, finished in
                        if finished { start = nil }
                    }
            }
            Button(done ? "Reset" : "Send") {
                if done {
                    withAnimation(PatchbayMotion.fluid.animation) { done = false }
                } else {
                    start = .now
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(duration * 0.55))
                        withAnimation(PatchbayMotion.fluid.animation) { done = true }
                        HapticEngine.shared.play(PatchbayHaptics.success)
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(PBColor.accent)
        }
        .padding(.vertical, 8)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: done ? "checkmark.circle.fill" : "doc.fill")
                    .foregroundStyle(done ? PBColor.success : PBColor.accent)
                    .contentTransition(.symbolEffect(.replace))
                Text(done ? "Delivered to Workstation" : "Design review.pdf")
                    .font(.pb(.headline))
                    .contentTransition(.opacity)
            }
            Text(done ? "24.6 MB · just now" : "24.6 MB · ready to send")
                .font(.pb(.subheadline))
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Ripple

private struct RippleSample: View {
    @State private var origin: CGPoint = .zero
    @State private var impact: Date?

    var body: some View {
        TimelineView(.animation(paused: impact == nil)) { timeline in
            let elapsed = impact.map { timeline.date.timeIntervalSince($0) } ?? 0
            DitherFill(tint: PBColor.info, pattern: .dots, cell: 8)
                .background(.background.secondary)
                .overlay(Text("Tap").font(.pb(.headline)))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .pbRipple(origin: origin, elapsed: elapsed)
                .onChange(of: elapsed > 2) { _, over in
                    if over { impact = nil }
                }
        }
        .frame(height: 160)
        .contentShape(Rectangle())
        .onTapGesture { location in
            origin = location
            impact = .now
            HapticEngine.shared.play(PatchbayHaptics.rigid)
        }
        .padding(.vertical, 6)
    }
}
