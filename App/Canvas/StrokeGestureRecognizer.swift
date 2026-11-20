import UIKit

/// Pencil (and finger, when "Finger draws" is on) stroke recogniser.
/// Coalesced and predicted touches are read by the canvas; this type only delivers the touch.
final class StrokeGestureRecognizer: UIGestureRecognizer {
    var fingerDraws = false
    /// Return false to ignore the touch (a toolbar button, or a finger while fingers scroll).
    var accepts: ((UITouch, UIEvent) -> Bool)?
    var onBegin: ((UITouch, UIEvent) -> Void)?
    var onMove: ((UITouch, UIEvent) -> Void)?
    var onEnd: ((UITouch, UIEvent) -> Void)?
    var onCancel: (() -> Void)?
    private var tracked: ObjectIdentifier?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        cancelsTouchesInView = false
    }

    func setFingerDraws(_ on: Bool) {
        fingerDraws = on
        var types = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        if on {
            types.append(NSNumber(value: UITouch.TouchType.direct.rawValue))
        }
        allowedTouchTypes = types
    }

    override func reset() {
        super.reset()
        tracked = nil
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible, tracked == nil, let touch = touches.first else { return }
        let pencil = touch.type == .pencil
        if !pencil && !fingerDraws {
            state = .failed
            return
        }
        if accepts?(touch, event) == false {
            state = .failed
            return
        }
        tracked = ObjectIdentifier(touch)
        state = .began
        onBegin?(touch, event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = trackedTouch(in: touches), state == .began || state == .changed else { return }
        state = .changed
        onMove?(touch, event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = trackedTouch(in: touches) else { return }
        onEnd?(touch, event)
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard trackedTouch(in: touches) != nil || tracked != nil else { return }
        onCancel?()
        state = .cancelled
    }

    private func trackedTouch(in touches: Set<UITouch>) -> UITouch? {
        guard let tracked else { return nil }
        return touches.first { ObjectIdentifier($0) == tracked }
    }
}
