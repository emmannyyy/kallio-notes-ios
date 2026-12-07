// SPDX-License-Identifier: GPL-2.0-or-later
// Parts of this file were translated from Xournal++ (https://github.com/xournalpp/xournalpp)
// C++ to Swift and changed for Kallio Notes in 2026. Upstream source:
//   src/core/model/Stroke.cpp, src/core/control/tools/EraseHandler.h,
//   src/core/model/eraser/ErasableStroke.{h,cpp}
// Copyright (C) the Xournal++ authors. See NOTICE.md.

import Foundation

/// Xournal++ eraser geometry. Port of `ink/erase.ts`.
/// Whole-stroke: the centre line meets the eraser square.
/// Standard: padded box, cut out the middle, keep the pieces.

/// How many times an erase call walked a stroke's points. A box miss leaves this alone.
/// Kept in release builds so the perf test can see a miss that still reads points.
var erasePointWalks = 0

private let closedStrokeDistance = 0.3

private func paddingCoefficient(_ cap: CapStyle) -> Double {
    switch cap {
    case .round: return 0.4
    case .butt: return 0.01
    case .square: return 0.5
    }
}

private struct Rect {
    var x: Double
    var y: Double
    var w: Double
    var h: Double
}

private struct Param: Equatable {
    var index: Int
    var t: Double
}

private struct Flags {
    var insideOuter: Bool
    var wentInsideInner: Bool
    var endedOnBoundary: Bool
}

/// Bounding box of a stroke's points (not its width). Computed once, in `Stroke.init`.
public struct PointBounds: Equatable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double
}

public func strokePointBounds(_ stroke: Stroke) -> PointBounds? {
    guard let box = stroke.bounds else { return nil }
    return PointBounds(minX: box.minX, minY: box.minY, maxX: box.maxX, maxY: box.maxY)
}

private func square(_ cx: Double, _ cy: Double, _ half: Double) -> Rect {
    Rect(x: cx - half, y: cy - half, w: half * 2, h: half * 2)
}

private func inside(_ x: Double, _ y: Double, _ rect: Rect) -> Bool {
    x >= rect.x && x <= rect.x + rect.w && y >= rect.y && y <= rect.y + rect.h
}

private func bboxMisses(_ stroke: Stroke, _ rect: Rect) -> Bool {
    guard let box = strokePointBounds(stroke) else { return true }
    return box.maxX < rect.x || box.minX > rect.x + rect.w || box.maxY < rect.y || box.minY > rect.y + rect.h
}

private func ordered(_ a: Double, _ b: Double) -> (min: Double, max: Double) {
    a < b ? (a, b) : (b, a)
}

private func overlap(
    _ a: (min: Double, max: Double),
    _ b: (min: Double, max: Double)
) -> (min: Double, max: Double)? {
    let minV = max(a.min, b.min)
    let maxV = min(a.max, b.max)
    return minV < maxV ? (minV, maxV) : nil
}

private func intersectLineWithStrip(
    _ a1: Double,
    _ a2: Double,
    _ stripMin: Double,
    _ stripWidth: Double
) -> (min: Double, max: Double) {
    let norm = 1 / (a2 - a1)
    let t1 = (stripMin - a1) * norm
    return ordered(t1, t1 + stripWidth * norm)
}

private func intersectLineWithRectangle(
    _ px: Double, _ py: Double,
    _ qx: Double, _ qy: Double,
    _ rectangle: Rect
) -> (min: Double, max: Double)? {
    if px == qx {
        if py == qy { return nil }
        if rectangle.x < px && px < rectangle.x + rectangle.w {
            return intersectLineWithStrip(py, qy, rectangle.y, rectangle.h)
        }
        return nil
    }
    if py == qy {
        if rectangle.y < py && py < rectangle.y + rectangle.h {
            return intersectLineWithStrip(px, qx, rectangle.x, rectangle.w)
        }
        return nil
    }
    let vertical = intersectLineWithStrip(py, qy, rectangle.y, rectangle.h)
    let horizontal = intersectLineWithStrip(px, qx, rectangle.x, rectangle.w)
    return overlap(vertical, horizontal)
}

private func segmentParameters(_ p: StrokePoint, _ q: StrokePoint, _ rectangle: Rect) -> [Double] {
    guard let hit = intersectLineWithRectangle(p.x, p.y, q.x, q.y, rectangle) else { return [] }
    var out: [Double] = []
    if hit.min > 0 && hit.min <= 1 { out.append(hit.min) }
    if hit.max > 0 && hit.max <= 1 { out.append(hit.max) }
    return out
}

