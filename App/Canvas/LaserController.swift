import QuartzCore
import UIKit
import XoppCore

/// Drives laser pointer trails on `LaserOverlayView` with a `CADisplayLink` that runs only
/// while a laser session is on screen (pen down, grace period, or fade; TLS-01).
/// Never touches the document, undo history, or tiles.
final class LaserController {
    let laser = Laser()
    private(set) var isDown = false
    private(set) var framesPainted = 0
    /// Time from the last pen-up to the session's removal (≈ `Laser.lifetimeMs`), `-1` before the first.
    private(set) var lastFadeMs: Double = -1

    // Test facts for the debug report (TLS-01 UI tests).
    /// Sessions started since launch (a pen-down while ink is on screen continues the session instead).
    private(set) var sessionCount = 0
    /// Session alpha at the moment a pen-down continued a session: `1` in the grace period, `< 1` in the fade.
    private(set) var lastContinueAlpha: Double = -1
    /// Time from the last pen-up to the first frame painted below full opacity, for the latest session.
    private(set) var lastGraceMs: Double = -1
    /// Frames painted below full opacity in the latest session.
    private(set) var fadeFrames = 0
    /// Strokes painted in the latest frame; all of them are drawn with the one session alpha.
    private(set) var lastFrameTrails = 0
    /// Session alpha of the latest painted frame.
    private(set) var lastFrameAlpha: Double = -1

    /// Fired when a trail starts, finishes, paints its first frame, starts fading, or finishes fading.
    var onStateChange: (() -> Void)?

    private weak var overlay: LaserOverlayView?
    private weak var scrollView: DocumentScrollView?
    private let clock: () -> Double
    private var displayLink: CADisplayLink?
    private var lastEndAt: Double?
    private var reportedFirstFrame = false
    private var reportedFade = false

    /// Weak proxy so `CADisplayLink` never retains `LaserController`.
    private final class DisplayLinkProxy: NSObject {
        weak var owner: LaserController?
        init(_ owner: LaserController) { self.owner = owner }
        @objc func step() { owner?.tick() }
    }

    init(
        overlay: LaserOverlayView,
        scrollView: DocumentScrollView,
        clock: @escaping () -> Double = { CACurrentMediaTime() * 1000 }
    ) {
        self.overlay = overlay
        self.scrollView = scrollView
        self.clock = clock
        overlay.render = { [weak self] context, bounds in
            self?.draw(in: context, bounds: bounds)
        }
    }

    deinit {
        stopDisplayLink()
    }

    var isActive: Bool { laser.isActive }
    var isAnimating: Bool { displayLink != nil }
    var trailCount: Int { laser.trails.count }
    var totalPoints: Int { laser.trails.reduce(0) { $0 + $1.points.count } }
    /// Opacity every stroke of the session is drawn with right now (`0` with no session).
    var alpha: Double { laser.alpha(at: clock()) }
    /// `idle`, `down`, `grace` or `fading`.
    var phase: String {
        let now = clock()
        if !laser.isActive { return "idle" }
        if laser.isDown { return "down" }
        return laser.isFading(at: now) ? "fading" : "grace"
    }

    func begin(page: Int, x: Double, y: Double) {
        let now = clock()
        if isDown {
            laser.end(at: now)
        }
        let continuing = laser.isActive
        let alphaBefore = laser.alpha(at: now)
        laser.start(page: page, x: x, y: y)
        isDown = laser.trails.last?.isDown == true
        guard isDown else { return }
        if continuing {
            lastContinueAlpha = alphaBefore
        } else {
            sessionCount += 1
            lastGraceMs = -1
            fadeFrames = 0
        }
        lastEndAt = nil
        reportedFade = false
        reportedFirstFrame = false
        startDisplayLinkIfNeeded()
        overlay?.setNeedsDisplay()
        onStateChange?()
    }

    func move(x: Double, y: Double) {
        guard isDown else { return }
        laser.add(x: x, y: y)
        overlay?.setNeedsDisplay()
    }

    func end() {
        guard isDown else { return }
        isDown = false
        let now = clock()
        lastEndAt = now
        laser.end(at: now)
        startDisplayLinkIfNeeded()
        overlay?.setNeedsDisplay()
        onStateChange?()
    }

    /// Drops an in-progress trail that was cancelled (pinch starts, palm rejection, tool change).
    /// The rest of the session behaves as if the pen had just lifted: its grace period starts now.
    func cancelActive() {
        guard isDown else { return }
        isDown = false
        let now = clock()
        laser.cancelActive(at: now)
        if laser.isActive {
            lastEndAt = now
            startDisplayLinkIfNeeded()
        } else {
            lastEndAt = nil
            stopDisplayLink()
        }
        overlay?.setNeedsDisplay()
        onStateChange?()
    }

