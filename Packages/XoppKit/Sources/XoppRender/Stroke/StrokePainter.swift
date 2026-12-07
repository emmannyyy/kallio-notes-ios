// SPDX-License-Identifier: GPL-2.0-or-later
// Parts of this file were translated from Xournal++ (https://github.com/xournalpp/xournalpp)
// C++ to Swift and changed for Kallio Notes in 2026. Upstream source:
//   src/core/view/StrokeView.{h,cpp}, src/core/view/StrokeViewHelper.cpp,
//   src/core/control/xojfile/LoadHandler.cpp
// Copyright (C) the Xournal++ authors. See NOTICE.md.

import CoreGraphics
import XoppCore

/// One stroke painter for wet ink, tiles, thumbnails and export.
/// The context is y-down (see `BitmapContext`). Highlighter ink is multiply at alpha 0.47.
/// A filled highlighter paints opaque into a transparency layer, then that layer is multiplied
/// once, so the same path works in a PDF context (which reports a zero bitmap size).
public enum StrokePainter {
    public static let highlighterAlpha = 0.47

    public static func draw(_ stroke: Stroke, in context: CGContext) {
        draw(
            in: context,
            tool: stroke.tool,
            color: stroke.color,
            width: stroke.width,
            points: stroke.points,
            fill: stroke.fill,
            cap: stroke.cap,
            dashes: stroke.dashes
        )
    }

    /// `range` limits the draw to those indexes. The point storage is only read.
    /// `dashPhase` is the arc length already travelled before `span[0]`, so incremental wet frames
    /// stay aligned with a full draw of the stroke.
    public static func draw(
        in context: CGContext,
        tool: String,
        color: Rgba,
        width: Double,
        points: [StrokePoint],
        range: Range<Int>? = nil,
        fill: Int = -1,
        cap: CapStyle = .round,
        dashes: [Double] = [],
        dashPhase: Double = 0
    ) {
        let span = StrokePointSpan(points, range: range)
        if span.count < 2 { return }
        let highlighter = tool == "highlighter"
        let rgb = opaque(color)
        context.saveGState()
        context.setLineJoin(.round)
        context.setLineCap(cgCap(cap))
        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)

        if !highlighter && fill != -1 {
            context.beginPath()
            trace(context, span)
            setFill(context, rgb, alpha: CGFloat(fill) / 255)
            context.fillPath()
        }

        if highlighter {
            let alpha = fill != -1 ? Double(fill) / 255 : highlighterAlpha
            if fill != -1 {
                // Group the opaque fill and stroke, then multiply the group once.
                context.setBlendMode(.multiply)
                context.setAlpha(CGFloat(alpha))
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                context.setBlendMode(.normal)
                context.setAlpha(1)
                setStroke(context, rgb, alpha: 1)
                setFill(context, rgb, alpha: 1)
                context.beginPath()
                trace(context, span)
                context.fillPath()
                drawNoPressure(context, width: width, cap: cap, dashes: dashes, dashPhase: dashPhase, span: span)
                context.endTransparencyLayer()
            } else {
                context.setBlendMode(.multiply)
                context.setAlpha(CGFloat(alpha))
                setStroke(context, rgb, alpha: 1)
                setFill(context, rgb, alpha: 1)
                drawNoPressure(context, width: width, cap: cap, dashes: dashes, dashPhase: dashPhase, span: span)
            }
        } else if spanHasPressure(span) {
            setFill(context, rgb, alpha: 1)
            drawPressure(context, dashes: dashes, dashPhase: dashPhase, span: span)
        } else {
            setStroke(context, rgb, alpha: 1)
            setFill(context, rgb, alpha: 1)
            drawNoPressure(context, width: width, cap: cap, dashes: dashes, dashPhase: dashPhase, span: span)
        }
        context.restoreGState()
    }
}

private let tau = Double.pi * 2

private func cgCap(_ cap: CapStyle) -> CGLineCap {
    switch cap {
    case .round: return .round
    case .butt: return .butt
    case .square: return .square
    }
}

private func setStroke(_ ctx: CGContext, _ color: Rgba, alpha: CGFloat) {
    ctx.setStrokeColor(red: CGFloat(color.r) / 255, green: CGFloat(color.g) / 255, blue: CGFloat(color.b) / 255, alpha: alpha)
}

private func setFill(_ ctx: CGContext, _ color: Rgba, alpha: CGFloat) {
    ctx.setFillColor(red: CGFloat(color.r) / 255, green: CGFloat(color.g) / 255, blue: CGFloat(color.b) / 255, alpha: alpha)
}