private func pointAt(_ points: [StrokePoint], _ param: Param) -> StrokePoint {
    let p = points[param.index]
    let q = param.index + 1 < points.count ? points[param.index + 1] : p
    return StrokePoint(
        x: p.x + param.t * (q.x - p.x),
        y: p.y + param.t * (q.y - p.y),
        z: p.z
    )
}

private func initFlags(_ first: StrokePoint, _ second: StrokePoint, _ inner: Rect, _ outer: Rect) -> Flags {
    if inside(first.x, first.y, inner) {
        return Flags(insideOuter: true, wentInsideInner: true, endedOnBoundary: false)
    }
    if inside(first.x, first.y, outer) {
        let toward = intersectLineWithRectangle(first.x, first.y, second.x, second.y, inner)
        return Flags(insideOuter: true, wentInsideInner: toward.map { $0.max <= 0 } ?? false, endedOnBoundary: false)
    }
    return Flags(insideOuter: false, wentInsideInner: false, endedOnBoundary: false)
}

private func intersectionsSane(_ points: [StrokePoint], _ res: [Param], _ outer: Rect) -> Bool {
    var i = 0
    while i + 1 < res.count {
        let a = res[i]
        let b = res[i + 1]
        let test: StrokePoint
        if a.index == b.index {
            test = pointAt(points, Param(index: a.index, t: 0.5 * (a.t + b.t)))
        } else {
            test = points[(a.index + b.index + 1) / 2]
        }
        if !inside(test.x, test.y, outer) { return false }
        i += 2
    }
    return true
}

private func intersectWithPaddedBox(_ points: [StrokePoint], _ inner: Rect, _ outer: Rect) -> [Param]? {
    if points.count < 2 {
        if points.count == 1 && inside(points[0].x, points[0].y, inner) {
            return [Param(index: 0, t: 0), Param(index: 0, t: 0)]
        }
        return nil
    }
    var result: [Param] = []
    var flags = initFlags(points[0], points[1], inner, outer)
    if flags.insideOuter { result.append(Param(index: 0, t: 0)) }
    let lastSegment = points.count - 2
    for index in 0...lastSegment {
        let first = points[index]
        let second = points[index + 1]
        let outerHits = segmentParameters(first, second, outer)
        if outerHits.isEmpty && !inside(first.x, first.y, outer) && !inside(second.x, second.y, outer) {
            continue
        }
        let innerHits = segmentParameters(first, second, inner)
        var innerCursor = 0
        func skipInnerBelow(_ upTo: Double) -> Bool {
            var skipped = false
            while innerCursor < innerHits.count && innerHits[innerCursor] < upTo {
                skipped = true
                innerCursor += 1
            }
            return skipped
        }
        if flags.endedOnBoundary {
            flags.endedOnBoundary = false
            var px = second.x
            var py = second.y
            if let firstHit = outerHits.first {
                let t = 0.5 * firstHit
                px = first.x + t * (second.x - first.x)
                py = first.y + t * (second.y - first.y)
            }
            if inside(px, py, outer) != (result.count % 2 != 0), !result.isEmpty { result.removeLast() }
        }
        for t in outerHits {
            if skipInnerBelow(t) { flags.wentInsideInner = true }
            if !flags.insideOuter || flags.wentInsideInner {
                result.append(Param(index: index, t: t))
                if t == 1 { flags.endedOnBoundary = true }
            } else if !result.isEmpty {
                result.removeLast()
            }
            flags.wentInsideInner = false
            flags.insideOuter.toggle()
        }
        if innerCursor < innerHits.count { flags.wentInsideInner = true }
    }
    var inconsistent = false
    if result.count % 2 == 1 {
        let lastPoint = points[points.count - 1]
        if inside(lastPoint.x, lastPoint.y, outer) {
            let previous = points[points.count - 2]
            let back = intersectLineWithRectangle(lastPoint.x, lastPoint.y, previous.x, previous.y, inner)
            let towardInner = back.map { $0.max < 0 } ?? false
            if flags.wentInsideInner || towardInner {
                result.append(Param(index: lastSegment, t: 1))
            } else {
                result.removeLast()
            }
        } else {
            inconsistent = true
        }
    }
    if result.count % 2 != 0 { inconsistent = true }
    if !inconsistent && !intersectionsSane(points, result, outer) { inconsistent = true }
    return inconsistent ? nil : result
}

private func sameParam(_ a: Param, _ b: Param) -> Bool {
    a.index == b.index && a.t == b.t
}

private func paramLe(_ a: Param, _ b: Param) -> Bool {
    a.index < b.index || (a.index == b.index && a.t <= b.t)
}

