import UIKit
import XoppCore

extension UIView {
    /// For `hitTest` in a popover or strip: a touch that misses every control, but is within the
    /// 44 pt target of a small one, goes to it. `hit` is what UIKit found.
    func snappingToControl(_ point: CGPoint, hit: UIView?) -> UIView? {
        // Only fill the gaps: a control (or something inside one) was already found.
        var view = hit
        while let current = view, current !== self {
            if current is UIControl { return hit }
            view = current.superview
        }
        guard !isHidden, isUserInteractionEnabled, bounds.contains(point) else { return hit }
        let controls = subviews.compactMap { $0 as? UIControl }
            .filter { !$0.isHidden && $0.isEnabled && $0.isUserInteractionEnabled && $0.alpha > 0.01 }
        guard let index = touchTarget(at: point, frames: controls.map(\.frame)) else { return hit }
        return controls[index]
    }
}
