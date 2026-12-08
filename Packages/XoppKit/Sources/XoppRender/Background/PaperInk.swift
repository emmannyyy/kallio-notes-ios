// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec paper.md (see CLEANROOM.md).

import CoreGraphics
import XoppCore

struct PaperSegment {
    var start: CGPoint
    var end: CGPoint

    init(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) {
        start = CGPoint(x: x0, y: y0)
        end = CGPoint(x: x1, y: y1)
    }

    var box: CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }
}

/// Puts lines (here) and dots (`PaperDots.swift`) into the context. Whatever cannot touch the clip
/// is left out, so a canvas tile costs only what it shows. Paths are kept short, which Core
/// Graphics prefers.
struct PaperInk {
    private static let segmentsPerPath = 128

    let context: CGContext
    /// The clip's bounding box in page points, or everything if it cannot be told.
    let visible: CGRect

    init(context: CGContext) {
        self.context = context
        let clip = context.boundingBoxOfClipPath
        let usable = !clip.isNull && clip.minX.isFinite && clip.minY.isFinite
            && clip.width.isFinite && clip.height.isFinite
        visible = usable ? clip : CGRect.infinite
    }

    /// Solid, fully opaque lines of one width and cap.
    func stroke(_ segments: [PaperSegment], width: Double, cap: CGLineCap, color: Rgba) {
        guard !segments.isEmpty else { return }
        context.setStrokeColor(
            red: CGFloat(color.r) / 255,
            green: CGFloat(color.g) / 255,
            blue: CGFloat(color.b) / 255,
            alpha: 1
        )
        context.setLineWidth(CGFloat(width))
        context.setLineCap(cap)

        // A cap reaches less than one width from its end; one point more covers antialiasing.
        let reach = CGFloat(width) + 1
        var points: [CGPoint] = []
        points.reserveCapacity(Self.segmentsPerPath * 2)
        for segment in segments where segment.box.insetBy(dx: -reach, dy: -reach).intersects(visible) {
            points.append(segment.start)
            points.append(segment.end)
            if points.count == Self.segmentsPerPath * 2 {
                context.strokeLineSegments(between: points)
                points.removeAll(keepingCapacity: true)
            }
        }
        if !points.isEmpty { context.strokeLineSegments(between: points) }
    }
}
