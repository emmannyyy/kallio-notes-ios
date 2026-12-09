import AppKit
import KallioEditor
import QuartzCore

/// The ring under the pointer while the eraser tool is active: a viewport-sized overlay above
/// the clip view, never hit-tested, holding a white halo and the ring on top of it. Page points
/// are multiplied by the magnification before they arrive here, so the ring shows what the
/// eraser will reach at the current zoom.
final class EraserRingView: NSView {
    /// Fixed dark ink over a white halo: the paper is white in dark mode too, so a colour that
    /// followed the appearance would vanish on it.
    private static let ringColor = CGColor(srgbRed: 0x1b / 255, green: 0x1f / 255, blue: 0x2a / 255, alpha: 0.8)
    private static let haloColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.85)

    private let halo = CAShapeLayer()
    private let ring = CAShapeLayer()

    /// Shown for the tests and the benchmark.
    var isRingVisible: Bool { !ring.isHidden }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.actions = NoAnimation.actions
        // The view is flipped, so a page point and the ring's own path agree on which way is down.
        layer?.isGeometryFlipped = true
        for shape in [halo, ring] {
            shape.fillColor = nil
            shape.actions = NoAnimation.actions
            shape.isHidden = true
            layer?.addSublayer(shape)
        }
        halo.strokeColor = Self.haloColor
        halo.lineWidth = 3
        ring.strokeColor = Self.ringColor
        ring.lineWidth = 1
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    // MARK: Ring

    /// A circle of `radius` points around `point`, in this view's coordinates.
    func show(at point: CGPoint, radius: CGFloat) {
        let box = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        let path = CGPath(ellipseIn: box, transform: nil)
        halo.path = path
        ring.path = path
        halo.isHidden = false
        ring.isHidden = false
    }

    func hide() {
        guard !ring.isHidden || !halo.isHidden else { return }
        halo.isHidden = true
        ring.isHidden = true
    }
}
