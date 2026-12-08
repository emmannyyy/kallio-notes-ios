// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec stroke-render.md (see CLEANROOM.md).

import CoreGraphics
import Foundation
import XoppCore

/// The geometry of one painted span of points: the outline of its ink and the polygon it encloses.
/// It reads the caller's array through the index span and never copies it.
struct StrokeOutline {
    enum Kind {
        /// Each segment has the width stored on its first point; every end is round.
        case pressure
        case constant(width: Double, cap: CapStyle)
    }

    /// Coordinates and widths at or beyond this have no specified picture. Keeping them out of
    /// Core Graphics keeps its work bounded.
    private static let sizeLimit = 1e9
    /// A dash list that would lay more entries than this along one stroke is painted solid.
    private static let dashEntryLimit = 400_000.0

    let points: [StrokePoint]
    let span: Range<Int>
    let kind: Kind
    let dashes: DashPattern?
    let dashPhase: Double

    func fillPolygon(in context: CGContext, color: CGColor) {
        let path = CGMutablePath()
        var started = false
        var index = span.lowerBound
        while index < span.upperBound {
            if isUsable(points[index]) {
                if started {
                    path.addLine(to: location(index))
                } else {
                    path.move(to: location(index))
                    started = true
                }
            }
            index += 1
        }
        guard started else { return }
        path.closeSubpath()
        context.setFillColor(color)
        context.addPath(path)
        context.fillPath(using: .winding)
    }

    func paint(in context: CGContext, color: CGColor) {
        switch kind {
        case .pressure:
            paintPressure(in: context, color: color)
        case .constant(let width, let cap):
            paintConstant(width: width, cap: cap, in: context, color: color)
        }
    }

    // MARK: - Constant width

    private func paintConstant(width: Double, cap: CapStyle, in context: CGContext, color: CGColor) {
        guard width.isFinite, width > 0 else { return }
        let path = CGMutablePath()
        var length = 0.0
        var penIsDown = false
        for index in span.dropLast() {
            guard let segmentLength = segmentLength(from: index) else {
                penIsDown = false
                continue
            }
            if !penIsDown {
                path.move(to: location(index))
                penIsDown = true
            }
            path.addLine(to: location(index + 1))
            length += segmentLength
        }
        guard !path.isEmpty else { return }

        context.setStrokeColor(color)
        context.setLineWidth(CGFloat(min(width, Self.sizeLimit)))
        context.setLineJoin(.round)
        context.setLineCap(lineCap(cap))
        // A stroke that goes nowhere (a dot) takes no dashes.
        if length > 0, let pattern = bounded(dashes, along: length) {
            context.setLineDash(
                phase: CGFloat(pattern.offset(forPhase: dashPhase)),
                lengths: pattern.lengths.map { CGFloat($0) }
            )
        } else {
            context.setLineDash(phase: 0, lengths: [])
        }
        context.addPath(path)
        context.strokePath()
    }

    private func lineCap(_ cap: CapStyle) -> CGLineCap {
        switch cap {
        case .round: return .round
        case .butt: return .butt
        case .square: return .square
        }
    }

    // MARK: - Pressure

    /// Every painted segment (or dash of one) is a capsule. Their union is filled in one non-zero
    /// operation, which gives a single anti-aliased edge.
    private func paintPressure(in context: CGContext, color: CGColor) {
        // Within 0.05 device units on screen, and never more than 0.008 pt: a PDF is zoomed later.
        let device = context.userSpaceToDeviceSpaceTransform
        let scale = max(hypot(device.a, device.b), hypot(device.c, device.d))
        var chain = CapsuleChain(tolerance: Double(min(0.008, 0.05 / max(scale, 1e-6))))
        // A two-point dot is one disc whatever the dash settings say.
        let isDot = span.count == 2
            && points[span.lowerBound].x == points[span.lowerBound + 1].x
            && points[span.lowerBound].y == points[span.lowerBound + 1].y
        var pattern: DashPattern?
        if !isDot, dashes != nil {
            var length = 0.0
            var index = span.lowerBound
            while index < span.upperBound - 1 {
                length += segmentLength(from: index) ?? 0
                index += 1
            }
            pattern = bounded(dashes, along: length)
        }
        var offset = pattern?.offset(forPhase: dashPhase) ?? 0

        // Runs for every tile: `while` rather than range iteration, which is slow in debug builds.
        var index = span.lowerBound
        let last = span.upperBound - 1
        while index < last {
            let start = points[index]
            let end = points[index + 1]
            index += 1
            guard isUsable(start), isUsable(end) else { continue }
            // False for 0, negative, -1 and NaN, which leave a gap.
            let width = start.z
            let isInked = width > 0 && width < Double.infinity
            let radius = (width < Self.sizeLimit ? width : Self.sizeLimit) / 2
            guard let pattern else {
                if isInked { chain.add(start.x, start.y, end.x, end.y, radius: radius) }
                continue
            }
            let length = hypot(end.x - start.x, end.y - start.y)
            if isInked {
                pattern.forEachOnPart(offset: offset, segmentLength: length) { from, to in
                    let (ax, ay) = point(at: from, of: length, start, end)
                    let (bx, by) = point(at: to, of: length, start, end)
                    chain.add(ax, ay, bx, by, radius: radius)
                }
            }
            // Gaps use up pattern length too.
            offset = (offset + length).truncatingRemainder(dividingBy: pattern.period)
        }

        let path = chain.finish()
        guard !path.isEmpty else { return }
        context.setFillColor(color)
        context.addPath(path)
        context.fillPath(using: .winding)
    }

    /// The point `distance` along a segment. The ends come back exactly, so that neighbouring
    /// capsules can be seen to meet.
    private func point(at distance: Double, of length: Double, _ a: StrokePoint, _ b: StrokePoint) -> (Double, Double) {
        if distance <= 0 { return (a.x, a.y) }
        if distance >= length { return (b.x, b.y) }
        let t = distance / length
        return (a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
    }

    // MARK: - Points

    private func bounded(_ pattern: DashPattern?, along length: Double) -> DashPattern? {
        guard let pattern, pattern.entryCount(along: length) <= Self.dashEntryLimit else { return nil }
        return pattern
    }

    /// False for NaN, infinite and absurdly large coordinates.
    private func isUsable(_ point: StrokePoint) -> Bool {
        point.x < Self.sizeLimit && point.x > -Self.sizeLimit && point.y < Self.sizeLimit && point.y > -Self.sizeLimit
    }

    private func location(_ index: Int) -> CGPoint {
        CGPoint(x: points[index].x, y: points[index].y)
    }

    /// Length of the segment starting at `index`, or `nil` if either end cannot be drawn.
    private func segmentLength(from index: Int) -> Double? {
        let a = points[index]
        let b = points[index + 1]
        guard isUsable(a), isUsable(b) else { return nil }
        return hypot(b.x - a.x, b.y - a.y)
    }
}
