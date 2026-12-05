import Foundation

/// Shapes saved as ordinary strokes. Port of `ink/shapes.ts`.

public enum ShapeKind: String, CaseIterable, Sendable {
    case line
    case arrow
    case doubleArrow
    case rect
    case ellipse
    case circle
    case axes
    case spline
}

public struct ShapeOption: Equatable, Sendable {
    public var id: ShapeKind
    public var label: String
}

public let shapes: [ShapeOption] = [
    ShapeOption(id: .line, label: "Line"),
    ShapeOption(id: .arrow, label: "Arrow"),
    ShapeOption(id: .doubleArrow, label: "Double arrow"),
    ShapeOption(id: .rect, label: "Rectangle"),
    ShapeOption(id: .circle, label: "Circle"),
    ShapeOption(id: .ellipse, label: "Ellipse"),
    ShapeOption(id: .axes, label: "Coordinate system"),
    ShapeOption(id: .spline, label: "Spline"),
]

public enum HighlightShape: String, Sendable {
    case free
    case line
    case rect
}

/// Fill opacity (of 255) for a highlighter box.
public let highlightFill = 120

/// Below this drag distance (pt) nothing is drawn.
public let minShape = 1.5

private let shapeEllipseSegments = 72
private let headAngle = (28 * Double.pi) / 180

private func signOrOne(_ dx: Double) -> Double {
    if dx == 0 { return 1 }
    return dx < 0 ? -1 : 1
}

/// With `constrain` (Shift), lines snap to 15° steps and boxes become squares.
public func constrainEnd(_ kind: ShapeKind, _ a: Pt, _ b: Pt) -> Pt {
    let dx = b.x - a.x
    let dy = b.y - a.y
    if kind == .circle { return b }
    if kind == .rect || kind == .ellipse || kind == .axes {
        let side = max(abs(dx), abs(dy))
        return Pt(x: a.x + signOrOne(dx) * side, y: a.y + signOrOne(dy) * side)
    }
    let len = hypot(dx, dy)
    let step = Double.pi / 12
    let angle = jsRound(atan2(dy, dx) / step) * step
    return Pt(x: a.x + cos(angle) * len, y: a.y + sin(angle) * len)
}

/// The two wings of an arrow head at `tip` for a shaft coming from `from`: `head` long, each
/// `alpha` radians off the shaft. Also used to regenerate a head after an endpoint drag (SHP-13).
public func arrowWings(_ tip: Pt, _ from: Pt, _ head: Double, _ alpha: Double) -> (Pt, Pt) {
    let angle = atan2(tip.y - from.y, tip.x - from.x)
    return (
        Pt(
            x: tip.x - head * cos(angle - alpha),
            y: tip.y - head * sin(angle - alpha)
        ),
        Pt(
            x: tip.x - head * cos(angle + alpha),
            y: tip.y - head * sin(angle + alpha)
        )
    )
}

private func arrowHead(_ tip: Pt, _ from: Pt, _ width: Double) -> (Pt, Pt) {
    let len = hypot(tip.x - from.x, tip.y - from.y)
    let head = min(max(7 + width * 3, len * 0.18), len * 0.45)
    return arrowWings(tip, from, head, headAngle)
}

public func shapePath(_ kind: ShapeKind, _ a: Pt, _ b: Pt, _ width: Double) -> [Pt] {
    if kind == .line { return [a, b] }
    if kind == .arrow || kind == .doubleArrow {
        let head = arrowHead(b, a, width)
        let forward = [a, b, head.0, b, head.1]
        if kind == .arrow { return forward }
        let tail = arrowHead(a, b, width)
        return [tail.0, a, tail.1, a, b, head.0, b, head.1]
    }
    if kind == .rect {
        return [a, Pt(x: b.x, y: a.y), b, Pt(x: a.x, y: b.y), a]
    }
    if kind == .axes { return axesPath(a, b, width) }
    if kind == .spline { return splinePath([a, b]) }
    let circle = kind == .circle
    let cx = circle ? a.x : (a.x + b.x) / 2
    let cy = circle ? a.y : (a.y + b.y) / 2
    let r = hypot(b.x - a.x, b.y - a.y)
    let rx = circle ? r : abs(b.x - a.x) / 2
    let ry = circle ? r : abs(b.y - a.y) / 2
    var pts: [Pt] = []
    for i in 0...shapeEllipseSegments {
        let t = (Double(i) / Double(shapeEllipseSegments)) * .pi * 2
        pts.append(Pt(x: cx + rx * cos(t), y: cy + ry * sin(t)))
    }
    return pts
}

public func axesPath(_ a: Pt, _ b: Pt, _ width: Double) -> [Pt] {
    let left = min(a.x, b.x)
    let right = max(a.x, b.x)
    let top = min(a.y, b.y)
    let bottom = max(a.y, b.y)
    let origin = Pt(x: left, y: bottom)
    let yTip = Pt(x: left, y: top)
    let xTip = Pt(x: right, y: bottom)
    let up = arrowHead(yTip, origin, width)
    let rightHead = arrowHead(xTip, origin, width)
    return [up.0, yTip, up.1, yTip, origin, xTip, rightHead.0, xTip, rightHead.1]
}

private let splineSteps = 16

