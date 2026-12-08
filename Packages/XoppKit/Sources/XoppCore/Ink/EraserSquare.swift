// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec eraser.md (see CLEANROOM.md).

import Foundation

/// A closed axis-aligned square, given by its centre and half-size, and the questions the eraser
/// asks about it. A negative half-size is an empty square.
struct EraserSquare {
    let x: Double
    let y: Double
    let half: Double

    /// The same centre with the half-size changed by `amount`.
    func grown(by amount: Double) -> EraserSquare {
        EraserSquare(x: x, y: y, half: half + amount)
    }

    /// A few units in the last place at the size of this square's coordinates: enough to absorb the
    /// rounding in `centre ± half`, far too little to matter to a position.
    var roundingAllowance: Double {
        16 * (abs(x) + abs(y) + abs(half)).ulp
    }

    /// `point`, which is on the boundary up to rounding, put exactly onto it. The coordinate
    /// farther from the centre is the side's; the other is kept within the square.
    func onBoundary(_ point: StrokePoint) -> StrokePoint {
        var moved = point
        let dx = point.x - x
        let dy = point.y - y
        if abs(dx) >= abs(dy) {
            moved.x = dx < 0 ? x - half : x + half
            moved.y = min(max(point.y, y - half), y + half)
        } else {
            moved.x = min(max(point.x, x - half), x + half)
            moved.y = dy < 0 ? y - half : y + half
        }
        return moved
    }

    func contains(_ point: StrokePoint) -> Bool {
        abs(point.x - x) <= half && abs(point.y - y) <= half
    }

    /// Closed boxes: touching counts as overlapping.
    func overlaps(_ box: StrokeBounds) -> Bool {
        box.minX <= x + half && box.maxX >= x - half && box.minY <= y + half && box.maxY >= y - half
    }

    /// The part of the segment `a`...`b` inside the square, as parameters in `0...1`.
    func span(from a: StrokePoint, to b: StrokePoint) -> (enter: Double, leave: Double)? {
        guard let line = lineSpan(through: a, b) else { return nil }
        let enter = max(line.enter, 0)
        let leave = min(line.leave, 1)
        return enter <= leave ? (enter, leave) : nil
    }

    /// Does the line of the segment, carried on past `tip` (away from `other`), meet the square?
    /// A segment of zero length has no direction and never does.
    func isMet(beyond tip: StrokePoint, awayFrom other: StrokePoint) -> Bool {
        if tip.x == other.x && tip.y == other.y { return false }
        // `tip` is at parameter 1 on the line from `other`.
        guard let line = lineSpan(through: other, tip) else { return false }
        return max(line.enter, 1) <= line.leave
    }

    /// Is `point` on one of the four sides, within `tolerance`, and clear of the corners?
    func hasOnSide(_ point: StrokePoint, tolerance: Double) -> Bool {
        let dx = abs(point.x - x)
        let dy = abs(point.y - y)
        let onUpright = abs(dx - half) <= tolerance && dy < half - tolerance
        let onLevel = abs(dy - half) <= tolerance && dx < half - tolerance
        return onUpright || onLevel
    }

    /// Parameters `t` for which `a + t (b - a)` lies in the square, over the whole line.
    private func lineSpan(through a: StrokePoint, _ b: StrokePoint) -> (enter: Double, leave: Double)? {
        guard half >= 0,
              let horizontal = slab(offset: a.x - x, delta: b.x - a.x),
              let vertical = slab(offset: a.y - y, delta: b.y - a.y) else { return nil }
        let enter = max(horizontal.enter, vertical.enter)
        let leave = min(horizontal.leave, vertical.leave)
        return enter <= leave ? (enter, leave) : nil
    }

    /// One axis of the slab method: when is `|offset + t delta| <= half`?
    private func slab(offset: Double, delta: Double) -> (enter: Double, leave: Double)? {
        if delta == 0 {
            return abs(offset) <= half ? (-.infinity, .infinity) : nil
        }
        let first = (-half - offset) / delta
        let second = (half - offset) / delta
        return (min(first, second), max(first, second))
    }
}
