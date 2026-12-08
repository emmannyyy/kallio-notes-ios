// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec stroke-render.md (see CLEANROOM.md).

import CoreGraphics
import Foundation

/// Builds the union of capsules (all points within a radius of a segment), given in stroke order, as
/// one path to be filled with the non-zero rule.
///
/// Overlapping whole capsules would be correct but slow to fill, so capsules that follow one another
/// are traced as one outline. The union is the sum of:
/// - the rectangle of every segment,
/// - at each joint, only what sticks out of the two rectangles: the sector on the outside of the turn,
///   widened where the radius steps (the larger disc shows beyond the narrower rectangle),
/// - half discs at the true ends.
/// All pieces wind the same way, so wherever they overlap the winding number stays positive.
///
/// This runs for every tile, also in debug builds, so it sticks to plain `Double` arithmetic and
/// avoids generic calls and per-joint allocations.
struct CapsuleChain {
    private struct Segment {
        var ax, ay, bx, by: Double
        /// Unit direction. The normal is (-dy, dx), a quarter turn of increasing angle.
        var dx, dy: Double
        var length: Double
        var radius: Double
    }

    private struct Dot {
        var x, y, radius: Double
    }

    /// One joint seen from one of its two sides.
    private struct Side {
        /// The corner both segments share.
        var x, y: Double
        /// Unit normals of the old and new segment on this side.
        var ux, uy, vx, vy: Double
        /// Radii, made equal when they differ by no more than the tolerance.
        var r1, r2: Double
        /// Cosine and sine of the turn.
        var cosine, sine: Double
        /// +1 if angles grow in the direction of travel on this side, else -1.
        var sense: Double
        /// Whether this is the outside of the turn.
        var isOuter: Bool
    }

    /// Points closer than this are the same stroke point.
    private static let samePoint = 1e-7
    /// Bounds the work per arc. It keeps the tolerance up to a radius of about 400 pt.
    private static let maxChords = 256.0

    /// The most the outline may stray from the exact union, in page points.
    private let tolerance: Double
    private let outline = CGMutablePath()
    /// Whole discs that are not part of a traced outline.
    private let discs = CGMutablePath()

    /// A zero-length piece, held until we know whether the next capsule swallows it.
    private var dot: Dot?
    private var current: Segment?
    private var first: Segment?
    /// The outline's second side, in stroke order; it is traced backwards when the outline closes.
    private var farSide: [CGPoint] = []
    private var isFarSide = false
    /// How much of each side of the current segment the joint at its start has cut away.
    private var cutNear = 0.0
    private var cutFar = 0.0

    init(tolerance: Double) {
        self.tolerance = tolerance
    }

    mutating func add(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double, radius: Double) {
        let length = hypot(bx - ax, by - ay)
        if !(length > Self.samePoint) {
            addDot(Dot(x: ax, y: ay, radius: radius))
            return
        }
        if let held = dot {
            if !(isSame(held.x, held.y, ax, ay) && held.radius <= radius) { addDisc(held.x, held.y, held.radius) }
            dot = nil
        }
        let next = Segment(
            ax: ax, ay: ay, bx: bx, by: by,
            dx: (bx - ax) / length, dy: (by - ay) / length,
            length: length, radius: radius
        )
        if let previous = current {
            if isSame(previous.bx, previous.by, ax, ay) {
                join(previous, next)
                return
            }
            if bridge(previous, next) { return }
        }
        close()
        open(next)
    }

    /// The finished path. Empty if nothing was added.
    mutating func finish() -> CGPath {
        close()
        if let held = dot { addDisc(held.x, held.y, held.radius) }
        dot = nil
        outline.addPath(discs)
        return outline
    }

