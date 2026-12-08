import KallioEditor
import UIKit
import XoppCore

/// Drag-to-draw shapes, and a spline built from taps. Nothing under 1.5 pt is kept.
final class ShapeToolController {
    var kind: ShapeKind = .arrow
    var highlight: HighlightShape = .free
    /// SHP-08: opacity (0–255) for closed shapes, `-1` for none. Open shapes (line, arrows, axes) never fill.
    var fill: Int = -1
    var onCommit: ((Stroke, Int) -> Void)?
    var onPreview: ((Stroke, StrokeAnchor) -> Void)?
    var onClear: (() -> Void)?
    /// Called when a tap-built spline starts or ends (committed or cancelled).
    var onSplineActive: ((Bool) -> Void)?

    var hasActiveSpline: Bool { splinePage != nil }

    private var anchor: StrokeAnchor?
    private var from: Pt?
    private var drawing = false
    private var splinePage: Int?
    private var splinePoints: [Pt] = []
    private var lastTap: TimeInterval = 0
    private var color = Rgba(r: 0x33, g: 0x33, b: 0xcc)
    private var width = 1.41
    /// The tool's line style (shapes use the pen's). The highlight box ignores it and stays solid.
    private var style: LineStyle = .solid
    private var tool: DrawingTool = .pen

    func wantsDrag(tool: CanvasTool) -> Bool {
        if tool == .shape, kind != .spline { return true }
        if tool == .highlighter, highlight != .free { return true }
        return false
    }

    func wantsSpline(tool: CanvasTool) -> Bool {
        tool == .shape && kind == .spline
    }

    func begin(anchor: StrokeAnchor, point: CGPoint, tool: CanvasTool, color: Rgba, width: Double, style: LineStyle = .solid) {
        self.anchor = anchor
        self.color = color
        self.width = width
        self.style = style
        self.tool = tool == .highlighter ? .highlighter : .pen
        if wantsSpline(tool: tool) {
            tapSpline(page: anchor.pageIndex, point: Pt(x: point.x, y: point.y))
            return
        }
        drawing = true
        from = Pt(x: point.x, y: point.y)
    }

    func move(to point: CGPoint, constrain: Bool) {
        guard drawing, let from, let anchor else { return }
        var end = Pt(x: point.x, y: point.y)
        if constrain {
            let kind = shapeKind(for: tool)
            end = constrainEnd(kind, from, end)
        }
        guard let stroke = stroke(from: from, to: end) else { return }
        onPreview?(stroke, anchor)
    }

    func end(at point: CGPoint, constrain: Bool) {
        if splinePage != nil, !drawing { return }
        guard drawing, let from, let anchor else {
            drawing = false
            return
        }
        drawing = false
        var end = Pt(x: point.x, y: point.y)
        if constrain {
            end = constrainEnd(shapeKind(for: tool), from, end)
        }
        self.from = nil
        guard isShapeLargeEnough(from, end), let stroke = stroke(from: from, to: end) else {
            onClear?()
            return
        }
        onCommit?(stroke, anchor.pageIndex)
    }

    func cancel() {
        drawing = false
        from = nil
        onClear?()
    }

    func finishSpline(keep: Bool) {
        guard let page = splinePage else { return }
        let points = splinePoints
        splinePage = nil
        splinePoints = []
        onSplineActive?(false)
        guard keep, points.count >= 2 else {
            onClear?()
            return
        }
        onCommit?(splineStroke(points, color, width, dashes: dashesFor(style, width: width)), page)
    }

    private func tapSpline(page: Int, point: Pt) {
        let now = ProcessInfo.processInfo.systemUptime
        if let current = splinePage, current != page {
            finishSpline(keep: true)
        }
        if splinePage == nil {
            splinePage = page
            splinePoints = [point]
            lastTap = now
            previewSpline(hover: nil)
            onSplineActive?(true)
            return
        }
        let last = splinePoints[splinePoints.count - 1]
        let zoom = anchor?.zoom ?? 1
        let near = hypot(last.x - point.x, last.y - point.y) * Double(zoom) <= 10
        if near || now - lastTap < 0.3 {
            finishSpline(keep: true)
            return
        }
        splinePoints.append(point)
        lastTap = now
        previewSpline(hover: nil)
    }

    private func previewSpline(hover: Pt?) {
        guard let anchor, splinePage != nil else { return }
        let pts = hover.map { splinePoints + [$0] } ?? splinePoints
        let stroke = splineStroke(pts.count == 1 ? [pts[0], pts[0]] : pts, color, width, dashes: dashesFor(style, width: width))
        onPreview?(stroke, anchor)
    }

    private func shapeKind(for tool: DrawingTool) -> ShapeKind {
        if tool == .highlighter { return highlight == .rect ? .rect : .line }
        return kind
    }

    private func stroke(from: Pt, to: Pt) -> Stroke? {
        if tool == .highlighter, highlight != .free {
            return highlightStroke(highlight, from, to, color, width, dashes: dashesFor(style, width: width))
        }
        return shapeStroke(kind, from, to, color, width, Double(fill), dashes: dashesFor(style, width: width))
    }
}
