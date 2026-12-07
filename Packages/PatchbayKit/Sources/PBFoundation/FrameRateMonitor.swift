#if canImport(UIKit)
import Observation
import QuartzCore
import UIKit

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
    public let maximumFramesPerSecond: Int

    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var windowStart: CFTimeInterval = 0
    @ObservationIgnored private var lastTimestamp: CFTimeInterval = 0
    @ObservationIgnored private var frameCount = 0
    @ObservationIgnored private var windowWorst: TimeInterval = 0
    @ObservationIgnored private let window: TimeInterval

    public init(window: TimeInterval = 0.5) {
        self.window = window
        maximumFramesPerSecond = UIScreen.main.maximumFramesPerSecond
    }

    public var isRunning: Bool { link != nil }

    public func start() {
        guard link == nil else { return }
        let proxy = DisplayLinkProxy(owner: self)
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick(_:)))
        let maximum = Float(maximumFramesPerSecond)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: maximum, preferred: maximum)
        link.add(to: .main, forMode: .common)
        self.link = link
        resetWindow()
    }

    public func stop() {
        link?.invalidate()
        link = nil
    }

    fileprivate func tick(_ link: CADisplayLink) {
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

    private func resetWindow() {
        windowStart = 0
        lastTimestamp = 0
        frameCount = 0
        windowWorst = 0
    }
}

/// Breaks the retain cycle between `CADisplayLink` (which retains its target)
/// and the monitor.
@MainActor
private final class DisplayLinkProxy: NSObject {
    weak var owner: FrameRateMonitor?

    init(owner: FrameRateMonitor) {
        self.owner = owner
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let owner else {
            link.invalidate()
            return
        }
        owner.tick(link)
    }
}
#endif
