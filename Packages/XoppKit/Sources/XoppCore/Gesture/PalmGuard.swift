import Foundation

/// Palm guard thresholds, ported from `ui/palm.ts`. Times are milliseconds, distances are points.
/// iPadOS already separates Pencil from finger; these rules are what remains.

public let panSlop: Double = 8
public let pinchSlopRatio = 0.06
public let pinchSlop: Double = 8
public let rollbackMs: Double = 250
public let rollbackActiveMs: Double = 1000
public let rollbackMove: Double = 48
public let penQuietMs: Double = 300
public let palmSize: Double = 90
public let tapMs: Double = 250
public let tapSlop: Double = 8
public let tapPenQuietMs: Double = 1000
public let tapSpreadMin: Double = 40
public let tapSpreadMax: Double = 500

public struct PalmPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct TouchGestureState: Equatable, Sendable {
    public var startedAt: Double
    public var active: Bool
    public var endedAt: Double?
    public var moved: Double
    public var zoomed: Bool

    public init(startedAt: Double, active: Bool, endedAt: Double?, moved: Double, zoomed: Bool) {
        self.startedAt = startedAt
        self.active = active
        self.endedAt = endedAt
        self.moved = moved
        self.zoomed = zoomed
    }
}

public struct TapInfo: Equatable, Sendable {
    public var startedAt: Double
    public var fingers: Int
    public var spread: Double

    public init(startedAt: Double, fingers: Int, spread: Double) {
        self.startedAt = startedAt
        self.fingers = fingers
        self.spread = spread
    }
}

/// A touch that lands just after the pen, or one the size of a palm, is ignored.
/// Only contact counts. Hover does not update `lastPenAt`.
public func rejectTouch(width: Double = 0, height: Double = 0, time: Double, lastPenAt: Double?) -> Bool {
    if width >= palmSize || height >= palmSize { return true }
    guard let lastPenAt else { return false }
    let age = time - lastPenAt
    return age >= 0 && age < penQuietMs
}

/// Once a pen has been seen, a finger only draws when Finger draws is on.
public func fingerDraws(_ penSeen: Bool, _ allowFingerDraw: Bool) -> Bool {
    !penSeen || allowFingerDraw
}

public func panStarted(_ start: PalmPoint, _ now: PalmPoint) -> Bool {
    hypot(now.x - start.x, now.y - start.y) >= panSlop
}

public func pinchStarted(startDistance: Double, distance: Double, startMid: PalmPoint, mid: PalmPoint) -> Bool {
    if startDistance > 0 && abs(distance / startDistance - 1) >= pinchSlopRatio { return true }
    return hypot(mid.x - startMid.x, mid.y - startMid.y) >= pinchSlop
}

/// A pen landing on a touch gesture puts the scroll and zoom back, when the touch looks like a palm.
public func shouldRollBack(_ gesture: TouchGestureState?, penAt: Double) -> Bool {
    guard let gesture else { return false }
    let age = penAt - gesture.startedAt
    if age <= rollbackMs { return true }
    if gesture.active && age <= rollbackActiveMs { return true }
    let recent = gesture.active || (gesture.endedAt != nil && penAt - gesture.endedAt! <= rollbackMs)
    return recent && gesture.moved < rollbackMove && !gesture.zoomed
}

public func isTap(startedAt: Double, endedAt: Double, maxMove: Double) -> Bool {
    endedAt - startedAt <= tapMs && maxMove < tapSlop
}

public func tapAllowed(_ tap: TapInfo, lastPenAt: Double?) -> Bool {
    if let lastPenAt, tap.startedAt - lastPenAt < tapPenQuietMs { return false }
    if tap.fingers == 2 {
        return tap.spread >= tapSpreadMin && tap.spread <= tapSpreadMax
    }
    return true
}

public func revealTapAllowed(startedAt: Double, lastPenAt: Double?) -> Bool {
    lastPenAt == nil || startedAt - lastPenAt! >= tapPenQuietMs
}
