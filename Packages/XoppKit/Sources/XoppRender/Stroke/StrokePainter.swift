// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec stroke-render.md (see CLEANROOM.md).

import CoreGraphics
import XoppCore

/// One stroke painter for wet ink, tiles, thumbnails and PDF export.
/// The context is y-down, in page points.
public enum StrokePainter {
    /// The opacity a highlighter stroke without its own fill alpha is composited at (spec: highlighter).
    public static let highlighterAlpha = 0.47

    /// Paint a whole stroke.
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

    /// Paint a stroke given by its parts.
    /// - `range`: paint only the points with these indexes (nil = all). The point array is only read.
    /// - `dashPhase`: arc length of the stroke already travelled before the first painted point, so an
    ///   incremental (wet ink) frame lines its dashes up with a full draw.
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
        let whole = 0..<points.count
        let span = range.map { $0.clamped(to: whole) } ?? whole
        guard span.count >= 2 else { return }

        let isHighlighter = tool == "highlighter"
        // The highlighter ignores point widths. For the pen, one width anywhere makes it a pressure stroke.
        let isPressure = !isHighlighter && span.contains { points[$0].z != -1 }
        let outline = StrokeOutline(
            points: points,
            span: span,
            kind: isPressure ? .pressure : .constant(width: width, cap: cap),
            dashes: DashPattern(dashes),
            dashPhase: dashPhase
        )
        let isFilled = fill != -1
        let fillOpacity = CGFloat(min(max(fill, 0), 255)) / 255

        context.saveGState()
        defer { context.restoreGState() }
        context.beginPath()
        context.setShouldAntialias(true)

        if !isHighlighter {
            if isFilled && fillOpacity > 0 {
                outline.fillPolygon(in: context, color: inkColor(color, opacity: fillOpacity))
            }
            outline.paint(in: context, color: inkColor(color, opacity: 1))
            return
        }

        context.setBlendMode(.multiply)
        let solid = inkColor(color, opacity: 1)
        if !isFilled {
            // One painting operation, so a stroke that crosses itself is composited only once.
            context.setAlpha(CGFloat(highlighterAlpha))
            outline.paint(in: context, color: solid)
        } else if fillOpacity > 0 {
            // Interior and outline are drawn opaque into a group; the group is composited once.
            context.setAlpha(fillOpacity)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            outline.fillPolygon(in: context, color: solid)
            outline.paint(in: context, color: solid)
            context.endTransparencyLayer()
        }
    }

    /// The stroke colour's own alpha is deliberately not used.
    private static func inkColor(_ color: Rgba, opacity: CGFloat) -> CGColor {
        CGColor(
            srgbRed: CGFloat(color.r) / 255,
            green: CGFloat(color.g) / 255,
            blue: CGFloat(color.b) / 255,
            alpha: opacity
        )
    }
}
