// SPDX-License-Identifier: GPL-2.0-or-later
// Parts of this file were translated from Xournal++ (https://github.com/xournalpp/xournalpp)
// C++ to Swift and changed for Kallio Notes in 2026. Upstream source:
//   src/core/model/StrokeContour.cpp
// Copyright (C) the Xournal++ authors. See NOTICE.md.

import CoreGraphics
import Foundation
import XoppCore

/// A half-open index range into a point array. Reading it does not copy the points.
struct StrokePointSpan {
    var points: [StrokePoint]
    var range: Range<Int>

    init(_ points: [StrokePoint], range: Range<Int>? = nil) {
        self.points = points
        let full = points.startIndex..<points.endIndex
        self.range = range ?? full
    }

    var count: Int { range.count }

    subscript(_ index: Int) -> StrokePoint {
        points[range.lowerBound + index]
    }
}

private let tau = Double.pi * 2

private func wrapPi(_ t: Double) -> Double {
    if t > Double.pi { return t - tau }
    if t < -Double.pi { return t + tau }
    return t
}

private struct ContourOp {
    enum Kind {
        case arc
        case chord
        case hookBefore
        case hookAfter
    }

    var kind: Kind
    var x: Double
    var y: Double
    var r: Double
    var a: Double
    var b: Double
}

/// Canvas path, drawn into a y-down context.
/// Core Graphics' `clockwise` flag follows the unflipped device space, so a canvas
/// clockwise arc (y down) is `clockwise: false` here.
private final class ContourPen {
    let ctx: CGContext
    var on = false

    init(_ ctx: CGContext) {
        self.ctx = ctx
    }

    func arc(x: Double, y: Double, r: Double, a: Double, b: Double) {
        let radius = max(0, r)
        let start = CGPoint(x: x + radius * cos(a), y: y + radius * sin(a))
        if !on {
            ctx.move(to: start)
            on = true
        }
        if radius == 0 {
            ctx.addLine(to: CGPoint(x: x, y: y))
            return
        }
        ctx.addArc(
            center: CGPoint(x: x, y: y),
            radius: CGFloat(radius),
            startAngle: CGFloat(a),
            endAngle: CGFloat(b),
            clockwise: false
        )
    }

    func chord(x: Double, y: Double, r: Double, a: Double, b: Double) {
        let radius = max(0, r)
        let first = CGPoint(x: x + radius * cos(a), y: y + radius * sin(a))
        let second = CGPoint(x: x + radius * cos(b), y: y + radius * sin(b))
        if !on {
            ctx.move(to: first)
            on = true
        } else {
            ctx.addLine(to: first)
        }
        ctx.addLine(to: second)
    }

    func hookAfter(x: Double, y: Double, r: Double, a: Double, b: Double) {
        ctx.addLine(to: CGPoint(x: x, y: y))
        on = true
        arc(x: x, y: y, r: r, a: a, b: b)
    }

    func hookBefore(x: Double, y: Double, r: Double, a: Double, b: Double) {
        arc(x: x, y: y, r: r, a: a, b: b)
        ctx.addLine(to: CGPoint(x: x, y: y))
    }

    func play(_ op: ContourOp) {
        switch op.kind {
        case .arc:
            arc(x: op.x, y: op.y, r: op.r, a: op.a, b: op.b)
        case .chord:
            chord(x: op.x, y: op.y, r: op.r, a: op.a, b: op.b)
        case .hookAfter:
            hookAfter(x: op.x, y: op.y, r: op.r, a: op.a, b: op.b)
        case .hookBefore:
            hookBefore(x: op.x, y: op.y, r: op.r, a: op.a, b: op.b)
        }
    }

    func close() {
        ctx.closePath()
    }

    /// `cairo_new_sub_path`: the next arc starts fresh.
    func breakSubpath() {
        on = false
    }
}

private func endCap(_ pen: ContourPen, end: StrokePoint, adjacent: StrokePoint, forward: Bool) {
    let angle = atan2(adjacent.y - end.y, adjacent.x - end.x)
    let z = forward ? end.z : adjacent.z
    pen.arc(x: end.x, y: end.y, r: 0.5 * z, a: angle + Double.pi / 2, b: angle - Double.pi / 2)
}

