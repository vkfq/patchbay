#if canImport(UIKit)
import QuartzCore
import UIKit

/// Calls a closure once per display frame, at the highest refresh rate the
/// screen allows, only while started.
///
/// Engines start a driver when they have motion to play and stop it when
/// they come to rest, so an idle screen costs no frames.
@MainActor
public final class FrameDriver {
    private var link: CADisplayLink?
    private let onFrame: @MainActor (CADisplayLink) -> Void

    public init(onFrame: @escaping @MainActor (CADisplayLink) -> Void) {
        self.onFrame = onFrame
    }

    public var isRunning: Bool { link != nil }

    public func start() {
        guard link == nil else { return }
        let proxy = FrameDriverProxy(driver: self)
        let link = CADisplayLink(target: proxy, selector: #selector(FrameDriverProxy.tick(_:)))
        let maximum = Float(Self.maximumFramesPerSecond)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, maximum), maximum: maximum, preferred: maximum)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    public func stop() {
        link?.invalidate()
        link = nil
    }

    fileprivate func tick(_ link: CADisplayLink) {
        onFrame(link)
    }

    /// Highest refresh rate of the screen the app is showing on.
    public static var maximumFramesPerSecond: Int {
        let screens = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.screen.maximumFramesPerSecond }
        return screens.max() ?? 60
    }
}

/// `CADisplayLink` retains its target; the proxy holds the driver weakly so
/// a forgotten driver does not live forever.
@MainActor
private final class FrameDriverProxy: NSObject {
    weak var driver: FrameDriver?

    init(driver: FrameDriver) {
        self.driver = driver
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let driver else {
            link.invalidate()
            return
        }
        driver.tick(link)
    }
}
#endif