public func splinePath(_ points: [Pt]) -> [Pt] {
    var pts: [Pt] = []
    for (index, point) in points.enumerated() {
        if index == 0 || hypot(point.x - points[index - 1].x, point.y - points[index - 1].y) > 1e-6 {
            pts.append(point)
        }
    }
    guard pts.count >= 3 else { return pts }
    var out = [pts[0]]
    for i in 0..<(pts.count - 1) {
        let p0 = pts[max(0, i - 1)]
        let p1 = pts[i]
        let p2 = pts[i + 1]
        let p3 = pts[min(pts.count - 1, i + 2)]
        for s in 1...splineSteps {
            let t = Double(s) / Double(splineSteps)
            let t2 = t * t
            let t3 = t2 * t
            out.append(Pt(
                x: 0.5 * (
                    2 * p1.x
                        + (-p0.x + p2.x) * t
                        + (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2
                        + (-p0.x + 3 * p1.x - 3 * p2.x + p3.x) * t3
                ),
                y: 0.5 * (
                    2 * p1.y
                        + (-p0.y + p2.y) * t
                        + (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2
                        + (-p0.y + 3 * p1.y - 3 * p2.y + p3.y) * t3
                )
            ))
        }
    }
    return out
}

private func plainStroke(
    _ tool: String,
    _ path: [Pt],
    _ color: Rgba,
    _ width: Double,
    _ fill: Int = -1,
    dashes: [Double] = []
) -> Stroke {
    Stroke(
        tool: tool,
        color: color,
        width: width,
        points: path.map { StrokePoint(x: $0.x, y: $0.y, z: noPressure) },
        fill: fill,
        cap: .round,
        dashes: dashes
    )
}

public let closedShapes: Set<String> = ["rect", "circle", "ellipse", "triangle", "polygon"]

/// The `kshape` hint (SHP-16) a drawing tool's shape saves with, so it can be edited later
/// (kallio-qa specs/shape-edit-handles.md §1.1). Axes and splines are not editable in v1: no hint.
/// `kind` is a `ShapeKind` or `RecognizedKind` raw value.
public func kshapeFor(_ kind: String) -> String? {
    switch kind {
    case "line": return "line"
    case "arrow": return "arrow"
    case "doubleArrow": return "darrow"
    case "rect", "triangle", "polygon": return "poly"
    case "ellipse", "circle": return "ellipse"
    case "curve": return "curve"
    default: return nil
    }
}

/// The same stroke with another `kshape` hint (nil removes it).
public func withKShape(_ stroke: Stroke, _ kshape: String?) -> Stroke {
    Stroke(
        tool: stroke.tool,
        color: stroke.color,
        width: stroke.width,
        points: stroke.points,
        fill: stroke.fill,
        cap: stroke.cap,
        dashes: stroke.dashes,
        fn: stroke.fn,
        ts: stroke.ts,
        kshape: kshape
    )
}

private func withHint(_ stroke: Stroke, _ kind: String) -> Stroke {
    guard let hint = kshapeFor(kind) else { return stroke }
    return withKShape(stroke, hint)
}

public func shapeFill(_ kind: String, _ fill: Double) -> Int {
    guard closedShapes.contains(kind), fill.isFinite, fill >= 0 else { return -1 }
    return max(0, min(255, Int(jsRound(fill))))
}

/// The same stroke with another fill (`-1` for none). Used when hold-to-snap closes a pen stroke.
public func withFill(_ stroke: Stroke, _ fill: Int) -> Stroke {
    Stroke(
        tool: stroke.tool,
        color: stroke.color,
        width: stroke.width,
        points: stroke.points,
        fill: fill,
        cap: stroke.cap,
        dashes: stroke.dashes,
        fn: stroke.fn,
        ts: stroke.ts,
        kshape: stroke.kshape
    )
}

/// A no-pressure stroke along `path` (hold-to-shape results); `kind` is the recognised shape, for its `kshape` hint.
public func pathStroke(
    _ tool: DrawingTool,
    _ path: [Pt],
    _ color: Rgba,
    _ width: Double,
    _ fill: Int = -1,
    dashes: [Double] = [],
    kind: String? = nil
) -> Stroke {
    let stroke = plainStroke(tool.rawValue, path, color, width, fill, dashes: dashes)
    guard let kind else { return stroke }
    return withHint(stroke, kind)
}

public func splineStroke(_ points: [Pt], _ color: Rgba, _ width: Double, dashes: [Double] = []) -> Stroke {
    plainStroke("pen", splinePath(points), color, width, dashes: dashes)
}

public func highlightStroke(
    _ kind: HighlightShape,
    _ a: Pt,
    _ b: Pt,
    _ color: Rgba,
    _ width: Double,
    dashes: [Double] = []
) -> Stroke {
    if kind == .line { return withHint(plainStroke("highlighter", [a, b], color, width, dashes: dashes), "line") }
    return withHint(plainStroke("highlighter", shapePath(.rect, a, b, width), color, 0.5, highlightFill), "rect")
}

public func shapeStroke(
    _ kind: ShapeKind,
    _ a: Pt,
    _ b: Pt,
    _ color: Rgba,
    _ width: Double,
    _ fill: Double = -1,
    dashes: [Double] = []
) -> Stroke {
    withHint(
        plainStroke("pen", shapePath(kind, a, b, width), color, width, shapeFill(kind.rawValue, fill), dashes: dashes),
        kind.rawValue
    )
}

public func isShapeLargeEnough(_ a: Pt, _ b: Pt) -> Bool {
    abs(b.x - a.x) >= minShape || abs(b.y - a.y) >= minShape
}
