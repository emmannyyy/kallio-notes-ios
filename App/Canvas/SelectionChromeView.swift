import UIKit
import XoppCore
import XoppRender

/// The rubber band, the selection frame, the handles, and the rotate knob.
/// Page points. The touch targets are larger than the dots (`SELECT_HANDLE_HIT` on the web).
final class SelectionChromeView: UIView {
    struct State {
        var zoom: CGFloat = 1
        var rubber: (kind: String, points: [Pt])?
        var box: Box?
        var dx: Double = 0
        var dy: Double = 0
        var rotation: (cx: Double, cy: Double, angle: Double)?
        var scale: (sx: Double, sy: Double, ax: Double, ay: Double)?
        /// Points mode (SHP-12): the shape's own handles replace the resize squares.
        var shape: ShapeChrome?
    }

    /// Shape handles, the one being dragged, and the edited stroke drawn live while its original
    /// is left out of the tiles (spec §4: the live shape is never hidden).
    struct ShapeChrome {
        var handles: [ShapeHandle]
        var active: Int?
        var live: Stroke?
        /// Show the rotate knob (Points mode in the Select tool; not during a drag or a finger-tap edit).
        var knob: Bool
    }

    var state = State() {
        didSet { setNeedsDisplay() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let zoom = max(state.zoom, 0.15)
        ctx.setStrokeColor(UIColor(red: 0x3d / 255, green: 0x6d / 255, blue: 0xf2 / 255, alpha: 1).cgColor)
        ctx.setLineWidth(1.5 / zoom)
        if let rubber = state.rubber {
            drawRubber(rubber.kind, rubber.points, zoom: zoom, in: ctx)
        }
        guard var box = state.box else { return }
        if let scale = state.scale {
            box = Box(
                minX: scale.ax + (box.minX - scale.ax) * scale.sx,
                minY: scale.ay + (box.minY - scale.ay) * scale.sy,
                maxX: scale.ax + (box.maxX - scale.ax) * scale.sx,
                maxY: scale.ay + (box.maxY - scale.ay) * scale.sy
            )
        } else if state.rotation == nil {
            box = Box(minX: box.minX + state.dx, minY: box.minY + state.dy, maxX: box.maxX + state.dx, maxY: box.maxY + state.dy)
        }
        ctx.saveGState()
        if let rotation = state.rotation {
            ctx.translateBy(x: CGFloat(rotation.cx), y: CGFloat(rotation.cy))
            ctx.rotate(by: CGFloat(rotation.angle))
            ctx.translateBy(x: CGFloat(-rotation.cx), y: CGFloat(-rotation.cy))
        }
        let path = CGRect(
            x: box.minX,
            y: box.minY,
            width: max(1 / Double(zoom), box.maxX - box.minX),
            height: max(1 / Double(zoom), box.maxY - box.minY)
        )
        ctx.setLineDash(phase: 0, lengths: [6 / zoom, 4 / zoom])
        ctx.stroke(path)
        ctx.setLineDash(phase: 0, lengths: [])
        if let shape = state.shape {
            if shape.knob { drawKnob(box, zoom: zoom, in: ctx) }
            ctx.restoreGState()
            if let live = shape.live {
                ctx.saveGState()
                StrokePainter.draw(live, in: ctx)
                ctx.restoreGState()
            }
            drawShapeHandles(shape, zoom: zoom, in: ctx)
            return
        }
        let radius = 8 / zoom
        ctx.setFillColor(UIColor.white.cgColor)
        for handle in selectionHandles(box, zoom: Double(zoom)) {
            let r = handle.id.count == 2 ? radius : radius * 0.75
            let dot = CGRect(x: CGFloat(handle.x) - r, y: CGFloat(handle.y) - r, width: r * 2, height: r * 2)
            ctx.fillEllipse(in: dot)
            ctx.strokeEllipse(in: dot)
        }
        if state.rotation == nil, state.scale == nil, state.dx == 0, state.dy == 0 {
            drawKnob(box, zoom: zoom, in: ctx)
        }
        ctx.restoreGState()
    }

    private func drawKnob(_ box: Box, zoom: CGFloat, in ctx: CGContext) {
        let cx = CGFloat((box.minX + box.maxX) / 2)
        let knobY = CGFloat(box.maxY) + 34 / zoom
        ctx.move(to: CGPoint(x: cx, y: CGFloat(box.maxY)))
        ctx.addLine(to: CGPoint(x: cx, y: knobY - 11 / zoom))
        ctx.strokePath()
        ctx.setFillColor(UIColor(red: 0x3d / 255, green: 0x6d / 255, blue: 0xf2 / 255, alpha: 1).cgColor)
        let r = 11 / zoom
        ctx.fillEllipse(in: CGRect(x: cx - r, y: knobY - r, width: r * 2, height: r * 2))
    }

    /// Shape handles (spec §7), a constant size on screen at every zoom: vertex, endpoint and axis
    /// handles are a 12 pt white circle with a 2 pt accent ring; the bend handle is a 10 pt accent
    /// circle with a 1.5 pt white ring. The dragged one fills with accent and grows 1.25×. A 1 pt
    /// soft shadow keeps them visible on dark ink and images. Accent `#2f62e6` light, `#3b6bf0` dark.
    private func drawShapeHandles(_ shape: ShapeChrome, zoom: CGFloat, in ctx: CGContext) {
        let accent = BarChrome.accent.resolvedColor(with: traitCollection).cgColor
        let white = UIColor.white.cgColor
        ctx.saveGState()
        ctx.setLineDash(phase: 0, lengths: [])
        for handle in shape.handles {
            let bend = handle.role == .bend
            let active = handle.id == shape.active
            let r = ((bend ? 5 : 6) * (active ? 1.25 : 1)) / zoom
            let c = CGPoint(x: handle.x, y: handle.y)
            func circle(_ radius: CGFloat) -> CGRect {
                CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)
            }
            ctx.setFillColor(UIColor(white: 0, alpha: 0.25).cgColor)
            ctx.fillEllipse(in: circle(r + 1 / zoom))
            ctx.setFillColor(bend || active ? accent : white)
            ctx.fillEllipse(in: circle(r))
            let ring: CGFloat = bend ? 1.5 : 2
            ctx.setLineWidth(ring / zoom)
            ctx.setStrokeColor(bend ? white : accent)
            ctx.strokeEllipse(in: circle(r - ring / 2 / zoom))
        }
        ctx.restoreGState()
    }

