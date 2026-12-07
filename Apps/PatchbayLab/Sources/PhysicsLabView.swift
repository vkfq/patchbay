import PBDesignSystem
import PBFoundation
import PBMotion
import SwiftUI

/// Physics Lab: tune a spring live, see its curve and settling time, and
/// feel it on a throwable card with rubber banding, flick projection and
/// mid-flight interruption. Slow motion plays the motion clock back slower.
struct PhysicsLabView: View {
    @State private var response = PatchbayMotion.fluid.response
    @State private var dampingRatio = PatchbayMotion.fluid.dampingRatio
    @State private var rate = 1.0
    @State private var clock = ScaledMotionClock()

    private let presetColors: [Color] = [PBColor.info, PBColor.accent, PBColor.warning]

    private var preset: MotionPreset {
        MotionPreset(name: "custom", response: response, dampingRatio: dampingRatio)
    }

    var body: some View {
        List {
            Section {
                ThrowPad(clock: clock, preset: preset, rate: rate)
                    .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
            } header: {
                Text("Throw")
            } footer: {
                Text("Drag past the edges to feel the resistance. Flick to throw; grab it mid-flight to interrupt.")
            }

            Section("Spring") {
                parameterSlider("Response", value: $response, range: 0.1...1.2, unit: "s")
                parameterSlider("Damping ratio", value: $dampingRatio, range: 0.2...1.5, unit: "ζ")
                LabeledContent("Settling time") {
                    Text("\(Int(preset.solver(from: 0, to: 1).settlingTime() * 1000)) ms")
                        .monospacedDigit()
                }
                HStack {
                    ForEach(Array(zip(PatchbayMotion.all, presetColors)), id: \.0.name) { item, color in
                        Button(item.name.capitalized) {
                            withAnimation(PatchbayMotion.precise.animation) {
                                response = item.response
                                dampingRatio = item.dampingRatio
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(color)
                    }
                }
            }

            Section("Step response (0 → 1)") {
                SpringCurve(current: preset, references: Array(zip(PatchbayMotion.all, presetColors)))
                    .frame(height: 200)
                    .accessibilityLabel("Spring response curves")
            }

            Section("Time") {
                Picker("Playback speed", selection: $rate) {
                    Text("1×").tag(1.0)
                    Text("0.5×").tag(0.5)
                    Text("0.25×").tag(0.25)
                    Text("0.1×").tag(0.1)
                }
                .pickerStyle(.segmented)
            }
        }
        .navigationTitle("Physics Lab")
        .onChange(of: rate) { _, newRate in
            clock.setRate(newRate)
        }
    }

    private func parameterSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String) -> some View {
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

/// A card that can be thrown between two anchors ("Spaces").
private struct ThrowPad: View {
    let preset: MotionPreset
    let rate: Double

    @State private var position: SpringValue
    @State private var dragOrigin: Double?
    @State private var releases = 0
    @State private var lastRelease: (velocity: Double, landing: Double)?

    private let cardSize: CGFloat = 72

    init(clock: any MotionClock, preset: MotionPreset, rate: Double) {
        self.preset = preset
        self.rate = rate
        _position = State(initialValue: SpringValue(0, clock: clock))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geometry in
                let width = Double(geometry.size.width)
                let maxX = max(0, width - Double(cardSize))

                ZStack(alignment: .leading) {
                    anchor.offset(x: 0)
                    anchor.offset(x: CGFloat(maxX))

                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(PBColor.accent.gradient)
                        .overlay {
                            Image(systemName: "iphone.gen3")
                                .font(.pb(.title2))
                                .foregroundStyle(.white)
                        }
                        .frame(width: cardSize, height: cardSize)
                        .shadow(color: PBColor.accent.opacity(0.35), radius: 12, y: 6)
                        .offset(x: CGFloat(position.value))
                        .gesture(drag(maxX: maxX, width: width))
                        .accessibilityElement()
                        .accessibilityLabel("Device card")
                        .accessibilityValue(position.target == 0 ? "Left space" : "Right space")
                        .accessibilityAction(named: "Move to other space") {
                            position.animate(to: position.target == 0 ? maxX : 0, preset: preset)
                        }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: cardSize + 8)

            if let lastRelease {
                Text("release \(Int(lastRelease.velocity)) pt/s · projected landing \(Int(lastRelease.landing)) pt")
                    .font(.pb(.caption).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: releases)
    }

    private var anchor: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .frame(width: cardSize, height: cardSize)
    }

    private func drag(maxX: Double, width: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { gesture in
                if dragOrigin == nil {
                    position.stop()
                    dragOrigin = position.value
                }
                let raw = (dragOrigin ?? 0) + Double(gesture.translation.width)
                position.set(RubberBand.clamp(raw, to: 0...maxX, dimension: width))
            }
            .onEnded { gesture in
                dragOrigin = nil
                let velocity = Double(gesture.velocity.width)
                let landing = DecayProjection.project(position: position.value, velocity: velocity)
                let target = DecayProjection.nearest(of: [0, maxX], position: position.value, velocity: velocity) ?? 0
                lastRelease = (velocity, landing)
                releases += 1
                // The spring runs on the (possibly slowed) motion clock, so
                // the finger's real-time velocity is converted to clock time.
                position.animate(to: target, preset: preset, initialVelocity: velocity / max(rate, 0.01))
            }
    }
}

/// Plots the current spring against the reference presets.
private struct SpringCurve: View {
    let current: MotionPreset
    let references: [(MotionPreset, Color)]
    private let duration = 1.5

    var body: some View {
        Canvas { context, size in
            var target = Path()
            let targetY = y(for: 1, height: size.height)
            target.move(to: CGPoint(x: 0, y: targetY))
            target.addLine(to: CGPoint(x: size.width, y: targetY))
            context.stroke(target, with: .color(.secondary.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

            for (preset, color) in references {
                context.stroke(curve(for: preset, size: size), with: .color(color.opacity(0.35)), lineWidth: 1)
            }
            context.stroke(curve(for: current, size: size), with: .color(.primary), lineWidth: 2.5)
        }
    }

    private func curve(for preset: MotionPreset, size: CGSize) -> Path {
        let solver = preset.solver(from: 0, to: 1)
        var path = Path()
        let steps = 240
        for i in 0...steps {
            let t = duration * Double(i) / Double(steps)
            let point = CGPoint(x: size.width * t / duration, y: y(for: solver.value(at: t, target: 1), height: size.height))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    /// Maps 0…1.4 onto the canvas, leaving headroom for overshoot.
    private func y(for value: Double, height: CGFloat) -> CGFloat {
        height - height * value / 1.4
    }
}
