import UIKit
import XoppCore

/// Two-finger tap undoes, three-finger tap redoes, three-finger pinch and swipe copy, paste, undo, and redo.
/// It stays at `.possible` until the fingers lift, so a pinch-zoom or a two-finger scroll can run at the same time.
/// A palm-sized contact, or the pen still being down, produces no command.
final class MultiTouchCommandRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    struct Sample {
        var id: Int
        var phase: Phase
        var x: Double
        var y: Double
        var time: Double
        var major: Double

        enum Phase { case began, moved, ended, cancelled }
    }

    var onCommand: ((TouchCommand) -> Void)?
    var onThreeFingers: ((Bool) -> Void)?
    var penIsDown: () -> Bool = { false }
    var lastPenAt: () -> Double? = { nil }
    /// A finger on the ruler is not part of a tap or swipe command.
    var ignoresTouch: (UITouch) -> Bool = { _ in false }

    private struct Finger {
        var start = CGPoint.zero
        var current = CGPoint.zero
        var moved: CGFloat = 0
        var major: CGFloat = 0
        var down = true
    }

    private var fingers: [Int: Finger] = [:]
    private var order: [Int] = []
    private var startedAt = 0.0
    private var blocked = false
    private var sawThree = false

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches where !ignoresTouch(touch) {
            accept(sample(touch, .began))
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            accept(sample(touch, .moved))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            if let command = accept(sample(touch, .ended)) {
                onCommand?(command)
                state = .ended
            }
        }
        if fingers.isEmpty, state == .possible || state == .began {
            state = .failed
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            _ = accept(sample(touch, .cancelled))
        }
        state = .cancelled
    }

    override func reset() {
        fingers.removeAll()
        order.removeAll()
        blocked = false
        sawThree = false
        super.reset()
    }

    /// The same decisions the live touches make. Returns a command when the last finger of a gesture lifts.
    @discardableResult
    func accept(_ sample: Sample) -> TouchCommand? {
        switch sample.phase {
        case .began:
            if fingers.isEmpty {
                startedAt = sample.time
                blocked = false
                sawThree = false
                order.removeAll()
            }
            var finger = Finger()
            finger.start = CGPoint(x: sample.x, y: sample.y)
            finger.current = finger.start
            finger.major = CGFloat(sample.major)
            fingers[sample.id] = finger
            order.append(sample.id)
            if blocks(sample) { blocked = true }
            if fingers.values.filter(\.down).count == 3, !sawThree {
                sawThree = true
                onThreeFingers?(true)
            }
            return nil
        case .moved:
            guard var finger = fingers[sample.id] else { return nil }
            let point = CGPoint(x: sample.x, y: sample.y)
            finger.moved = max(finger.moved, hypot(point.x - finger.start.x, point.y - finger.start.y))
            finger.current = point
            if blocks(sample) { blocked = true }
            fingers[sample.id] = finger
            return nil
        case .cancelled:
            fingers[sample.id]?.down = false
            if fingers.values.allSatisfy({ !$0.down }) {
                finishThree()
                fingers.removeAll()
            }
            return nil
        case .ended:
            guard var finger = fingers[sample.id] else { return nil }
            let point = CGPoint(x: sample.x, y: sample.y)
            finger.moved = max(finger.moved, hypot(point.x - finger.start.x, point.y - finger.start.y))
            finger.current = point
            finger.down = false
            fingers[sample.id] = finger
            guard fingers.values.allSatisfy({ !$0.down }) else { return nil }
            let command = blocked ? nil : commandAtLift(endedAt: sample.time)
            finishThree()
            fingers.removeAll()
            order.removeAll()
            return command
        }
    }

    private func blocks(_ sample: Sample) -> Bool {
        fingerContactBlocksCommand(FingerContact(
            penDown: penIsDown(),
            width: sample.major * 2,
            height: sample.major * 2,
            time: sample.time,
            lastPenAt: lastPenAt()
        ))
    }

    private func finishThree() {
        if sawThree { onThreeFingers?(false) }
        sawThree = false
    }

    private func commandAtLift(endedAt: Double) -> TouchCommand? {
        let alive = order.compactMap { fingers[$0] }
        guard alive.count == 2 || alive.count == 3 else { return nil }
        let maxMove = alive.map { Double($0.moved) }.max() ?? 0
        let spread = fingerGap(alive)
        let tap = FingerTap(
            startedAt: startedAt,
            endedAt: endedAt,
            maxMove: maxMove,
            fingers: alive.count,
            spread: spread,
            lastPenAt: lastPenAt(),
            palmDown: blocked || penIsDown()
        )
        if let command = classifyFingerTap(tap) { return command }
        guard alive.count == 3 else { return nil }
        let start = meanSpread(alive.map(\.start))
        let end = meanSpread(alive.map(\.current))
        return classifyThreeFinger(ThreeFingerMotion(
            startSpread: start.spread,
            endSpread: end.spread,
            dx: Double(end.centre.x - start.centre.x),
            dy: Double(end.centre.y - start.centre.y)
        ))
    }

    private func fingerGap(_ fingers: [Finger]) -> Double {
        guard fingers.count >= 2 else { return 0 }
        let a = fingers[0].start
        let b = fingers[1].start
        return Double(hypot(a.x - b.x, a.y - b.y))
    }

    private func meanSpread(_ points: [CGPoint]) -> (centre: CGPoint, spread: Double) {
        guard !points.isEmpty else { return (.zero, 0) }
        let cx = points.reduce(0) { $0 + $1.x } / CGFloat(points.count)
        let cy = points.reduce(0) { $0 + $1.y } / CGFloat(points.count)
        let spread = points.reduce(0.0) { $0 + hypot(Double($1.x) - Double(cx), Double($1.y) - Double(cy)) } / Double(points.count)
        return (CGPoint(x: cx, y: cy), spread)
    }

    private func sample(_ touch: UITouch, _ phase: Sample.Phase) -> Sample {
        let point = touch.location(in: view)
        let id = Int(bitPattern: ObjectIdentifier(touch))
        return Sample(id: id, phase: phase, x: point.x, y: point.y, time: touch.timestamp * 1000, major: touch.majorRadius)
    }
}
