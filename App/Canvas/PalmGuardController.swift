import UIKit
import XoppCore

/// Applies `PalmGuard` to the scroll view. Hover does not come through here: only contact updates the quiet time.
/// A palm that was already down is dropped because pan and pinch are disabled for the stroke, not by remembering touch identities.
final class PalmGuardController: NSObject {
    private(set) var lastPenAt: Double?
    private var gesture: TouchGestureState?
    private var savedOffset = CGPoint.zero
    private var savedZoom: CGFloat = 1
    private var hasSaved = false
    private weak var scrollView: DocumentScrollView?

    func attach(_ scrollView: DocumentScrollView) {
        self.scrollView = scrollView
        scrollView.panGestureRecognizer.addTarget(self, action: #selector(watchGesture(_:)))
        scrollView.pinchGestureRecognizer?.addTarget(self, action: #selector(watchGesture(_:)))
        scrollView.rejectsTouch = { [weak self] _, touch in
            self?.shouldReject(touch) ?? false
        }
    }

    func shouldReject(_ touch: UITouch) -> Bool {
        let size = Double(touch.majorRadius * 2)
        return rejectTouch(width: size, height: size, time: touch.timestamp * 1000, lastPenAt: lastPenAt)
    }

    /// Pen contact (down, move, or up). Not hover.
    func notePen(at time: Double) {
        lastPenAt = time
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