    /// Drops every trail immediately and stops animation (document switch or view teardown).
    func clear() {
        isDown = false
        lastEndAt = nil
        reportedFade = false
        stopDisplayLink()
        guard laser.isActive else { return }
        laser.clear()
        overlay?.setNeedsDisplay()
        onStateChange?()
    }

    func viewportChanged() {
        guard laser.isActive else { return }
        overlay?.setNeedsDisplay()
    }

    private func startDisplayLinkIfNeeded() {
        guard displayLink == nil else { return }
        let proxy = DisplayLinkProxy(self)
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.step))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    /// Runs every frame while a session is on screen. During the grace period nothing changes on
    /// screen, but the link keeps running so the fade starts on time.
    private func tick() {
        let now = clock()
        let hadTrails = !laser.prune(at: now).isEmpty
        if hadTrails {
            let fading = laser.isFading(at: now)
            if fading || !laser.isActive {
                overlay?.setNeedsDisplay()
            }
            if fading && !reportedFade {
                reportedFade = true
                onStateChange?()
            }
            if !laser.isActive {
                reportedFade = false
                if let ended = lastEndAt {
                    lastFadeMs = now - ended
                    lastEndAt = nil
                }
                stopDisplayLink()
                onStateChange?()
            }
        } else {
            stopDisplayLink()
        }
    }

    /// Draws all visible trails in screen points (widths stay 9 pt / 3.5 pt at any zoom).
    func draw(in context: CGContext, bounds: CGRect) {
        guard laser.isActive, let scrollView else { return }
        let now = clock()
        let zoom = max(scrollView.zoomScale, 0.0001)
        let offset = scrollView.contentOffset
        let pageViews = scrollView.pageViews
        var paintedAny = false
        var paintedTrails = 0
        // One alpha for the whole session (TLS-01): every stroke fades together.
        let alpha = laser.alpha(at: now)
        guard alpha > 0 else { return }

        context.setLineCap(.round)
        context.setLineJoin(.round)

        for trail in laser.trails {
            guard !trail.points.isEmpty else { continue }
            guard pageViews.indices.contains(trail.page) else { continue }

            let pageFrame = pageViews[trail.page].frame
            let pageRect = CGRect(
                x: pageFrame.minX * zoom - offset.x,
                y: pageFrame.minY * zoom - offset.y,
                width: pageFrame.width * zoom,
                height: pageFrame.height * zoom
            )
            guard pageRect.intersects(bounds) else { continue }

            let path = CGMutablePath()
            let first = trail.points[0]
            let firstPoint = CGPoint(
                x: (pageFrame.minX + first.x) * zoom - offset.x,
                y: (pageFrame.minY + first.y) * zoom - offset.y
            )
            path.move(to: firstPoint)
            if trail.points.count == 1 {
                path.addLine(to: CGPoint(x: firstPoint.x + 0.01, y: firstPoint.y))
            } else {
                for point in trail.points.dropFirst() {
                    let screen = CGPoint(
                        x: (pageFrame.minX + point.x) * zoom - offset.x,
                        y: (pageFrame.minY + point.y) * zoom - offset.y
                    )
                    path.addLine(to: screen)
                }
            }

            context.saveGState()
            context.clip(to: pageRect)

            // Outer soft glow: rgba(255, 60, 60, 0.35), 9 pt wide.
            context.addPath(path)
            context.setStrokeColor(UIColor(
                red: CGFloat(Laser.glowColor.r) / 255,
                green: CGFloat(Laser.glowColor.g) / 255,
                blue: CGFloat(Laser.glowColor.b) / 255,
                alpha: CGFloat(Laser.glowAlpha * alpha)
            ).cgColor)
            context.setLineWidth(CGFloat(Laser.glowWidth))
            context.strokePath()

            // Inner bright core: #ff2b2b, 3.5 pt wide.
            context.addPath(path)
            context.setStrokeColor(UIColor(
                red: CGFloat(Laser.coreColor.r) / 255,
                green: CGFloat(Laser.coreColor.g) / 255,
                blue: CGFloat(Laser.coreColor.b) / 255,
                alpha: CGFloat(alpha)
            ).cgColor)
            context.setLineWidth(CGFloat(Laser.coreWidth))
            context.strokePath()

            context.restoreGState()
            paintedAny = true
            paintedTrails += 1
        }

        if paintedAny, alpha < 1 {
            if fadeFrames == 0, let up = laser.lastUp {
                lastGraceMs = now - up
            }
            fadeFrames += 1
        }

        if paintedAny {
            framesPainted += 1
            lastFrameTrails = paintedTrails
            lastFrameAlpha = alpha
            if !reportedFirstFrame {
                reportedFirstFrame = true
                onStateChange?()
            }
        }
    }
}
