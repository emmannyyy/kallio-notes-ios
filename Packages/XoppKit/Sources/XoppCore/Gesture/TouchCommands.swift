import Foundation

/// What a two- or three-finger gesture asks the editor to do.
/// Thresholds match `Viewer.tsx` (pinch ratio 1.3 / 0.75, swipe 70 pt) and `ui/palm.ts` taps.
public enum TouchCommand: String, Equatable, Sendable {
    case undo
    case redo
    case copy
    case paste
}

/// Centroid movement and the mean finger distance from that centroid, at the start and the end.
public struct ThreeFingerMotion: Equatable, Sendable {
    public var startSpread: Double
    public var endSpread: Double
    public var dx: Double
    public var dy: Double

    public init(startSpread: Double, endSpread: Double, dx: Double, dy: Double) {
        self.startSpread = startSpread
        self.endSpread = endSpread
        self.dx = dx
        self.dy = dy
    }
}

/// Pinch out pastes, pinch in copies, swipe left undoes, swipe right redoes.
/// A change that is none of those is not a command.
public func classifyThreeFinger(_ motion: ThreeFingerMotion) -> TouchCommand? {
    let ratio = motion.endSpread / max(1, motion.startSpread)
    if ratio > 1.3 { return .paste }
    if ratio < 0.75 { return .copy }
    if abs(motion.dx) > 70 && abs(motion.dx) > abs(motion.dy) * 2 {
        return motion.dx < 0 ? .undo : .redo
    }
    return nil
}

/// A two- or three-finger tap, after every finger has lifted.
public struct FingerTap: Equatable, Sendable {
    public var startedAt: Double
    public var endedAt: Double
    public var maxMove: Double
    public var fingers: Int
    /// Distance between the two fingers of a two-finger tap. Ignored for three.
    public var spread: Double
    public var lastPenAt: Double?
    /// The pen is down, or one of the contacts is palm-sized.
    public var palmDown: Bool

    public init(
        startedAt: Double,
        endedAt: Double,
        maxMove: Double,
        fingers: Int,
        spread: Double,
        lastPenAt: Double?,
        palmDown: Bool = false
    ) {
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.maxMove = maxMove
        self.fingers = fingers
        self.spread = spread
        self.lastPenAt = lastPenAt
        self.palmDown = palmDown
    }
}

/// One sample of a multi-finger gesture. A command is refused while the pen is down,
/// while a contact is palm-sized, or inside the pen-quiet window (`ui/palm.ts`).
public struct FingerContact: Equatable, Sendable {
    public var penDown: Bool
    public var width: Double
    public var height: Double
    public var time: Double
    public var lastPenAt: Double?

    public init(penDown: Bool, width: Double, height: Double, time: Double, lastPenAt: Double?) {
        self.penDown = penDown
        self.width = width
        self.height = height
        self.time = time
        self.lastPenAt = lastPenAt
    }
}

/// True when this contact must not become an undo, redo, copy, or paste.
/// A palm-sized contact is refused, and so is anything inside the 1 s tap quiet
/// (a swipe 500 ms after the pen is still a palm). `rejectTouch` covers the shorter draw quiet.
public func fingerContactBlocksCommand(_ contact: FingerContact) -> Bool {
    if contact.penDown { return true }
    if rejectTouch(
        width: contact.width,
        height: contact.height,
        time: contact.time,
        lastPenAt: contact.lastPenAt
    ) {
        return true
    }
    if let last = contact.lastPenAt {
        let age = contact.time - last
        if age >= 0 && age < tapPenQuietMs { return true }
    }
    return false
}

/// Two fingers undo, three fingers redo. Not while the palm is down, not within a second of the pen,
/// and a two-finger tap must land 40…500 pt apart.
public func classifyFingerTap(_ tap: FingerTap) -> TouchCommand? {
    if tap.palmDown { return nil }
    guard isTap(startedAt: tap.startedAt, endedAt: tap.endedAt, maxMove: tap.maxMove) else { return nil }
    let info = TapInfo(startedAt: tap.startedAt, fingers: tap.fingers, spread: tap.spread)
    guard tapAllowed(info, lastPenAt: tap.lastPenAt) else { return nil }
    if tap.fingers == 2 { return .undo }
    if tap.fingers == 3 { return .redo }
    return nil
}
