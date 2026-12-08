// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec eraser.md (see CLEANROOM.md).

import Foundation

/// Allowance on the inner square's edges when deciding whether a stroke reaches it, in page points.
/// It never enters into a cut position.
let eraserEdgeTolerance = 1e-9
/// Stretches no longer than this are touches or rounding slivers, not ink.
private let eraserSliverLength = 1e-7
/// First and last point closer than this make a stroke closed.
private let eraserClosingGap = 0.3

/// The standard eraser's work on the centre line of one stroke.
///
/// The line is clipped to the outer square, which gives the passes. A pass that reaches the inner
/// square is removed whole, and what lies between removed passes becomes the pieces.
/// Expects at least two points, all with finite coordinates, not all in one place.
struct StandardEraserCut {
    private let points: [StrokePoint]
    /// The exact outer square. Cut positions lie on its boundary.
    private let outer: EraserSquare
    /// The outer square plus rounding, for deciding which points are in it.
    private let outerReach: EraserSquare
    private let inner: EraserSquare
    /// The inner square less the rounding allowance: meeting it means entering the inner square.
    private let core: EraserSquare

    init(points: [StrokePoint], outer: EraserSquare, inner: EraserSquare) {
        self.points = points
        self.outer = outer
        self.outerReach = outer.grown(by: outer.roundingAllowance)
        self.inner = inner
        self.core = inner.grown(by: -eraserEdgeTolerance)
    }

    /// Nil when nothing is removed, otherwise the point lists of what is left, in order.
    func remainingPieces() -> [[StrokePoint]]? {
        let removed = passes().filter { pass in
            guard pass.reachesInner else { return false }
            // A pass of no length is a touch, unless it is all the stroke there is.
            return pass.length > eraserSliverLength || (pass.start == firstPosition && pass.end == lastPosition)
        }
        if removed.isEmpty { return nil }

        var kept: [(from: Position, to: Position, points: [StrokePoint])] = []
        var from = firstPosition
        func keep(upTo to: Position) {
            guard from < to else { return }
            let piece = piecePoints(from: from, to: to)
            if hasLength(piece) { kept.append((from, to, piece)) }
        }
        for pass in removed {
            keep(upTo: pass.start)
            from = pass.end
        }
        keep(upTo: lastPosition)

        var pieces = kept.map(\.points)
        if isClosed, kept.count >= 2, kept[0].from == firstPosition, kept[kept.count - 1].to == lastPosition {
            // Join across the seam. The tail drops the original last point, the near-copy of the first.
            let tail = pieces.removeLast()
            pieces[0] = Array(tail.dropLast()) + pieces[0]
        }
        return pieces
    }

    // MARK: Positions along the stroke

    /// `fraction` (in `0..<1`) of the way from point `index` to the next one.
    private struct Position: Comparable {
        var index: Int
        var fraction: Double

        static func < (lhs: Position, rhs: Position) -> Bool {
            (lhs.index, lhs.fraction) < (rhs.index, rhs.fraction)
        }
    }

    private var firstPosition: Position { Position(index: 0, fraction: 0) }
    private var lastPosition: Position { Position(index: points.count - 1, fraction: 0) }

    private func position(segment: Int, at t: Double) -> Position {
        let atStart = Position(index: segment, fraction: 0)
        let atEnd = Position(index: segment + 1, fraction: 0)
        if t <= 0 { return atStart }
        if t >= 1 { return atEnd }
        // Only a difference that is rounding makes a cut the same place as a stroke point.
        let length = segmentLength(segment)
        if t * length <= outer.roundingAllowance { return atStart }
        if (1 - t) * length <= outer.roundingAllowance { return atEnd }
        return Position(index: segment, fraction: t)
    }