private func coupling(
    _ pen: ContourPen,
    _ ops: inout [ContourOp],
    _ p2: StrokePoint,
    _ n1: Double,
    _ n3: Double,
    _ a1: Double,
    _ a3: Double,
    _ z1: Double
) {
    if z1 < p2.z {
        if 0.5 * p2.z < n1 || 0.5 * p2.z <= hypot(0.5 * z1, n1) {
            let angleIn = asin(z1 / p2.z)
            let a = wrapPi(a1 + angleIn)
            let b = wrapPi(a3 - Double.pi / 2)
            let useArc = wrapPi(a3 - a1) <= 0 || wrapPi(b - a) > 0
            if useArc { pen.arc(x: p2.x, y: p2.y, r: 0.5 * p2.z, a: a, b: b) }
            else { pen.chord(x: p2.x, y: p2.y, r: 0.5 * p2.z, a: a, b: b) }
            let bp = wrapPi(a1 - angleIn)
            let ap = wrapPi(a3 + Double.pi / 2)
            let useArcp = wrapPi(a3 - a1) >= 0 || wrapPi(bp - ap) > 0
            ops.append(ContourOp(kind: useArcp ? .arc : .chord, x: p2.x, y: p2.y, r: 0.5 * p2.z, a: ap, b: bp))
        } else {
            pen.ctx.addLine(to: CGPoint(x: p2.x, y: p2.y))
            pen.on = true
            pen.arc(x: p2.x, y: p2.y, r: 0.5 * p2.z, a: a1, b: a3 - Double.pi / 2)
            ops.append(ContourOp(kind: .hookBefore, x: p2.x, y: p2.y, r: 0.5 * p2.z, a: a3 + Double.pi / 2, b: a1))
        }
    } else {
        let z = max(z1, 1e-9)
        if 0.5 * z1 < n3 || 0.5 * z1 <= hypot(0.5 * p2.z, n3) {
            let angleOut = asin(min(1, p2.z / z))
            let a = wrapPi(a1 + Double.pi / 2)
            let b = wrapPi(a3 - angleOut)
            let useArc = wrapPi(a3 - a1) <= 0 || wrapPi(b - a) > 0
            if useArc { pen.arc(x: p2.x, y: p2.y, r: 0.5 * z1, a: a, b: b) }
            else { pen.chord(x: p2.x, y: p2.y, r: 0.5 * z1, a: a, b: b) }
            let bp = wrapPi(a1 - Double.pi / 2)
            let ap = wrapPi(a3 + angleOut)
            let useArcp = wrapPi(a3 - a1) >= 0 || wrapPi(bp - ap) > 0
            ops.append(ContourOp(kind: useArcp ? .arc : .chord, x: p2.x, y: p2.y, r: 0.5 * z1, a: ap, b: bp))
        } else {
            pen.arc(x: p2.x, y: p2.y, r: 0.5 * z1, a: a1 + Double.pi / 2, b: a3)
            pen.ctx.addLine(to: CGPoint(x: p2.x, y: p2.y))
            ops.append(ContourOp(kind: .hookAfter, x: p2.x, y: p2.y, r: 0.5 * z1, a: a3, b: a1 - Double.pi / 2))
        }
    }
}

/// Variable-width outline. Port of `xoj::view::StrokeContour::addToCairo`.
func addContour(_ ctx: CGContext, _ path: [StrokePoint]) {
    guard path.count >= 2 else { return }
    let pen = ContourPen(ctx)
    endCap(pen, end: path[0], adjacent: path[1], forward: true)
    var ops: [ContourOp] = []
    if path.count >= 3 {
        for index in 0..<(path.count - 2) {
            let p1 = path[index]
            let p2 = path[index + 1]
            let p3 = path[index + 2]
            let v1x = p1.x - p2.x
            let v1y = p1.y - p2.y
            let v3x = p3.x - p2.x
            let v3y = p3.y - p2.y
            coupling(pen, &ops, p2, hypot(v1x, v1y), hypot(v3x, v3y), atan2(v1y, v1x), atan2(v3y, v3x), p1.z)
        }
    }
    endCap(pen, end: path[path.count - 1], adjacent: path[path.count - 2], forward: false)
    for op in ops.reversed() { pen.play(op) }
    pen.close()
}

