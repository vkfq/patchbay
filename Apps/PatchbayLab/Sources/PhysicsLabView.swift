import PBDesignSystem
import PBMotion
import SwiftUI

/// First Physics Lab screen: plots the spec's three spring presets from the
/// analytic solver and shows their settling times. The full editor
/// (live parameters, drag with projection, A/B comparison) comes in M1.
struct PhysicsLabView: View {
    private let presets = PatchbayMotion.all
    private let colors: [Color] = [PBColor.info, PBColor.accent, PBColor.warning]
    private let duration = 1.2

    var body: some View {
        List {
            Section("Step response (0 → 1)") {
                Canvas { context, size in
                    drawGuides(in: &context, size: size)
                    for (preset, color) in zip(presets, colors) {
                        context.stroke(curve(for: preset, size: size), with: .color(color), lineWidth: 2)
                    }
                }
                .frame(height: 220)
                .accessibilityLabel("Spring response curves")
            }

            Section("Presets") {
                ForEach(Array(zip(presets, colors)), id: \.0.name) { preset, color in
                    HStack {
                        Circle().fill(color).frame(width: 8, height: 8)
                        Text(preset.name.capitalized)
                        Spacer()
                        let settle = preset.solver(from: 0, to: 1).settlingTime()
                        Text("response \(preset.response, format: .number.precision(.fractionLength(2)))  ζ \(preset.dampingRatio, format: .number.precision(.fractionLength(2)))  settle \(Int(settle * 1000)) ms")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Physics Lab")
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

    /// Maps value 0…1.2 onto the canvas, leaving headroom for overshoot.
    private func y(for value: Double, height: CGFloat) -> CGFloat {
        height - height * value / 1.2
    }

    private func drawGuides(in context: inout GraphicsContext, size: CGSize) {
        var target = Path()
        let targetY = y(for: 1, height: size.height)
        target.move(to: CGPoint(x: 0, y: targetY))
        target.addLine(to: CGPoint(x: size.width, y: targetY))
        context.stroke(target, with: .color(.secondary.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
    }
}