private func remainingSections(_ erased: [Param], _ start: Param, _ end: Param) -> [(Param, Param)] {
    var data = erased
    if data.isEmpty { return [(start, end)] }
    if sameParam(data[0], start) { data.removeFirst() }
    else { data.insert(start, at: 0) }
    let last = data[data.count - 1]
    if sameParam(last, end) { data.removeLast() }
    else { data.append(end) }
    var out: [(Param, Param)] = []
    var i = 0
    while i + 1 < data.count {
        let a = data[i]
        let b = data[i + 1]
        if paramLe(a, b) { out.append((a, b)) }
        i += 2
    }
    return out
}

private func styled(_ stroke: Stroke, _ points: [StrokePoint]) -> Stroke {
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

private func cloneSection(_ stroke: Stroke, _ lower: Param, _ upper: Param) -> Stroke {
    let points = stroke.points
    var pts = [pointAt(points, lower)]
    if lower.index + 1 <= upper.index {
        for i in (lower.index + 1)...upper.index {
            pts.append(points[i])
        }
    }
    var end = pointAt(points, upper)
    end.z = noPressure
    pts.append(end)
    return styled(stroke, pts)
}

private func cloneCircular(_ stroke: Stroke, _ startParam: Param, _ endParam: Param) -> Stroke {
    let points = stroke.points
    var pts = [pointAt(points, startParam)]
    if startParam.index + 1 <= points.count - 2 {
        for i in (startParam.index + 1)...(points.count - 2) {
            pts.append(points[i])
        }
    }
    if endParam.index >= 0 {
        for i in 0...endParam.index {
            pts.append(points[i])
        }
    }
    var end = pointAt(points, endParam)
    end.z = noPressure
    pts.append(end)
    return styled(stroke, pts)
}

/// Whole-stroke eraser: true when the centreline meets the eraser square.
public func strokeHitsEraser(_ stroke: Stroke, _ x: Double, _ y: Double, _ half: Double) -> Bool {
    let reach = half * 2.5 + 0.2
    guard let box = strokePointBounds(stroke) else { return false }
    if x < box.minX - reach || x > box.maxX + reach || y < box.minY - reach || y > box.maxY + reach {
        return false
    }
    erasePointWalks += 1
    let points = stroke.points
    let x1 = x - half
    let x2 = x + half
    let y1 = y - half
    let y2 = y + half
    var lastX = points[0].x
    var lastY = points[0].y
    for point in points {
        let px = point.x
        let py = point.y
        if px >= x1 && py >= y1 && px <= x2 && py <= y2 { return true }
        let len = hypot(px - lastX, py - lastY)
        if len >= half {
            let dist = abs((x - lastX) * (lastY - py) + (y - lastY) * (px - lastX)) / len
            if dist <= half {
                let midX = (lastX + px) / 2
                let midY = (lastY + py) / 2
                let along = hypot(x - midX, y - midY) - half * sqrt(2)
                if along <= len / 2 + 0.1 { return true }
            }
        }
        lastX = px
        lastY = py
    }
    return false
}

/// Standard eraser. `nil` when the stroke is untouched, `[]` when it is fully removed.
public func splitStroke(_ stroke: Stroke, _ x: Double, _ y: Double, _ halfSize: Double) -> [Stroke]? {
    let pad = halfSize + paddingCoefficient(stroke.cap) * stroke.width
    let outer = square(x, y, pad)
    if bboxMisses(stroke, outer) { return nil }
    erasePointWalks += 1
    let points = stroke.points
    if points.count < 2 {
        if points.count == 1 && inside(points[0].x, points[0].y, square(x, y, halfSize)) { return [] }
        return nil
    }
    let inner = square(x, y, halfSize)
    guard let erased = intersectWithPaddedBox(points, inner, outer), !erased.isEmpty else { return nil }
    let start = Param(index: 0, t: 0)
    let end = Param(index: points.count - 2, t: 1)
    var sections = remainingSections(erased, start, end)
    if sections.count == 1 && sameParam(sections[0].0, start) && sameParam(sections[0].1, end) { return nil }
    if sections.isEmpty { return [] }
    var pieces: [Stroke] = []
    let closed = points.count >= 3
        && hypot(points[0].x - points[points.count - 1].x, points[0].y - points[points.count - 1].y) < closedStrokeDistance
    if closed && sections.count >= 2 && sameParam(sections[0].0, start) && sameParam(sections[sections.count - 1].1, end) {
        let head = sections[0]
        let tail = sections[sections.count - 1]
        pieces.append(cloneCircular(stroke, tail.0, head.1))
        sections = Array(sections.dropFirst().dropLast())
    }
    for section in sections {
        pieces.append(cloneSection(stroke, section.0, section.1))
    }
    return pieces
}