    private func point(at position: Position, width: Double) -> StrokePoint {
        let a = points[position.index]
        if position.fraction == 0 { return StrokePoint(x: a.x, y: a.y, z: width) }
        let b = points[position.index + 1]
        return StrokePoint(
            x: a.x + (b.x - a.x) * position.fraction,
            y: a.y + (b.y - a.y) * position.fraction,
            z: width
        )
    }

    private func segmentLength(_ segment: Int) -> Double {
        hypot(points[segment + 1].x - points[segment].x, points[segment + 1].y - points[segment].y)
    }

    // MARK: Passes

    /// A maximal connected stretch of the centre line inside the outer square.
    private struct Pass {
        var start: Position
        var end: Position
        var length = 0.0
        var reachesInner = false
    }

    private func passes() -> [Pass] {
        var found: [Pass] = []
        var current: Pass?
        for segment in 0..<(points.count - 1) {
            let a = points[segment]
            let b = points[segment + 1]
            let startsInside = outerReach.contains(a)
            let endsInside = outerReach.contains(b)
            // The exact square gives the parameters; the widened one only catches what rounding lost.
            var span = outer.span(from: a, to: b) ?? outerReach.span(from: a, to: b)
            // Point membership decides at the ends, so neighbouring segments always agree.
            if span == nil, startsInside { span = (0, 0) }
            if span == nil, endsInside { span = (1, 1) }
            guard var inside = span else { continue }
            if startsInside { inside.enter = 0 }
            if endsInside { inside.leave = 1 }

            let start = position(segment: segment, at: inside.enter)
            let end = position(segment: segment, at: inside.leave)
            var pass = current ?? Pass(start: start, end: end)
            pass.end = end
            pass.length += (inside.leave - inside.enter) * segmentLength(segment)
            pass.reachesInner = pass.reachesInner || reachesInner(segment)

            if endsInside {
                current = pass
            } else {
                found.append(pass)
                current = nil
            }
        }
        if let current { found.append(current) }
        return found
    }

    /// Whether this segment gives its pass a reason to be removed.
    private func reachesInner(_ segment: Int) -> Bool {
        let a = points[segment]
        let b = points[segment + 1]
        // Goes inside.
        if core.span(from: a, to: b) != nil { return true }
        // Arrives head-on at a side.
        if inner.hasOnSide(b, tolerance: eraserEdgeTolerance), core.isMet(beyond: b, awayFrom: a) { return true }
        // The stroke's two ends.
        if segment == 0 {
            if inner.grown(by: eraserEdgeTolerance).contains(a) { return true }
            if outerReach.contains(a), core.isMet(beyond: a, awayFrom: b) { return true }
        }
        if segment == points.count - 2, outerReach.contains(b), core.isMet(beyond: b, awayFrom: a) { return true }
        return false
    }

    // MARK: Pieces

    /// An end of a piece: the stroke's own end, or else a cut, which is on the outer square.
    private func pieceEnd(at position: Position, width: Double) -> StrokePoint {
        let end = point(at: position, width: width)
        if position == firstPosition || position == lastPosition { return end }
        return outer.onBoundary(end)
    }

    /// The first point takes the width of the point that starts its segment; the last has none.
    private func piecePoints(from: Position, to: Position) -> [StrokePoint] {
        var piece = [pieceEnd(at: from, width: points[from.index].z)]
        let lastBetween = to.fraction > 0 ? to.index : to.index - 1
        if from.index < lastBetween {
            piece.append(contentsOf: points[(from.index + 1)...lastBetween])
        }
        piece.append(pieceEnd(at: to, width: noPressure))
        return piece
    }

    private func hasLength(_ piece: [StrokePoint]) -> Bool {
        let first = piece[0]
        return piece.contains { hypot($0.x - first.x, $0.y - first.y) > eraserSliverLength }
    }

    private var isClosed: Bool {
        guard points.count >= 3 else { return false }
        let first = points[0]
        let last = points[points.count - 1]
        return hypot(last.x - first.x, last.y - first.y) < eraserClosingGap
    }
}
