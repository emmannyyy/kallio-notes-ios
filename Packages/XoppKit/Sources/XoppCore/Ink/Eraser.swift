// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec eraser.md (see CLEANROOM.md).

import Foundation

/// How many times an erase call (either function below) had to read a stroke's points.
/// A call that is rejected by the bounding box alone must not change it. Tests reset and read it.
var erasePointWalks = 0

/// How many stroke points an erase call (either function below) looked at while `trackErasePoints`
/// is enabled. Disabled in production so Release callers never race on the counter.
var trackErasePoints = false
var erasePointsVisited = 0

/// Bounding box of a stroke's points (centre line only, not its width).
public struct PointBounds: Equatable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double
}

/// The bounding box of the stroke's points, or nil when the stroke has no points.
/// (`Stroke.bounds` is already computed when the stroke is created.)
public func strokePointBounds(_ stroke: Stroke) -> PointBounds? {
    guard let box = stroke.bounds else { return nil }
    return PointBounds(minX: box.minX, minY: box.minY, maxX: box.maxX, maxY: box.maxY)
}

/// Whole-stroke eraser: does an eraser square of half-size `half` centred at (`x`, `y`) touch the stroke?
///
/// A point inside the square counts, and so does a segment at least `half` long whose line passes
/// within `half` of the centre, close enough to the segment's middle. Width and cap play no part.
public func strokeHitsEraser(_ stroke: Stroke, _ x: Double, _ y: Double, _ half: Double) -> Bool {
    guard let box = stroke.bounds else { return false }
    if half == .infinity {
        // Every finite point is inside. The box is not asked: a NaN first point would spoil it.
        guard x.isFinite, y.isFinite else { return false }
        erasePointWalks += 1
        if trackErasePoints { erasePointsVisited += stroke.points.count }
        return stroke.points.contains { $0.x.isFinite && $0.y.isFinite }
    }
    let margin = 2.5 * half + 0.2
    // A NaN centre or size fails every comparison and so is rejected here.
    guard x >= box.minX - margin, x <= box.maxX + margin,
          y >= box.minY - margin, y <= box.maxY + margin else { return false }
    erasePointWalks += 1
    guard half >= 0 else { return false }

    let square = EraserSquare(x: x, y: y, half: half)
    var previous: StrokePoint?
    for point in stroke.points {
        if trackErasePoints { erasePointsVisited += 1 }
        if square.contains(point) { return true }
        if let previous, segmentIsHit(previous, point, square) { return true }
        previous = point
    }
    return false
}

/// The whole-stroke test between the two ends of one segment.
private func segmentIsHit(_ a: StrokePoint, _ b: StrokePoint, _ eraser: EraserSquare) -> Bool {
    let dx = b.x - a.x
    let dy = b.y - a.y
    let length = hypot(dx, dy)
    guard length > 0, length >= eraser.half else { return false }
    let fromLine = abs((eraser.x - a.x) * dy - (eraser.y - a.y) * dx) / length
    let fromMiddle = hypot(eraser.x - (a.x + b.x) / 2, eraser.y - (a.y + b.y) / 2)
    return fromLine <= eraser.half && fromMiddle <= length / 2 + 2.0.squareRoot() * eraser.half + 0.1
}

/// Standard eraser: cut out the part of the stroke under an eraser square of half-size `halfSize`
/// centred at (`x`, `y`).
/// Returns `nil` when the stroke is untouched, `[]` when it is removed completely, otherwise the
/// remaining pieces, each a new `Stroke` with the original's style.
public func splitStroke(_ stroke: Stroke, _ x: Double, _ y: Double, _ halfSize: Double) -> [Stroke]? {
    guard x.isFinite, y.isFinite, halfSize.isFinite else { return nil }
    let outerHalf = halfSize + paddingFactor(stroke.cap) * stroke.width
    // A negative outer half-size is an empty square, which overlaps nothing.
    guard outerHalf.isFinite, outerHalf >= 0, let box = stroke.bounds else { return nil }
    let outer = EraserSquare(x: x, y: y, half: outerHalf)
    guard outer.grown(by: outer.roundingAllowance).overlaps(box) else { return nil }
    erasePointWalks += 1
    // Invalid sizes are turned away only now, so that the call is counted like any other.
    guard halfSize >= 0, stroke.width >= 0 else { return nil }

    let points = stroke.points
    guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
    if trackErasePoints { erasePointsVisited += points.count }
    let inner = EraserSquare(x: x, y: y, half: halfSize)
    let first = points[0]
    // One point, or all points in one place: there is no centre line to cut.
    if points.allSatisfy({ $0.x == first.x && $0.y == first.y }) {
        return inner.grown(by: eraserEdgeTolerance).contains(first) ? [] : nil
    }

    let cut = StandardEraserCut(points: points, outer: outer, inner: inner)
    return cut.remainingPieces()?.map { piece(of: stroke, points: $0) }
}

/// How far the outer square reaches past the eraser, as a share of the stroke's width.
private func paddingFactor(_ cap: CapStyle) -> Double {
    switch cap {
    case .round: return 0.4
    case .butt: return 0.01
    case .square: return 0.5
    }
}

/// A piece keeps the original's style but not its shape hint: a cut shape is no longer that shape.
private func piece(of stroke: Stroke, points: [StrokePoint]) -> Stroke {
    Stroke(
        tool: stroke.tool,
        color: stroke.color,
        width: stroke.width,
        points: points,
        fill: stroke.fill,
        cap: stroke.cap,
        dashes: stroke.dashes,
        fn: stroke.fn,
        ts: stroke.ts
    )
}
