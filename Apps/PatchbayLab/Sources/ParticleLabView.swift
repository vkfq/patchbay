import PBDesignSystem
import PBHaptics
import PBMotion
import PBRender
import SwiftUI

/// Particle Lab: the DotField engine with every knob exposed.
struct ParticleLabView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var field = DotField(shape: .symbol("sun.max.fill"))
    @State private var shapeIndex = 0

    private let shapes: [(name: String, shape: DotShape)] = [
        ("Sun", .symbol("sun.max.fill")),
        ("Moon", .symbol("moon.fill")),
        ("Device", .symbol("iphone.gen3")),
        ("File", .symbol("doc.fill")),
        ("Ring", .ring),
        ("Text", .text("PATCHBAY")),
    ]

    var body: some View {
        List {
            Section {
                stage
                    .listRowInsets(EdgeInsets())
            } footer: {
                Text("\(field.particleCount) dots")
                    .font(.pb(.caption).monospacedDigit())
            }

            Section("Shape") {
                Picker("Shape", selection: $shapeIndex) {
                    ForEach(shapes.indices, id: \.self) { index in
                        Text(shapes[index].name).tag(index)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Behavior") {
                HStack(spacing: 8) {
                    behaviorButton("Assemble", .assemble)
                    behaviorButton("Dissolve", .dissolve)
                    behaviorButton("Flow", .flow)
                    Button("Burst") {
                        field.behavior = .assemble
                        field.burst()
                        HapticEngine.shared.play(PatchbayHaptics.pulse)
                    }
                    .buttonStyle(.bordered)
                }
                .font(.pb(.footnote, .medium))
            }

            Section("Look") {
                HStack(spacing: 8) {
                    ForEach(DotLook.all, id: \.name) { look in
                        Button(look.name) {
                            withAnimation(PatchbayMotion.fluid.animation) { field.apply(look) }
                            HapticEngine.shared.play(PatchbayHaptics.soft)
                        }
                        .buttonStyle(.bordered)
                        .tint(field.palette == look.palette ? PBColor.accent : nil)
                    }
                }
                .font(.pb(.footnote, .medium))
                Picker("Palette", selection: $field.palette) {
                    Text("Mono").tag(DotPalette.mono)
                    Text("Spectrum").tag(DotPalette.spectrum)
                    Text("Holo").tag(DotPalette.holographic)
                }
                .pickerStyle(.segmented)
                slider("Bloom", value: $field.bloom, range: 0...2, unit: "")
                slider("Trails", value: $field.trails, range: 0...1, unit: "")
                slider("Motion blur", value: $field.streak, range: 0...1, unit: "")
                slider("Twinkle", value: $field.twinkle, range: 0...1, unit: "")
                slider("Intensity", value: $field.intensity, range: 0.5...2.5, unit: "×")
            }

            Section("Dots") {
                slider("Spacing", value: $field.spacing, range: 3...14, unit: "pt")
                slider("Size", value: $field.pointSize, range: 1...8, unit: "pt")
                slider("Noise", value: $field.noise, range: 0...1, unit: "")
                Toggle("Snap to grid", isOn: $field.snapsToGrid)
            }

            Section("Spring") {
                slider("Response", value: $field.springResponse, range: 0.1...1.2, unit: "s")
                slider("Damping ratio", value: $field.springDampingRatio, range: 0.2...1.5, unit: "ζ")
            }
        }
        .navigationTitle("Particle Lab")
        .onChange(of: shapeIndex) { _, index in
            field.shape = shapes[index].shape
            field.behavior = .assemble
            HapticEngine.shared.play(PatchbayHaptics.soft)
        }
        .onChange(of: colorScheme, initial: true) { _, scheme in
            // Accent: lavender A78BFA in dark, violet 795DDE in light.
            let rgba: SIMD4<Float> = scheme == .dark
                ? SIMD4<Float>(0xA7, 0x8B, 0xFA, 0xFF)
                : SIMD4<Float>(0x79, 0x5D, 0xDE, 0xFF)
            field.color = rgba / 255
            field.additive = scheme == .dark
        }
        .onAppear {
            field.springResponse = PatchbayMotion.fluid.response
            field.springDampingRatio = PatchbayMotion.fluid.dampingRatio
            if colorScheme == .dark { field.apply(.spectrum) }
            HapticEngine.shared.prewarm()
        }
    }

    private var stage: some View {
        ZStack {
            Rectangle()
                .fill(colorScheme == .dark ? Color.black : Color(white: 0.96))
            DotFieldView(field: field)
            if field.behavior == .flow {
                GeometryReader { geometry in
                    Circle()
                        .strokeBorder(PBColor.info, lineWidth: 1.5)
                        .frame(width: 26, height: 26)
                        .position(
                            x: geometry.size.width * (0.5 + field.flowTarget.x),
                            y: geometry.size.height * (0.5 + field.flowTarget.y)
                        )
                }
                .accessibilityHidden(true)
            }
        }
        .frame(height: 340)
        .clipped()
        .accessibilityElement()
        .accessibilityLabel("Dot field showing \(shapes[shapeIndex].name), \(field.behavior.rawValue)")
    }

    private func behaviorButton(_ title: String, _ behavior: DotBehavior) -> some View {
        Button(title) {
            field.behavior = behavior
            HapticEngine.shared.play(PatchbayHaptics.soft)
        }
        .buttonStyle(.bordered)
        .tint(field.behavior == behavior ? PBColor.accent : nil)
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text("\(value.wrappedValue, format: .number.precision(.fractionLength(2))) \(unit)")
                    .font(.pb(.callout).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
        }
    }
}
