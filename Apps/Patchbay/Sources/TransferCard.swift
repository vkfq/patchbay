import PBDesignSystem
import PBInfrastructure
import PBMotion
import PBRender
import SwiftUI

/// One transfer: a dot mosaic that fills with the real bytes, a light
/// running around the card while it is in flight, numbers that roll, and a
/// holographic sweep when the checksum comes back right.
struct TransferCard: View {
    let record: TransferRecord

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var smoother = ProgressSmoother()
    @State private var sweepStart: Date?

    private var kind: FileKind { FileKind(fileName: record.name) }
    private var isActive: Bool { record.status == .active }
    private var isVerified: Bool {
        if case .verified = record.status { true } else { false }
    }
    private var isFailed: Bool {
        if case .failed = record.status { true } else { false }
    }

    var body: some View {
        TimelineView(.animation(paused: !isActive && smoother.settled && sweepStart == nil)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Group {
                if isActive && !reduceMotion {
                    card.pbRimLight(
                        color: kind.color,
                        cornerRadius: 22,
                        // A little drift in speed, so the light never looks
                        // like a metronome.
                        phase: (time / 2.2 + 0.05 * sin(time * 1.3)).truncatingRemainder(dividingBy: 1000),
                        spread: 0.42,
                        width: 1.4,
                        haloRoom: 20
                    )
                } else {
                    card
                }
            }
            .pbHoloSweep(progress: sweepProgress(at: timeline.date))
            .onChange(of: timeline.date) { _, date in
                smoother.step(toward: record.fraction, at: date, finished: !isActive)
                if let sweepStart, date.timeIntervalSince(sweepStart) > Self.sweepDuration {
                    self.sweepStart = nil
                }
            }
        }
        .onChange(of: isVerified) { _, verified in
            if verified && !reduceMotion { sweepStart = Date() }
        }
        .onAppear { smoother.jump(to: record.status == .active ? record.fraction : 1) }
    }

    private static let sweepDuration = 1.25

    /// Eased 0 → 1 across the sweep; 0 (off) when no sweep is running.
    private func sweepProgress(at date: Date) -> Double {
        guard let sweepStart else { return 0 }
        let t = min(max(date.timeIntervalSince(sweepStart) / Self.sweepDuration, 0), 1)
        return t < 1 ? t * t * (3 - 2 * t) : 0
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(kind.color)
                    .frame(width: 38, height: 38)
                    .glassEffect(.regular, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.name)
                        .font(.pb(.subheadline, .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(subtitle)
                        .font(.pb(.caption))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(LocalPeerService.format(bytes: record.total))
                    .font(.pbMono(.caption, .medium))
                    .foregroundStyle(.secondary)
            }

            TransferMosaic(
                segments: [MosaicSegment(name: kind.label, share: 1, color: kind.color, pattern: kind.pattern)],
                progress: isActive ? smoother.value : (isFailed ? record.fraction : 1),
                failed: isFailed,
                focused: .constant(nil)
            )
            .frame(height: 30)
            .clipped()

            HStack(spacing: 6) {
                status
                Spacer()
                Text(speed)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: speed)
            }
            .font(.pbMono(.caption2, .medium))
            .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var status: some View {
        switch record.status {
        case .active:
            Text("\(Int((smoother.value * 100).rounded(.down)))%")
                .contentTransition(.numericText(value: smoother.value))
                .animation(.snappy, value: Int(smoother.value * 100))
                .foregroundStyle(kind.color)
        case .verified(let sha):
            Label("Verified · \(sha.prefix(8))", systemImage: "checkmark.seal.fill")
                .foregroundStyle(PBColor.success)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(PBColor.error)
                .lineLimit(1)
        }
    }

    private var subtitle: String {
        let arrow = record.direction == .incoming ? "From" : "To"
        return "\(arrow) \(record.peer)"
    }

    private var speed: String {
        guard record.bytes > 0 else { return "—" }
        return String(format: "%.1f MB/s", record.throughput / 1_000_000)
    }
}

/// Smooths the 20 Hz progress reports into per-frame motion without ever
/// showing more than has really arrived.
@MainActor
@Observable
final class ProgressSmoother {
    private(set) var value: Double = 0
    private(set) var settled = true
    @ObservationIgnored private var follower = ProgressFollower(response: 0.45)
    @ObservationIgnored private var last: Date?

    func jump(to fraction: Double) {
        follower.reset(to: fraction)
        value = follower.displayed
        settled = true
    }

    func step(toward fraction: Double, at date: Date, finished: Bool) {
        let dt = min(max(date.timeIntervalSince(last ?? date), 0), 1.0 / 20)
        last = date
        let next = follower.update(actual: fraction, deltaTime: dt)
        if abs(next - value) > 0.0005 { value = next }
        settled = finished && abs(fraction - next) < 0.001
    }
}
