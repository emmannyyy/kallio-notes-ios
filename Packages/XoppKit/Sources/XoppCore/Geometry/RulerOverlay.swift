import Foundation

/// The on-screen ruler (SHP-10). It is held in screen points over the canvas, so it does not move
/// when the page scrolls, zooms or changes. The body has a fixed on-screen size; its centimetre ticks
/// are page centimetres at the current zoom. A stroke turns it into page coordinates with
/// `pageRuler`, then uses the same edge maths as before (`snapEdge`, `edgePoint`).

public let screenRulerThickness = 72.0
public let screenRulerMaxLength = 720.0
/// Distance of the turn knob from the right end, in screen points.
public let screenRulerKnobInset = 36.0
/// A touch this close to the knob centre turns the ruler.
public let screenRulerKnobSlop = 22.0

/// About 80% of the shorter side, at most 720 pt.
public func screenRulerLength(viewWidth: Double, viewHeight: Double) -> Double {
    let short = max(0, min(viewWidth, viewHeight))
    return min(screenRulerMaxLength, short * 0.8)
}

public struct ScreenRuler: Equatable, Sendable {
    /// Centre of the body, in canvas view points.
    public var cx: Double
    public var cy: Double
    /// Radians, clockwise on screen.
    public var angle: Double
    public var length: Double

    public init(cx: Double, cy: Double, angle: Double, length: Double) {
        self.cx = cx
        self.cy = cy
        self.angle = angle
        self.length = length
    }

    /// Level, in the middle of the usable part of the view.
    public static func placed(viewWidth: Double, viewHeight: Double, usable: Box) -> ScreenRuler {
        ScreenRuler(
            cx: (usable.minX + usable.maxX) / 2,
            cy: (usable.minY + usable.maxY) / 2,
            angle: 0,
            length: screenRulerLength(viewWidth: viewWidth, viewHeight: viewHeight)
        )
    }

    /// The same ruler as a `Ruler` in screen points (its origin is the left end of the top edge).
    public var screenModel: Ruler {
        let c = cos(angle)
        let s = sin(angle)
        let halfL = length / 2
        let halfT = screenRulerThickness / 2
        return Ruler(
            page: 0,
            x: cx - (halfL * c - halfT * s),
            y: cy - (halfL * s + halfT * c),
            angle: angle,
            length: length,
            thickness: screenRulerThickness
        )
    }

    public var knobCentre: Pt {
        toPage(screenModel, length - screenRulerKnobInset, screenRulerThickness / 2)
    }

    public func hit(x: Double, y: Double) -> RulerHit? {
        let knob = knobCentre
        if hypot(knob.x - x, knob.y - y) <= screenRulerKnobSlop { return .rotate }
        let local = toLocal(screenModel, x, y)
        let inside = local.s >= 0 && local.s <= length && local.t >= 0 && local.t <= screenRulerThickness
        return inside ? .body : nil
    }

    /// The ruler in a page's own points. `pageOriginOnScreen` is where page point (0, 0) is drawn.
    public func pageRuler(zoom: Double, pageOriginOnScreen origin: Pt, page: Int) -> Ruler {
        let z = max(zoom, 0.0001)
        let screen = screenModel
        return Ruler(
            page: page,
            x: (screen.x - origin.x) / z,
            y: (screen.y - origin.y) / z,
            angle: angle,
            length: length / z,
            thickness: screenRulerThickness / z
        )
    }

    public func moved(dx: Double, dy: Double) -> ScreenRuler {
        var next = self
        next.cx += dx
        next.cy += dy
        return next
    }

    /// Keeps the centre far enough inside `usable` that at least a third of the body shows at any angle.
    public func clamped(to usable: Box) -> ScreenRuler {
        let width = max(0, usable.maxX - usable.minX)
        let height = max(0, usable.maxY - usable.minY)
        // A circle of radius length / 6 round the centre stays on screen, so length / 3 of the body does.
        let margin = max(0, min(length / 6, width / 2, height / 2))
        var next = self
        next.cx = min(max(cx, usable.minX + margin), usable.maxX - margin)
        next.cy = min(max(cy, usable.minY + margin), usable.maxY - margin)
        return next
    }

