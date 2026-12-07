#if canImport(UIKit)
import Observation
import QuartzCore

/// Measures the real display frame rate for the performance HUD.
///
/// Publishes once per sampling window (not every frame) so that observing
/// it does not itself cost a SwiftUI update per frame.
@MainActor
@Observable
public final class FrameRateMonitor {
    /// Average frames per second over the last window.
    public private(set) var framesPerSecond: Double = 0
    /// Longest frame interval seen in the last window, in seconds.
    public private(set) var worstFrameInterval: TimeInterval = 0
    /// Highest refresh rate the screen supports.
    public private(set) var maximumFramesPerSecond: Int = 60

    @ObservationIgnored private var driver: FrameDriver?
    @ObservationIgnored private var windowStart: CFTimeInterval = 0
    @ObservationIgnored private var lastTimestamp: CFTimeInterval = 0
    @ObservationIgnored private var frameCount = 0
    @ObservationIgnored private var windowWorst: TimeInterval = 0
    @ObservationIgnored private let window: TimeInterval

    public init(window: TimeInterval = 0.5) {
        self.window = window
    }

    public var isRunning: Bool { driver?.isRunning ?? false }

    public func start() {
        guard !isRunning else { return }
        maximumFramesPerSecond = FrameDriver.maximumFramesPerSecond
        windowStart = 0
        lastTimestamp = 0
        frameCount = 0
        windowWorst = 0
        let driver = FrameDriver { [weak self] link in self?.tick(link) }
        driver.start()
        self.driver = driver
    }

    public func stop() {
        driver?.stop()
        driver = nil
    }

    private func tick(_ link: CADisplayLink) {
        let timestamp = link.timestamp
        if lastTimestamp > 0 {
            windowWorst = max(windowWorst, timestamp - lastTimestamp)
        }
        lastTimestamp = timestamp
        if windowStart == 0 { windowStart = timestamp }
        frameCount += 1

        let elapsed = timestamp - windowStart
        if elapsed >= window {
            framesPerSecond = Double(frameCount) / elapsed
            worstFrameInterval = windowWorst
            windowStart = timestamp
            frameCount = 0
            windowWorst = 0
        }
    }
}
#endif
