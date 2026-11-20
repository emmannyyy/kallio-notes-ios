import UIKit
import XoppCore

/// Applies `PalmGuard` to the scroll view. Hover does not come through here: only contact updates the quiet time.
final class PalmGuardController: NSObject {
    private(set) var lastPenAt: Double?
    private var gesture: TouchGestureState?
    private var savedOffset = CGPoint.zero
    private var savedZoom: CGFloat = 1
    private var hasSaved = false
    /// Direct touches that were already down when the pen landed. They must not start a pan when the pen lifts.
    private var palmTouches = Set<ObjectIdentifier>()
    private weak var scrollView: DocumentScrollView?
    private var watch: UIGestureRecognizer?

    func attach(_ scrollView: DocumentScrollView) {
        self.scrollView = scrollView
        scrollView.panGestureRecognizer.addTarget(self, action: #selector(watchGesture(_:)))
        scrollView.pinchGestureRecognizer?.addTarget(self, action: #selector(watchGesture(_:)))
        scrollView.rejectsTouch = { [weak self] _, touch in
            self?.shouldReject(touch) ?? false
        }
        let watch = PalmTouchWatch()
        watch.cancelsTouchesInView = false
        watch.delaysTouchesBegan = false
        watch.onChange = { [weak self] touch, ended in
            let id = ObjectIdentifier(touch)
            if ended {
                self?.palmTouches.remove(id)
            }
        }
        scrollView.addGestureRecognizer(watch)
        self.watch = watch
    }

    func shouldReject(_ touch: UITouch) -> Bool {
        if palmTouches.contains(ObjectIdentifier(touch)) { return true }
        let size = Double(touch.majorRadius * 2)
        return rejectTouch(width: size, height: size, time: touch.timestamp * 1000, lastPenAt: lastPenAt)
    }

    /// Pen contact (down, move, or up). Not hover.
    func notePen(at time: Double, event: UIEvent?) {
        lastPenAt = time
        guard let touches = event?.allTouches else { return }
        for touch in touches where touch.type == .direct && touch.phase != .ended && touch.phase != .cancelled {
            palmTouches.insert(ObjectIdentifier(touch))
        }
    }

    /// Put the page back where the finger gesture started, before the pen-down anchor is built.
    @discardableResult
    func rollBackIfNeeded(penAt: Double) -> Bool {
        guard shouldRollBack(gesture, penAt: penAt), hasSaved, let scrollView else { return false }
        scrollView.performWithoutEvents {
            scrollView.setZoomScale(savedZoom, animated: false)
            scrollView.setContentOffset(savedOffset, animated: false)
        }
        scrollView.panGestureRecognizer.isEnabled = false
        scrollView.pinchGestureRecognizer?.isEnabled = false
        scrollView.panGestureRecognizer.isEnabled = true
        scrollView.pinchGestureRecognizer?.isEnabled = true
        gesture = nil
        hasSaved = false
        return true
    }

    /// A replay: the finger already panned, and the pen lands `ageMs` after that gesture began.
    func simulateGesture(savedOffset: CGPoint, savedZoom: CGFloat, startedAt: Double, moved: Double, active: Bool) {
        self.savedOffset = savedOffset
        self.savedZoom = savedZoom
        hasSaved = true
        gesture = TouchGestureState(startedAt: startedAt, active: active, endedAt: nil, moved: moved, zoomed: false)
    }

    @objc private func watchGesture(_ recognizer: UIGestureRecognizer) {
        guard let scrollView else { return }
        let now = ProcessInfo.processInfo.systemUptime * 1000
        if recognizer.state == .began {
            savedOffset = scrollView.contentOffset
            savedZoom = scrollView.zoomScale
            hasSaved = true
            gesture = TouchGestureState(startedAt: now, active: true, endedAt: nil, moved: 0, zoomed: false)
        }
        guard var gesture else { return }
        if let pan = recognizer as? UIPanGestureRecognizer {
            let translation = pan.translation(in: scrollView)
            gesture.moved = max(gesture.moved, Double(hypot(translation.x, translation.y)))
        }
        if let pinch = recognizer as? UIPinchGestureRecognizer, abs(pinch.scale - 1) > 0.02 {
            gesture.zoomed = true
        }
        if recognizer.state == .ended || recognizer.state == .cancelled || recognizer.state == .failed {
            gesture.active = false
            gesture.endedAt = now
        }
        self.gesture = gesture
    }
}

/// Sees finger contacts without beginning a gesture, so a palm that was down before the pen can be dropped when it lifts.
private final class PalmTouchWatch: UIGestureRecognizer {
    var onChange: ((UITouch, Bool) -> Void)?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches { onChange?(touch, false) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches { onChange?(touch, true) }
        if state == .possible { state = .failed }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches { onChange?(touch, true) }
        if state == .possible { state = .failed }
    }
}
