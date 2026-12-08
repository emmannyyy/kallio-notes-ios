import KallioEditor
import UIKit

/// Pencil hover draws a small cursor on its own layer. It is not contact: it does not
/// start the palm quiet time and it does not disable pan or pinch.
final class HoverController: NSObject {
    let layer = CAShapeLayer()
    /// Pencil hover, in the view the recognizer is attached to. Nil when the hover ends.
    var onHover: ((CGPoint?) -> Void)?
    /// The small blue cursor. The eraser draws its own ring instead.
    var cursorSuppressed = false
    private let hover = UIHoverGestureRecognizer()

    func attach(to view: UIView) {
        hover.addTarget(self, action: #selector(hover(_:)))
        hover.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        hover.cancelsTouchesInView = false
        view.addGestureRecognizer(hover)
        layer.fillColor = UIColor.systemBlue.withAlphaComponent(0.18).cgColor
        layer.strokeColor = UIColor.systemBlue.cgColor
        layer.lineWidth = 1
        layer.actions = NoAnimation.actions
        layer.isHidden = true
        view.layer.addSublayer(layer)
    }

    @objc private func hover(_ recognizer: UIHoverGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed:
            let point = recognizer.location(in: recognizer.view)
            if cursorSuppressed {
                layer.isHidden = true
            } else {
                let radius: CGFloat = 9
                layer.path = UIBezierPath(ovalIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)).cgPath
                layer.isHidden = false
            }
            onHover?(point)
        default:
            layer.isHidden = true
            onHover?(nil)
        }
    }
}
