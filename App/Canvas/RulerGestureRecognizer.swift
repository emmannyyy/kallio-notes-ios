import UIKit
import XoppCore

/// Fingers and pointers on the ruler (SHP-10). One on the body moves it, one on the knob turns it, two
/// (at least one on the ruler) move and turn it together. Apple Pencil is never delivered here, so it
/// only draws. While a finger holds the ruler the canvas does not pan or zoom.
final class RulerGestureRecognizer: UIGestureRecognizer {
    /// The touch lands on the ruler and nothing is drawn over it there.
    var isOnRuler: (UITouch) -> Bool = { _ in false }
    /// False for a palm, or while the pen is writing.
    var canMove: (UITouch) -> Bool = { _ in true }
    var pose: () -> ScreenRuler? = { nil }
    var apply: (ScreenRuler, Bool) -> Void = { _, _ in }
    /// The fingers belong to the ruler now: stop any pan, pinch or finger stroke that began with them.
    var onClaim: () -> Void = {}
    var onFinish: () -> Void = {}
    /// Recognisers this one never stops: the pencil draws while a finger holds the ruler.
    var neverPrevents: [UIGestureRecognizer] = []

    /// A finger is holding the ruler.
    var isHolding: Bool { !held.isEmpty }

    private var held: [UITouch] = []
    /// Fingers that came down beside the ruler first. One is adopted if its partner lands on the ruler.
    private var waiting: [(touch: UITouch, at: CGPoint, time: TimeInterval)] = []
    private var base: ScreenRuler?
    private var baseTouches: [Pt] = []
    private var turningKnob = false
    private var movedSinceClaim = false

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        allowedTouchTypes = [
            NSNumber(value: UITouch.TouchType.direct.rawValue),
            NSNumber(value: UITouch.TouchType.indirectPointer.rawValue),
        ]
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool {
        !neverPrevents.contains(other)
    }

    override func canBePrevented(by other: UIGestureRecognizer) -> Bool {
        false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard pose() != nil else {
            for touch in touches { ignore(touch, for: event) }
            return
        }
        var joined = false
        // Ruler contacts first, so two fingers landing together are both taken.
        for touch in touches.sorted(by: { isOnRuler($0) && !isOnRuler($1) }) {
            if held.count >= 2 {
                ignore(touch, for: event)
            } else if isOnRuler(touch) {
                if canMove(touch) {
                    held.append(touch)
                    joined = true
                } else {
                    ignore(touch, for: event)
                }
            } else if !held.isEmpty, canMove(touch) {
                held.append(touch)
                joined = true
            } else {
                waiting.append((touch, touch.location(in: view), touch.timestamp))
            }
        }
        if held.count == 1, let partner = recentWaiting(at: held[0].timestamp) {
            held.append(partner)
            joined = true
        }
        guard joined else { return }
        waiting.removeAll { entry in held.contains(entry.touch) }
        rebase()
        movedSinceClaim = false
        state = state == .possible ? .began : .changed
        onClaim()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard !held.isEmpty, held.contains(where: touches.contains), let base else { return }
        if !movedSinceClaim {
            movedSinceClaim = true
            // A pan that saw the same event after the claim is stopped here.
            onClaim()
        }
        let now = held.map(point)
        if held.count == 2, baseTouches.count == 2 {
            let next = base.twoFingers(from: baseTouches[0], baseTouches[1], to: now[0], now[1])
            apply(next, abs(next.angle - base.angle) > 0.0001)
        } else if let start = baseTouches.first, let current = now.first {
            if turningKnob {
                apply(base.knobTurn(from: start, to: current), true)
            } else {
                apply(base.moved(dx: current.x - start.x, dy: current.y - start.y), false)
            }
        }
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches)
    }

    override func reset() {
        super.reset()
        let wasHolding = !held.isEmpty
        held.removeAll()
        waiting.removeAll()
        base = nil
        baseTouches = []
        turningKnob = false
        if wasHolding { onFinish() }
    }

    private func lift(_ touches: Set<UITouch>) {
        waiting.removeAll { touches.contains($0.touch) }
        let before = held.count
        held.removeAll { touches.contains($0) }
        if before > 0, held.isEmpty {
            onFinish()
            state = .ended
        } else if held.count < before {
            // One of two lifted: the other carries on from here.
            rebase()
            turningKnob = false
        } else if held.isEmpty, waiting.isEmpty, state == .possible {
            state = .failed
        }
    }

    private func rebase() {
        base = pose()
        baseTouches = held.map(point)
        turningKnob = false
        if held.count == 1, let base, let first = baseTouches.first {
            turningKnob = base.hit(x: first.x, y: first.y) == .rotate
        }
    }

    private func recentWaiting(at time: TimeInterval) -> UITouch? {
        waiting.last { entry in
            let now = entry.touch.location(in: view)
            return time - entry.time < 0.4 && hypot(now.x - entry.at.x, now.y - entry.at.y) < 12 && canMove(entry.touch)
        }?.touch
    }

    private func point(_ touch: UITouch) -> Pt {
        let location = touch.location(in: view)
        return Pt(x: Double(location.x), y: Double(location.y))
    }
}
