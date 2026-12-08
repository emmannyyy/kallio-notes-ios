import KallioEditor
import QuartzCore
import UIKit

/// Viewport-sized overlay above the scroll view and wet ink, outside the tiles.
/// Page points are mapped using the live scroll offset and zoom on every draw, so laser
/// trails follow pan and zoom while keeping constant on-screen widths.
final class LaserOverlayView: UIView {
    var render: ((CGContext, CGRect) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        clearsContextBeforeDrawing = true
        contentMode = .redraw
        layer.actions = NoAnimation.actions
        layer.isOpaque = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        render?(context, bounds)
    }
}
