import AppKit
import QuartzCore

/// One callback per display frame while running. Uses the view's display link; if no tick
/// arrives within 200 ms (the window is not on a display) it falls back to a 60 Hz timer.
final class FrameTicker {
    /// The argument is the frame's timestamp in seconds (the vsync time on the display link).
    var onFrame: ((CFTimeInterval) -> Void)?
    private(set) var isRunning = false
    /// True while the fallback timer is driving the frames.
    var usesTimer: Bool { timer != nil }
    private var link: CADisplayLink?
    private var timer: Timer?
    private var watchdog: Timer?
    private var linkTicks = 0

    /// A display link retains its target; this proxy keeps the ticker free to deinit.
    private final class Target: NSObject {
        weak var ticker: FrameTicker?

        @objc func tick(_ link: CADisplayLink) {
            ticker?.linkFired(link.timestamp)
        }
    }

    deinit {
        invalidate()
    }

    /// Call when the view is in a window.
    func attach(to view: NSView) {
        let wasRunning = isRunning
        invalidate()
        let target = Target()
        target.ticker = self
        let link = view.displayLink(target: target, selector: #selector(Target.tick(_:)))
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        self.link = link
        if wasRunning { start() }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        guard let link else {
            startTimer()
            return
        }
        link.isPaused = false
        let before = linkTicks
        let check = Timer(timeInterval: 0.2, repeats: false) { [weak self] _ in
            guard let self, self.isRunning, self.linkTicks == before else { return }
            self.startTimer()
        }
        RunLoop.main.add(check, forMode: .common)
        watchdog = check
    }

    func stop() {
        isRunning = false
        link?.isPaused = true
        stopTimers()
    }

    /// Drops the link. `attach(to:)` makes a new one; until then `start` uses the timer.
    func invalidate() {
        isRunning = false
        link?.invalidate()
        link = nil
        stopTimers()
    }

    private func stopTimers() {
        timer?.invalidate()
        timer = nil
        watchdog?.invalidate()
        watchdog = nil
    }

    private func startTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            guard let self, self.isRunning else { return }
            self.onFrame?(CACurrentMediaTime())
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func linkFired(_ timestamp: CFTimeInterval) {
        guard isRunning else { return }
        linkTicks += 1
        // The display is back: the link takes over from the timer.
        timer?.invalidate()
        timer = nil
        onFrame?(timestamp)
    }
}
