import AppKit
import KallioEditor
import XoppCore

/// The rubber band, the selection frame, the eight resize handles and the rotate knob, drawn
/// over the viewport. It draws in screen points: scrolling and zooming move the frame through
/// `state.pageFrame`, so nothing here is divided by the zoom.
final class SelectionChromeView: NSView {
    struct State {
        /// The selection's page origin in zoom-1 document points.
        var pageFrame: CGRect = .zero
        var zoom: CGFloat = 1
        var rubber: (kind: String, points: [Pt])?
        var box: Box?
        var dx: Double = 0
        var dy: Double = 0
        var rotation: (cx: Double, cy: Double, angle: Double)?
        var scale: (sx: Double, sy: Double, ax: Double, ay: Double)?
    }

    /// The view whose coordinates the state's page points are measured from.
    weak var documentView: NSView?

    var state = State() {
        didSet { needsDisplay = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        clipsToBounds = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.actions = NoAnimation.actions
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    /// A chrome view never takes a click: the canvas below it keeps every event.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let accent = KallioPalette.accent.cgColor(dark: isDark)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setStrokeColor(accent)
        ctx.setLineWidth(1.5)

        if let rubber = state.rubber {
            drawRubber(rubber.kind, rubber.points, accent: accent, in: ctx)
        }
        guard let box = state.box else { return }

        let corners = [
            viewPoint(box.minX, box.minY),
            viewPoint(box.maxX, box.minY),
            viewPoint(box.maxX, box.maxY),
            viewPoint(box.minX, box.maxY),
        ]
        ctx.saveGState()
        ctx.setLineDash(phase: 0, lengths: [6, 4])
        ctx.beginPath()
        ctx.move(to: corners[0])
        for corner in corners.dropFirst() { ctx.addLine(to: corner) }
        ctx.closePath()
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])

        for handle in selectionHandles(box, zoom: Double(state.zoom)) {
            let centre = viewPoint(handle.x, handle.y)
            let radius: CGFloat = handle.id.count == 2 ? 4 : 3
            let dot = CGRect(
                x: centre.x - radius, y: centre.y - radius,
                width: radius * 2, height: radius * 2
            )
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.fillEllipse(in: dot)
            ctx.setStrokeColor(accent)
            ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: dot)
        }

        if state.rotation == nil, state.scale == nil, state.dx == 0, state.dy == 0 {
            drawKnob(box, accent: accent, in: ctx)
        }
        ctx.restoreGState()
    }

    // MARK: Geometry

    /// A page point through the live drag (move, resize or rotate), still in page points.
    private func dragged(_ x: Double, _ y: Double) -> CGPoint {
        var point = CGPoint(x: x, y: y)
        if let scale = state.scale {
            point.x = scale.ax + (point.x - scale.ax) * scale.sx
            point.y = scale.ay + (point.y - scale.ay) * scale.sy
        } else if let rotation = state.rotation {
            let c = cos(rotation.angle)
            let s = sin(rotation.angle)
            let dx = point.x - rotation.cx
            let dy = point.y - rotation.cy
            point.x = rotation.cx + c * dx - s * dy
            point.y = rotation.cy + s * dx + c * dy
        } else {
            point.x += state.dx
            point.y += state.dy
        }
        return point
    }

    /// Page point → viewport point. Plain scrolling changes the conversion, not the state.
    private func viewPoint(_ x: Double, _ y: Double) -> CGPoint {
        let page = dragged(x, y)
        let document = CGPoint(x: state.pageFrame.minX + page.x, y: state.pageFrame.minY + page.y)
        guard let documentView else { return document }
        return convert(document, from: documentView)
    }

    // MARK: Drawing

    private var isDark: Bool {
        effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    private func drawRubber(_ kind: String, _ points: [Pt], accent: CGColor, in ctx: CGContext) {
        ctx.setFillColor(accent.copy(alpha: 0.12) ?? accent)
        if kind == "rect", let a = points.first, let b = points.last {
            let first = viewPoint(a.x, a.y)
            let second = viewPoint(b.x, b.y)
            let rect = CGRect(
                x: min(first.x, second.x),
                y: min(first.y, second.y),
                width: abs(second.x - first.x),
                height: abs(second.y - first.y)
            )
            ctx.fill(rect)
            ctx.stroke(rect)
            return
        }
        guard points.count >= 2 else { return }
        ctx.beginPath()
        ctx.move(to: viewPoint(points[0].x, points[0].y))
        for point in points.dropFirst() {
            ctx.addLine(to: viewPoint(point.x, point.y))
        }
        ctx.strokePath()
    }

    private func drawKnob(_ box: Box, accent: CGColor, in ctx: CGContext) {
        let centreX = (box.minX + box.maxX) / 2
        let bottom = viewPoint(centreX, box.maxY)
        let knob = viewPoint(centreX, box.maxY + 34 / Double(max(state.zoom, 0.15)))
        let radius: CGFloat = 5.5
        ctx.setStrokeColor(accent)
        ctx.setLineWidth(1.5)
        ctx.beginPath()
        ctx.move(to: bottom)
        ctx.addLine(to: CGPoint(x: knob.x, y: knob.y + radius))
        ctx.strokePath()
        ctx.setFillColor(accent)
        ctx.fillEllipse(in: CGRect(
            x: knob.x - radius, y: knob.y - radius,
            width: radius * 2, height: radius * 2
        ))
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
    if (box.maxX - box.minX) * z >= 44 {
        out.append(contentsOf: [
            SelectionHandle(id: "n", x: cx, y: box.minY),
            SelectionHandle(id: "s", x: cx, y: box.maxY),
        ])
    }
    if (box.maxY - box.minY) * z >= 44 {
        out.append(contentsOf: [
            SelectionHandle(id: "e", x: box.maxX, y: cy),
            SelectionHandle(id: "w", x: box.minX, y: cy),
        ])
    }
    return out
}

/// 15° steps when the angle is within 4°. Radians.
func snapSelectionAngle(_ angle: Double) -> Double {
    let snap = Double.pi / 12
    let slop = 4 * Double.pi / 180
    let near = (angle / snap).rounded() * snap
    return abs(angle - near) <= slop ? near : angle
}