/// A dash list is painted only when every length is finite and non-negative and the pattern
/// actually advances. `cust: 0 0` and a negative length would otherwise hang the contour walker,
/// so those strokes are solid.
func dashesPaint(_ dashes: [Double]) -> Bool {
    guard !dashes.isEmpty else { return false }
    var sum = 0.0
    for dash in dashes {
        if !dash.isFinite || dash < 0 { return false }
        sum += dash
    }
    return sum > 1e-6
}

private func setDash(_ ctx: CGContext, _ dashes: [Double], phase: Double = 0) {
    guard dashesPaint(dashes) else {
        ctx.setLineDash(phase: 0, lengths: [])
        return
    }
    var lengths: [CGFloat] = []
    lengths.reserveCapacity(dashes.count)
    var sum = 0.0
    for dash in dashes {
        lengths.append(CGFloat(dash))
        sum += dash
    }
    let period = dashes.count.isMultiple(of: 2) ? sum : sum * 2
    let wrapped = phase > 0 && phase.isFinite && period > 1e-6 ? phase.truncatingRemainder(dividingBy: period) : 0
    ctx.setLineDash(phase: CGFloat(wrapped), lengths: lengths)
}

private func trace(_ ctx: CGContext, _ span: StrokePointSpan) {
    let first = span[0]
    ctx.move(to: CGPoint(x: first.x, y: first.y))
    if span.count > 1 {
        for index in 1..<span.count {
            let point = span[index]
            ctx.addLine(to: CGPoint(x: point.x, y: point.y))
        }
    }
}

private func spanHasPressure(_ span: StrokePointSpan) -> Bool {
    for index in 0..<span.count where span[index].z != noPressure {
        return true
    }
    return false
}

/// Split on non-positive pressure the way `LoadHandler::fixNullPressureValues` does.
/// Portions with the span index each one starts at (dashed strokes carry the pattern across gaps).
private func pressurePortions(_ span: StrokePointSpan) -> [(points: [StrokePoint], start: Int)] {
    var out: [(points: [StrokePoint], start: Int)] = []
    var index = 0
    while index < span.count {
        while index < span.count && !(span[index].z > 0) { index += 1 }
        if index >= span.count { break }
        let start = index
        index += 1
        while index < span.count && span[index].z > 0 { index += 1 }
        let end = min(span.count, index + 1)
        var portion: [StrokePoint] = []
        portion.reserveCapacity(end - start)
        for cursor in start..<end { portion.append(span[cursor]) }
        portion[portion.count - 1].z = noPressure
        if portion.count >= 2 { out.append((portion, start)) }
        if index < span.count && !(span[index].z > 0) { index += 1 }
    }
    return out
}

private func drawNoPressure(
    _ ctx: CGContext,
    width: Double,
    cap: CapStyle,
    dashes: [Double],
    dashPhase: Double,
    span: StrokePointSpan
) {
    let first = span[0]
    let last = span[span.count - 1]
    let zero = span.count == 2 && first.x == last.x && first.y == last.y
    ctx.setLineWidth(CGFloat(width))
    setDash(ctx, dashes, phase: dashPhase)
    ctx.setLineCap(cgCap(cap))
    ctx.setLineJoin(.round)
    if zero && cap == .round {
        ctx.beginPath()
        ctx.addArc(
            center: CGPoint(x: first.x, y: first.y),
            radius: CGFloat(width / 2),
            startAngle: 0,
            endAngle: CGFloat(tau),
            clockwise: false
        )
        ctx.fillPath()
        return
    }
    ctx.beginPath()
    trace(ctx, span)
    ctx.strokePath()
}

private func drawPressure(_ ctx: CGContext, dashes: [Double], dashPhase: Double, span: StrokePointSpan) {
    // Arc length from span[0] to span[walked], advanced once over the whole stroke (portions are in order).
    var along = 0.0
    var walked = 0
    for (portion, start) in pressurePortions(span) where portion.count >= 2 {
        let first = portion[0]
        let last = portion[portion.count - 1]
        ctx.beginPath()
        if portion.count == 2 && first.x == last.x && first.y == last.y && first.z > 0 {
            ctx.addArc(
                center: CGPoint(x: first.x, y: first.y),
                radius: CGFloat(0.5 * first.z),
                startAngle: 0,
                endAngle: CGFloat(tau),
                clockwise: false
            )
        } else if dashesPaint(dashes) {
            // The pattern runs on along the whole stroke, across pressure gaps, like the PDF export.
            while walked < start {
                along += hypot(span[walked + 1].x - span[walked].x, span[walked + 1].y - span[walked].y)
                walked += 1
            }
            addDashedContour(ctx, portion, dashes, phase: dashPhase + along)
        } else {
            addContour(ctx, portion)
        }
        ctx.fillPath()
    }
}