    private func drawRubber(_ kind: String, _ points: [Pt], zoom: CGFloat, in ctx: CGContext) {
        ctx.setFillColor(UIColor(red: 0x3d / 255, green: 0x6d / 255, blue: 0xf2 / 255, alpha: 0.12).cgColor)
        if kind == "rect", let a = points.first, let b = points.last {
            let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
            ctx.fill(rect)
            ctx.stroke(rect)
            return
        }
        guard points.count >= 2 else { return }
        ctx.beginPath()
        ctx.move(to: CGPoint(x: points[0].x, y: points[0].y))
        for point in points.dropFirst() {
            ctx.addLine(to: CGPoint(x: point.x, y: point.y))
        }
        ctx.strokePath()
    }
}

struct SelectionHandle {
    var id: String
    var x: Double
    var y: Double
}

/// Corners, and side handles once that side is at least 44 screen points.
func selectionHandles(_ box: Box, zoom: Double, edges: Bool = true) -> [SelectionHandle] {
    let cx = (box.minX + box.maxX) / 2
    let cy = (box.minY + box.maxY) / 2
    var out = [
        SelectionHandle(id: "nw", x: box.minX, y: box.minY),
        SelectionHandle(id: "ne", x: box.maxX, y: box.minY),
        SelectionHandle(id: "se", x: box.maxX, y: box.maxY),
        SelectionHandle(id: "sw", x: box.minX, y: box.maxY),
    ]
    guard edges else { return out }
    let z = max(zoom, 0.15)
    if (box.maxX - box.minX) * z >= 44 { out.append(contentsOf: [
        SelectionHandle(id: "n", x: cx, y: box.minY),
        SelectionHandle(id: "s", x: cx, y: box.maxY),
    ]) }
    if (box.maxY - box.minY) * z >= 44 { out.append(contentsOf: [
        SelectionHandle(id: "e", x: box.maxX, y: cy),
        SelectionHandle(id: "w", x: box.minX, y: cy),
    ]) }
    return out
}

/// 15° steps when the angle is within 4°. Radians.
func snapSelectionAngle(_ angle: Double) -> Double {
    let snap = Double.pi / 12
    let slop = 4 * Double.pi / 180
    let near = (angle / snap).rounded() * snap
    return abs(angle - near) <= slop ? near : angle
}
