import UIKit
import XoppCore

/// Move by dragging the body, turn by dragging the knob. Both snap the angle to 15° within 3°.
/// A pen or highlighter that starts within 14 screen points of an edge locks to that edge.
final class RulerController {
    private(set) var model: Ruler?
    private let view = RulerView()
    private weak var pageView: UIView?
    private var drag: Drag?

    private struct Drag {
        var kind: RulerHit
        var start: Pt
        var from: Ruler
        var pivot: Pt
    }

    var isOn: Bool { model != nil }

    func hit(pagePoint: CGPoint, zoom: CGFloat) -> RulerHit? {
        guard let model else { return nil }
        return hitRuler(model, pagePoint.x, pagePoint.y, Double(zoom))
    }

    func edge(pagePoint: CGPoint, zoom: CGFloat, tool: CanvasTool, highlight: HighlightShape) -> Int? {
        guard let model else { return nil }
        let freehand = tool == .pen || (tool == .highlighter && highlight == .free)
        guard freehand else { return nil }
        return snapEdge(model, pagePoint.x, pagePoint.y, Double(zoom))
    }

    /// Across the middle of the page in view, or put away. The length is at most 90% of the page.
    func toggle(pageView: UIView, pageIndex: Int, pageWidth: Double, pageHeight: Double, midY: Double) {
        if model != nil {
            hide()
            return
        }
        let length = min(rulerLength, pageWidth * 0.9)
        let y = min(max(20, midY), pageHeight - 90)
        model = Ruler(
            page: pageIndex,
            x: (pageWidth - length) / 2,
            y: y,
            angle: 0,
            length: length,
            label: nil
        )
        attach(pageView)
        redraw(zoom: 1)
    }

    func setZoom(_ zoom: CGFloat) {
        view.zoom = zoom
        view.setNeedsDisplay()
    }

    func hide() {
        model = nil
        drag = nil
        view.removeFromSuperview()
        pageView = nil
    }

    func beginDrag(pagePoint: CGPoint, zoom: CGFloat) -> Bool {
        guard let model, let hit = hitRuler(model, pagePoint.x, pagePoint.y, Double(zoom)) else { return false }
        drag = Drag(kind: hit, start: Pt(x: pagePoint.x, y: pagePoint.y), from: model, pivot: centre(model))
        return true
    }

    func moveDrag(pagePoint: CGPoint, zoom: CGFloat) {
        guard let drag, var model = model else { return }
        let point = Pt(x: pagePoint.x, y: pagePoint.y)
        if drag.kind == .body {
            model.x = drag.from.x + point.x - drag.start.x
            model.y = drag.from.y + point.y - drag.start.y
            model.label = nil
        } else {
            let turn = atan2(point.y - drag.pivot.y, point.x - drag.pivot.x)
                - atan2(drag.start.y - drag.pivot.y, drag.start.x - drag.pivot.x)
            let angle = snapRulerAngle(drag.from.angle + turn)
            let d = angle - drag.from.angle
            let ox = drag.from.x - drag.pivot.x
            let oy = drag.from.y - drag.pivot.y
            model.x = drag.pivot.x + ox * cos(d) - oy * sin(d)
            model.y = drag.pivot.y + ox * sin(d) + oy * cos(d)
            model.angle = angle
            model.label = RulerLabel(text: formatDegrees(-angle), s: model.length / 2)
        }
        self.model = model
        self.drag = drag
        redraw(zoom: zoom)
    }

    func endDrag() {
        drag = nil
        model?.label = nil
        view.ruler = model
        view.setNeedsDisplay()
    }

    /// A locked stroke is two points, from the start along the edge to the pen, offset by half the width.
    func lockedEnds(start: CGPoint, current: CGPoint, side: Int, width: Double) -> (Pt, Pt)? {
        guard var model else { return nil }
        let s0 = toLocal(model, start.x, start.y).s
        var s1 = toLocal(model, current.x, current.y).s
        s1 = max(-model.length * 0.5, min(model.length * 1.5, s1))
        let a = edgePoint(model, s0, side, width)
        let b = edgePoint(model, s1, side, width)
        model.label = RulerLabel(text: formatCm(s1 - s0), s: max(0, min(model.length, s1)))
        self.model = model
        view.ruler = model
        view.setNeedsDisplay()
        return (a, b)
    }

    /// A deleted page must not leave the ruler pointing past the end of the document.
    func clamp(pageCount: Int) {
        guard var model else { return }
        let next = min(model.page, max(0, pageCount - 1))
        if next != model.page {
            model.page = next
            self.model = model
            view.ruler = model
        }
        if pageView?.superview == nil {
            hide()
        }
    }

    func clearLabel() {
        model?.label = nil
        view.ruler = model
        view.setNeedsDisplay()
    }

    private func attach(_ page: UIView) {
        if pageView !== page {
            view.removeFromSuperview()
            pageView = page
            view.frame = page.bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            page.addSubview(view)
        }
        page.bringSubviewToFront(view)
    }

    private func redraw(zoom: CGFloat) {
        view.ruler = model
        view.zoom = zoom
        view.setNeedsDisplay()
    }
}
