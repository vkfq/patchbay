import PBFoundation
import SwiftUI

/// Compact frame-rate readout shown over every Motion Playground screen.
public struct PerformanceHUD: View {
    @State private var monitor = FrameRateMonitor()

    public init() {}

    public var body: some View {
        HStack(spacing: 10) {
            label("FPS", value: "\(Int(monitor.framesPerSecond.rounded()))/\(monitor.maximumFramesPerSecond)")
            label("WORST", value: String(format: "%.1f ms", monitor.worstFrameInterval * 1000))
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .monospacedDigit()
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .onAppear { monitor.start() }
        .onDisappear { monitor.stop() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Performance")
    }

    private func label(_ title: String, value: String) -> some View {
        HStack(spacing: 4) {
            Text(title).foregroundStyle(.secondary)
            Text(value)
        }
    }
}