private func pointAlong(_ p1: StrokePoint, _ p2: StrokePoint, _ length: Double) -> StrokePoint {
    let distance = hypot(p2.x - p1.x, p2.y - p1.y)
    let ratio = distance == 0 ? 0 : length / distance
    return StrokePoint(
        x: p1.x + ratio * (p2.x - p1.x),
        y: p1.y + ratio * (p2.y - p1.y),
        z: p1.z + ratio * (p2.z - p1.z)
    )
}

/// Dashed variable-width outline. Port of `StrokeContourDashes::addToCairo`.
/// `phase` advances into the dash pattern (arc length before `path[0]`) so incremental wet frames
/// keep the same dash phase as a full draw. The caller fills once after this returns.
func addDashedContour(_ ctx: CGContext, _ path: [StrokePoint], _ dashes: [Double], phase: Double = 0) {
    guard path.count >= 2, !dashes.isEmpty else { return }
    let pen = ContourPen(ctx)
    var ops: [ContourOp] = []
    var dashIndex = 0
    var drawing = true
    var dashOffset = 0.0
    if phase > 0, phase.isFinite {
        let sum = dashes.reduce(0, +)
        let period = dashes.count.isMultiple(of: 2) ? sum : sum * 2
        if period > 1e-6 {
            var remaining = phase.truncatingRemainder(dividingBy: period)
            while remaining >= dashes[dashIndex] {
                remaining -= dashes[dashIndex]
                dashIndex += 1
                if dashIndex >= dashes.count { dashIndex = 0 }
                drawing.toggle()
            }
            dashOffset = remaining
        }
    }

    func dashSegment(_ p1: StrokePoint, _ p2: StrokePoint, _ norm1: Double, _ a1: Double) {
        dashOffset += norm1
        while dashOffset >= dashes[dashIndex] {
            let point = pointAlong(p1, p2, dashes[dashIndex] - dashOffset + norm1)
            if drawing {
                pen.arc(x: point.x, y: point.y, r: 0.5 * p1.z, a: a1 + Double.pi / 2, b: a1 - Double.pi / 2)
                for op in ops.reversed() { pen.play(op) }
                pen.close()
                pen.breakSubpath()
                ops.removeAll()
            } else {
                pen.breakSubpath()
                pen.arc(x: point.x, y: point.y, r: 0.5 * p1.z, a: a1 - Double.pi / 2, b: a1 + Double.pi / 2)
            }
            dashOffset -= dashes[dashIndex]
            dashIndex += 1
            if dashIndex >= dashes.count { dashIndex = 0 }
            drawing.toggle()
        }
    }

    if drawing { endCap(pen, end: path[0], adjacent: path[1], forward: true) }
    if path.count >= 3 {
        for index in 0..<(path.count - 2) {
            let p1 = path[index]
            let p2 = path[index + 1]
            let p3 = path[index + 2]
            let v1x = p1.x - p2.x
            let v1y = p1.y - p2.y
            let norm1 = hypot(v1x, v1y)
            let a1 = atan2(v1y, v1x)
            dashSegment(p1, p2, norm1, a1)
            if drawing {
                let v3x = p3.x - p2.x
                let v3y = p3.y - p2.y
                coupling(
                    pen,
                    &ops,
                    p2,
                    min(dashOffset, norm1),
                    min(dashes[dashIndex] - dashOffset, hypot(v3x, v3y)),
                    a1,
                    atan2(v3y, v3x),
                    p1.z
                )
            }
        }
    }
    let p1 = path[path.count - 2]
    let p2 = path[path.count - 1]
    let vx = p1.x - p2.x
    let vy = p1.y - p2.y
    let angle = atan2(vy, vx)
    dashSegment(p1, p2, hypot(vx, vy), angle)
    if drawing {
        pen.arc(x: p2.x, y: p2.y, r: 0.5 * p1.z, a: angle + Double.pi / 2, b: angle - Double.pi / 2)
        for op in ops.reversed() { pen.play(op) }
        pen.close()
    }
}
