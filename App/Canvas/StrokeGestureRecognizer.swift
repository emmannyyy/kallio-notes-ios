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
    var onEstimate: ((UITouch) -> Void)?
    private var tracked: ObjectIdentifier?
    private var beganAt: TimeInterval = 0
    private var beganPoint: CGPoint = .zero
    private var inkMoved: CGFloat = 0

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
        inkMoved = 0
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if tracked != nil, state == .began || state == .changed {
            // A second finger, before the ink has moved, cancels the stroke so pan and pinch can run.
            if fingerDraws, touches.contains(where: { $0.type == .direct && ObjectIdentifier($0) != tracked }) {
                let age = (touches.first?.timestamp ?? beganAt) - beganAt
                if age <= 0.15 && inkMoved < 8 {
                    onCancel?()
                    state = .failed
                }
            }
            return
        }
        guard state == .possible, tracked == nil else { return }
        let directs = touches.filter { $0.type == .direct }
        if fingerDraws, touches.first(where: { $0.type == .pencil }) == nil, directs.count >= 2 {
            state = .failed
            return
        }
        guard let touch = touches.first(where: { $0.type == .pencil }) ?? touches.first else { return }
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
        beganAt = touch.timestamp
        beganPoint = touch.location(in: view)
        state = .began
        onBegin?(touch, event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = trackedTouch(in: touches), state == .began || state == .changed else { return }
        let point = touch.location(in: view)
        inkMoved = max(inkMoved, hypot(point.x - beganPoint.x, point.y - beganPoint.y))
        state = .changed
        onMove?(touch, event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = trackedTouch(in: touches) else { return }
        onEnd?(touch, event)
        state = .ended
    }

    override func touchesEstimatedPropertiesUpdated(_ touches: Set<UITouch>) {
        for touch in touches where tracked == ObjectIdentifier(touch) {
            onEstimate?(touch)
        }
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