    /// Rotation, Split View or Stage Manager: same relative place in the view, new length, still on screen.
    public func resized(
        fromWidth: Double,
        fromHeight: Double,
        toWidth: Double,
        toHeight: Double,
        usable: Box
    ) -> ScreenRuler {
        var next = self
        if fromWidth > 0, fromHeight > 0 {
            next.cx = cx / fromWidth * toWidth
            next.cy = cy / fromHeight * toHeight
        }
        next.length = screenRulerLength(viewWidth: toWidth, viewHeight: toHeight)
        return next.clamped(to: usable)
    }

    /// Two fingers: the point under their midpoint follows them and the ruler turns with the finger line,
    /// snapping to 15° within 3°.
    public func twoFingers(from a0: Pt, _ b0: Pt, to a1: Pt, _ b1: Pt) -> ScreenRuler {
        let mid0 = Pt(x: (a0.x + b0.x) / 2, y: (a0.y + b0.y) / 2)
        let mid1 = Pt(x: (a1.x + b1.x) / 2, y: (a1.y + b1.y) / 2)
        // Fingers on top of each other have no direction: move only.
        let usableLine = hypot(b0.x - a0.x, b0.y - a0.y) > 1 && hypot(b1.x - a1.x, b1.y - a1.y) > 1
        let turn = usableLine ? atan2(b1.y - a1.y, b1.x - a1.x) - atan2(b0.y - a0.y, b0.x - a0.x) : 0
        return rotated(by: turn, around: mid0).moved(dx: mid1.x - mid0.x, dy: mid1.y - mid0.y)
    }

    /// One finger or pointer on the knob: turns about the centre.
    public func knobTurn(from start: Pt, to current: Pt) -> ScreenRuler {
        let turn = atan2(current.y - cy, current.x - cx) - atan2(start.y - cy, start.x - cx)
        return rotated(by: turn, around: Pt(x: cx, y: cy))
    }

    private func rotated(by turn: Double, around pivot: Pt) -> ScreenRuler {
        // A turn too small to see must not snap a ruler that is being dragged.
        let target = abs(turn) < 1e-9 ? angle : snapRulerAngle(angle + turn)
        let applied = target - angle
        let ox = cx - pivot.x
        let oy = cy - pivot.y
        var next = self
        next.angle = atan2(sin(target), cos(target))
        next.cx = pivot.x + ox * cos(applied) - oy * sin(applied)
        next.cy = pivot.y + ox * sin(applied) + oy * cos(applied)
        return next
    }
}

/// Which edge a stroke starting at a page point follows: -1 top, +1 bottom, nil none.
/// With `onBodyLocks` (Apple Pencil) a start on the body takes the nearer edge, so it never draws
/// across the ruler and never moves it.
public func rulerStrokeSide(_ ruler: Ruler, _ x: Double, _ y: Double, zoom: Double, onBodyLocks: Bool) -> Int? {
    let local = toLocal(ruler, x, y)
    if local.s >= 0, local.s <= ruler.length, local.t >= 0, local.t <= ruler.thickness {
        return onBodyLocks ? (local.t < ruler.thickness / 2 ? -1 : 1) : nil
    }
    return snapEdge(ruler, x, y, zoom)
}

public struct RulerTicks: Equatable, Sendable {
    /// Screen points per page centimetre.
    public var pointsPerCm: Double
    /// Ticks drawn inside each centimetre: 10 (mm), 2 (half) or 1.
    public var perCm: Int
    /// Number every n-th centimetre.
    public var labelEvery: Int

    public init(pointsPerCm: Double, perCm: Int, labelEvery: Int) {
        self.pointsPerCm = pointsPerCm
        self.perCm = perCm
        self.labelEvery = labelEvery
    }
}

/// One tick spacing is one page centimetre (or millimetre) at any zoom. Fine ticks and numbers thin
/// out when they would crowd.
public func rulerTicks(zoom: Double) -> RulerTicks {
    let points = ptPerCm * max(zoom, 0.01)
    let perCm = points / 10 >= 3 ? 10 : (points / 2 >= 4 ? 2 : 1)
    let labelEvery = [1, 2, 5, 10, 20, 50].first { Double($0) * points >= 26 } ?? 100
    return RulerTicks(pointsPerCm: points, perCm: perCm, labelEvery: labelEvery)
}
