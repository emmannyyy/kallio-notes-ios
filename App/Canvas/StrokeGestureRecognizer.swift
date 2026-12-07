import UIKit

/// Pencil (and finger, when "Finger draws" is on) stroke recogniser.
/// Coalesced and predicted touches are read by the canvas; this type only delivers the touch.
final class StrokeGestureRecognizer: UIGestureRecognizer {
    var fingerDraws = false
    /// Return false to ignore the touch (a toolbar button, or a finger while fingers scroll).
    var accepts: ((UITouch, UIEvent) -> Bool)?
    /// A finger or pointer that belongs to something else (the ruler). The Pencil is never asked.
    var ignoresTouch: ((UITouch) -> Bool)?
    var isTrackingFinger: Bool { tracked != nil && !trackedIsPencil }
    var onBegin: ((UITouch, UIEvent) -> Void)?
    var onMove: ((UITouch, UIEvent) -> Void)?
    var onEnd: ((UITouch, UIEvent) -> Void)?
    var onCancel: (() -> Void)?
    var onEstimate: ((UITouch) -> Void)?
    /// A finger stroke stayed at `.possible` until it moved. The page can now be locked.
    var onArmed: (() -> Void)?
    private var tracked: ObjectIdentifier?
    private var trackedIsPencil = false
    private var beganAt: TimeInterval = 0
    private var beganPoint: CGPoint = .zero
    private var inkMoved: CGFloat = 0
    /// `.began` has been sent. A finger waits for 8 pt or 150 ms so a second finger can still pinch.
    private var armed = false

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        allowedTouchTypes = [
            NSNumber(value: UITouch.TouchType.pencil.rawValue),
            NSNumber(value: UITouch.TouchType.indirectPointer.rawValue),
        ]
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        cancelsTouchesInView = false
    }

    func setFingerDraws(_ on: Bool) {
        fingerDraws = on
        var types = [
            NSNumber(value: UITouch.TouchType.pencil.rawValue),
            NSNumber(value: UITouch.TouchType.indirectPointer.rawValue),
        ]
        if on {
            types.append(NSNumber(value: UITouch.TouchType.direct.rawValue))
        }
        allowedTouchTypes = types
    }

    override func reset() {
        super.reset()
        tracked = nil
        trackedIsPencil = false
        inkMoved = 0
        armed = false
    }

    override func touchesBegan(_ incoming: Set<UITouch>, with event: UIEvent) {
        var touches = incoming
        for touch in incoming where touch.type != .pencil && ignoresTouch?(touch) == true {
            ignore(touch, for: event)
            touches.remove(touch)
        }
        if touches.isEmpty { return }
        if tracked != nil, !trackedIsPencil, let pencil = touches.first(where: { $0.type == .pencil }) {
            takeOver(with: pencil, event: event)
            return
        }
        if tracked != nil {
            // A second finger before the stroke is armed: cancel so pinch and pan can begin.
            // Fingers rarely land in the same event, so this is the path that matters.
            if !trackedIsPencil, !armed, fingerDraws,
               touches.contains(where: { $0.type == .direct && ObjectIdentifier($0) != tracked }) {
                onCancel?()
                state = .failed
            }
            return
        }
        guard state == .possible, tracked == nil else { return }
        let directs = touches.filter { $0.type == .direct }
        if fingerDraws, touches.first(where: { $0.type == .pencil }) == nil, directs.count >= 2 {
            state = .failed
            return
        }
        guard let touch = touches.first(where: { $0.type == .pencil })
            ?? touches.first(where: { $0.type == .indirectPointer })
            ?? touches.first else { return }
        let immediate = touch.type == .pencil || touch.type == .indirectPointer
        if accepts?(touch, event) == false {
            state = .failed
            return
        }
        // A finger stays `.possible` until it has clearly drawn, so pan and pinch are still waiting.
        beginTracking(touch, event: event, arm: immediate)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if tracked != nil, !trackedIsPencil, let pencil = touches.first(where: { $0.type == .pencil }) {
            takeOver(with: pencil, event: event)
            return
        }
        guard let touch = trackedTouch(in: touches) else { return }
        let point = touch.location(in: view)
        inkMoved = max(inkMoved, hypot(point.x - beganPoint.x, point.y - beganPoint.y))
        if !armed {
            let age = touch.timestamp - beganAt
            if inkMoved < 8, age < 0.15 {
                onMove?(touch, event)
                return
            }
            arm()
        }
        guard state == .began || state == .changed else { return }
        state = .changed
        onMove?(touch, event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = trackedTouch(in: touches) else { return }
        if !armed {
            arm()
        }
        onEnd?(touch, event)
        state = .ended
    }

    override func touchesEstimatedPropertiesUpdated(_ touches: Set<UITouch>) {
        // Match by `estimationUpdateIndex`, not by touch identity. The touches in this
        // callback are not guaranteed to be the live touch object.
        for touch in touches {
            onEstimate?(touch)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard trackedTouch(in: touches) != nil || tracked != nil else { return }
        onCancel?()
        if armed || state == .began || state == .changed {
            state = .cancelled
        } else {
            state = .failed
        }
    }

    /// Throw away a finger stroke and let the Pencil draw. The web does the same with `rollBackTouch`.
    private func takeOver(with pencil: UITouch, event: UIEvent) {
        let wasArmed = armed || state == .began || state == .changed
        onCancel?()
        beginTracking(pencil, event: event, arm: true)
        if wasArmed, state == .began {
            state = .changed
        }
    }

    private func beginTracking(_ touch: UITouch, event: UIEvent, arm shouldArm: Bool) {
        tracked = ObjectIdentifier(touch)
        trackedIsPencil = touch.type == .pencil
        beganAt = touch.timestamp
        beganPoint = touch.location(in: view)
        inkMoved = 0
        armed = shouldArm
        if shouldArm, state == .possible {
            state = .began
        }
        onBegin?(touch, event)
        if shouldArm {
            onArmed?()
        }
    }

    private func arm() {
        armed = true
        if state == .possible {
            state = .began
        }
        onArmed?()
    }

    private func trackedTouch(in touches: Set<UITouch>) -> UITouch? {
        guard let tracked else { return nil }
        return touches.first { ObjectIdentifier($0) == tracked }
    }
}