    private func isSame(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> Bool {
        let x = ax - bx
        let y = ay - by
        return x <= Self.samePoint && x >= -Self.samePoint && y <= Self.samePoint && y >= -Self.samePoint
    }

    private mutating func addDot(_ new: Dot) {
        // Already inside the capsule that ends here.
        if let current, new.radius <= current.radius, isSame(current.bx, current.by, new.x, new.y) { return }
        if let held = dot {
            if isSame(held.x, held.y, new.x, new.y) {
                if new.radius > held.radius { dot = new }
                return
            }
            addDisc(held.x, held.y, held.radius)
        }
        dot = new
    }

    // MARK: - Outline ends

    private mutating func open(_ segment: Segment) {
        current = segment
        first = segment
        cutNear = 0
        cutFar = 0
        farSide.removeAll(keepingCapacity: true)
        let r = segment.radius
        outline.move(to: CGPoint(x: segment.ax + segment.dy * r, y: segment.ay - segment.dx * r))
        farSide.append(CGPoint(x: segment.ax - segment.dy * r, y: segment.ay + segment.dx * r))
    }

    private mutating func close() {
        guard let last = current, let first else { return }
        current = nil
        let r = last.radius
        outline.addLine(to: CGPoint(x: last.bx + last.dy * r, y: last.by - last.dx * r))
        addCap(last.bx, last.by, r, heading: atan2(last.dy, last.dx))
        var index = farSide.count - 1
        while index >= 0 {
            outline.addLine(to: farSide[index])
            index -= 1
        }
        addCap(first.ax, first.ay, first.radius, heading: atan2(-first.dy, -first.dx))
        outline.closeSubpath()
    }

    /// A half disc bulging towards `heading`.
    private func addCap(_ x: Double, _ y: Double, _ radius: Double, heading: Double) {
        outline.addArc(
            center: CGPoint(x: x, y: y), radius: CGFloat(radius),
            startAngle: CGFloat(heading - Double.pi / 2), endAngle: CGFloat(heading + Double.pi / 2),
            clockwise: false
        )
    }

    private func addDisc(_ x: Double, _ y: Double, _ radius: Double) {
        discs.move(to: CGPoint(x: x + radius, y: y))
        discs.addArc(
            center: CGPoint(x: x, y: y), radius: CGFloat(radius),
            startAngle: 0, endAngle: CGFloat(2 * Double.pi), clockwise: false
        )
        discs.closeSubpath()
    }

    // MARK: - Joints

    /// Adds a boundary point to the side being traced.
    private mutating func emit(_ x: Double, _ y: Double) {
        if isFarSide {
            farSide.append(CGPoint(x: x, y: y))
        } else {
            outline.addLine(to: CGPoint(x: x, y: y))
        }
    }

    private mutating func join(_ before: Segment, _ after: Segment) {
        var r1 = before.radius
        var r2 = after.radius
        let difference = r1 - r2
        if difference <= tolerance && difference >= -tolerance {
            if r2 > r1 { r1 = r2 } else { r2 = r1 }
        }
        // The larger circle crosses the narrower segment's flanks some way from the joint. If that
        // segment is shorter, its rectangle does not hold the overhang, so add the whole disc.
        if r1 < r2 {
            if before.length * before.length < r2 * r2 - r1 * r1 { addDisc(before.bx, before.by, r2) }
        } else if r2 < r1 {
            if after.length * after.length < r1 * r1 - r2 * r2 { addDisc(before.bx, before.by, r1) }
        }
        let cosine = before.dx * after.dx + before.dy * after.dy
        let sine = before.dx * after.dy - before.dy * after.dx
        // A turn straight back has no inside; call one side outer.
        let turnsPositive = sine > 0 || (sine == 0 && cosine < 0)

        // The near side is on the negative normal, where angles grow with travel.
        var side = Side(
            x: before.bx, y: before.by,
            ux: before.dy, uy: -before.dx, vx: after.dy, vy: -after.dx,
            r1: r1, r2: r2, cosine: cosine, sine: sine,
            sense: 1, isOuter: turnsPositive
        )
        isFarSide = false
        cutNear = trace(side, before, after, alreadyCut: cutNear)

        side.ux = -side.ux
        side.uy = -side.uy
        side.vx = -side.vx
        side.vy = -side.vy
        side.sense = -1
        side.isOuter = !turnsPositive
        isFarSide = true
        cutFar = trace(side, before, after, alreadyCut: cutFar)

        current = after
    }

    /// Emits, in stroke order, the boundary on one side of a joint, from the old segment's flank to
    /// the new one's. Returns the length cut from the new flank.
    private mutating func trace(_ side: Side, _ before: Segment, _ after: Segment, alreadyCut: Double) -> Double {
        let r1 = side.r1
        let r2 = side.r2
        let x = side.x
        let y = side.y
        if r1 == r2 {
            if side.sine < 1e-6 && side.sine > -1e-6 && side.cosine > 0 {
                emit(x + side.ux * r1, y + side.uy * r1)
                return 0
            }
            if side.isOuter {
                arc(x, y, r1, side.ux * r1, side.uy * r1, side.vx * r1, side.vy * r1, side.sense)
                return 0
            }
        } else if r2 > r1 {
            // The new circle leaves the old flank before the joint.
            if side.isOuter || side.cosine * r2 > r1 {
                let back = (r2 * r2 - r1 * r1).squareRoot()
                arc(
                    x, y, r2,
                    side.ux * r1 - before.dx * back, side.uy * r1 - before.dy * back,
                    side.vx * r2, side.vy * r2, side.sense
                )
                return 0
            }
        } else {
            // The old circle meets the new flank past the joint.
            if side.isOuter || side.cosine * r1 > r2 {
                let ahead = (r1 * r1 - r2 * r2).squareRoot()
                arc(
                    x, y, r1,
                    side.ux * r1, side.uy * r1,
                    side.vx * r2 + after.dx * ahead, side.vy * r2 + after.dy * ahead, side.sense
                )
                return ahead
            }
        }

        // Inside of a turn: the two flanks cross. Cutting the corner off at the crossing is right only
        // if what is cut lies in both rectangles: each flank end inside the other, both long enough.
        let sine = side.sine < 0 ? -side.sine : side.sine
        let large = r1 > r2 ? r1 : r2
        let small = r1 > r2 ? r2 : r1
        if sine > 1e-6 && (side.cosine >= 0 || large * -side.cosine <= small) {
            let backAlongOld = (r2 - r1 * side.cosine) / sine
            let alongNew = (r1 - r2 * side.cosine) / sine
            if backAlongOld >= 0 && alongNew >= 0
                && backAlongOld <= before.length - alreadyCut && alongNew <= after.length {
                emit(x + side.ux * r1 - before.dx * backAlongOld, y + side.uy * r1 - before.dy * backAlongOld)
                return alongNew
            }
        }
        // Otherwise go in through the corner, which keeps both rectangles whole.
        emit(x + side.ux * r1, y + side.uy * r1)
        emit(x, y)
        emit(x + side.vx * r2, y + side.vy * r2)
        return 0
    }

    /// The arc round (x, y) from offset `a` to offset `b`, turning the way `sense` says, as chords that
    /// stay within the tolerance. Both ends are emitted.
    private mutating func arc(
        _ x: Double, _ y: Double, _ radius: Double,
        _ aX: Double, _ aY: Double, _ bX: Double, _ bY: Double, _ sense: Double
    ) {
        emit(x + aX, y + aY)
        // A chord spanning angle t sits radius × (1 − cos(t / 2)) inside the circle, so it is close
        // enough when cos t ≥ 2k² − 1 with k = 1 − tolerance / radius.
        var k = 1 - tolerance / radius
        if k < 0 { k = 0 }
        let along = aX * bX + aY * bY
        if along < (2 * k * k - 1) * radius * radius {
            var sweep = atan2(aX * bY - aY * bX, along) * sense
            if sweep < 0 { sweep += 2 * Double.pi }
            let wanted = sweep / (2 * acos(k))
            let count = wanted < Self.maxChords ? Int(wanted) + 1 : Int(Self.maxChords)
            let start = atan2(aY, aX)
            var index = 1
            while index < count {
                let angle = start + sense * sweep * Double(index) / Double(count)
                emit(x + radius * cos(angle), y + radius * sin(angle))
                index += 1
            }
        }
        emit(x + bX, y + bY)
    }

    // MARK: - Dashes

    /// Joins two dashes of one straight run whose round ends overlap into a single outline with a
    /// notch, which is far cheaper to fill than two overlapping capsules.
    private mutating func bridge(_ before: Segment, _ after: Segment) -> Bool {
        let radius = before.radius
        let gapX = after.ax - before.bx
        let gapY = after.ay - before.by
        let gap = gapX * before.dx + gapY * before.dy
        let offLine = gapX * before.dy - gapY * before.dx
        guard radius == after.radius,
              gap > 0, gap < radius * 1.9,
              offLine <= Self.samePoint, offLine >= -Self.samePoint,
              before.dx * after.dx + before.dy * after.dy > 1 - 1e-9
        else { return false }
        // The two end circles cross half way over the gap.
        let ahead = gap / 2
        let out = (radius * radius - ahead * ahead).squareRoot()
        for sense in [1.0, -1.0] {
            isFarSide = sense < 0
            let ux = before.dy * sense
            let uy = -before.dx * sense
            arc(
                before.bx, before.by, radius,
                ux * radius, uy * radius,
                ux * out + before.dx * ahead, uy * out + before.dy * ahead, sense
            )
            arc(
                after.ax, after.ay, radius,
                ux * out - before.dx * ahead, uy * out - before.dy * ahead,
                ux * radius, uy * radius, sense
            )
        }
        cutNear = 0
        cutFar = 0
        current = after
        return true
    }
}
