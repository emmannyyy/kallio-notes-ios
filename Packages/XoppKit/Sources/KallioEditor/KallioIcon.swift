import CoreGraphics
import Foundation

/// The Kallio Stroke-1.8 icon set (UI_SPEC §4) as platform-neutral paths: a 24-unit box, stroke 1.8,
/// round caps and joins. Stroke `path(in:)` with `lineWidth(forSide:)` and, when `fillPath(in:)` is
/// not nil, fill that too, in the same colour. Each app wraps these in its own template images.
public enum KallioIcon: String, CaseIterable, Sendable {
    // Editor bar, popovers and panels.
    case documents, pages, menu, pen, highlighter, eraser, shapes, text
    /// Select: the rope lasso.
    case lasso
    /// The rectangle choice of Select: a dashed marquee.
    case marquee
    case ruler, laser, moreTools, undo, redo, hideBar, showBar, share, fitContent
    /// The editor's Find magnifier. The library's search field uses `search`.
    case find
    case resultList, latex, check, editPoints, bookmark, bookmarkFilled, contents
    case chevronUp, chevronRight, chevronDown
    // Library and tab bar. `close` is also used by the editor.
    case docs, clock, star, starFilled, trash, plus, grid, list, sidebar, more, folder, folderFilled
    case settings, cloud, cloudUp, close, tabs, search, sort, page, pdf
    /// The library's "select notebooks" button: a ticked circle.
    case selectItems

    /// Side of the view box the paths are written in.
    public static let viewBoxSize: CGFloat = 24
    /// Stroke width in view box units.
    public static let strokeWidth: CGFloat = 1.8
    public static let lineCap = CGLineCap.round
    public static let lineJoin = CGLineJoin.round

    /// The stroke width for an icon drawn `side` points square.
    public static func lineWidth(forSide side: CGFloat) -> CGFloat {
        strokeWidth * side / viewBoxSize
    }

    /// The centre line to stroke, fitted to the top left square of `rect` (y down).
    public func path(in rect: CGRect) -> CGPath {
        IconBuilder.path(ops, in: rect)
    }

    /// Areas filled as well as stroked: the filled variants and the vertex dots of `editPoints`.
    public func fillPath(in rect: CGRect) -> CGPath? {
        switch self {
        case .starFilled, .folderFilled, .bookmarkFilled:
            return path(in: rect)
        case .editPoints:
            return IconBuilder.path([.circle(5, 17.5, 2.1), .circle(12, 7.5, 2.1), .circle(19, 15.5, 2.1)], in: rect)
        default:
            return nil
        }
    }

    private var ops: [IconOp] {
        switch self {
        case .documents:
            return library
        case .pages:
            return pagesIcon
        case .menu:
            return menuIcon
        case .pen:
            return penIcon
        case .highlighter:
            return highlighterIcon
        case .eraser:
            return eraserIcon
        case .shapes:
            return arrow
        case .text:
            return textIcon
        case .lasso:
            return lassoIcon
        case .marquee:
            return marqueeIcon
        case .ruler:
            return rulerIcon
        case .laser:
            return laserIcon
        case .moreTools:
            return moreIcon
        case .undo:
            return undoIcon
        case .redo:
            return redoIcon
        case .hideBar:
            return hideIcon
        case .showBar:
            return showIcon
        case .share:
            return shareIcon
        case .fitContent:
            return fitContentIcon
        case .find:
            return [.circle(10.5, 10.5, 6.5), .move(15.2, 15.2), .line(20, 20)]
        case .resultList:
            return [
                .move(9, 6.5), .line(20, 6.5), .move(9, 12), .line(20, 12), .move(9, 17.5), .line(20, 17.5),
                .move(4.5, 6.5), .line(4.6, 6.5), .move(4.5, 12), .line(4.6, 12), .move(4.5, 17.5), .line(4.6, 17.5),
            ]
        case .latex:
            return [.move(17, 5.5), .line(7, 5.5), .line(12.5, 12), .line(7, 18.5), .line(17, 18.5)]
        case .check:
            return [.move(5, 12.5), .line(10, 17.5), .line(19, 7)]
        case .editPoints:
            return [.move(5, 17.5), .line(12, 7.5), .line(19, 15.5)]
        case .bookmark, .bookmarkFilled:
            return ribbonIcon
        case .contents:
            return [
                .move(9, 6.5), .line(19.5, 6.5), .move(9, 12), .line(19.5, 12), .move(9, 17.5), .line(19.5, 17.5),
                .circle(5, 6.5, 0.6), .circle(5, 12, 0.6), .circle(5, 17.5, 0.6),
            ]
        case .chevronUp:
            return [.move(6, 14.5), .line(12, 8.5), .line(18, 14.5)]
        case .chevronRight:
            return [.move(9.5, 6), .line(15.5, 12), .line(9.5, 18)]
        case .chevronDown:
            return [.move(6, 9.5), .line(12, 15.5), .line(18, 9.5)]
        case .docs:
            return [.rounded(3, 3, 7.5, 7.5, 1.6), .rounded(13.5, 3, 7.5, 7.5, 1.6), .rounded(3, 13.5, 7.5, 7.5, 1.6), .rounded(13.5, 13.5, 7.5, 7.5, 1.6)]
        case .clock:
            return [.circle(12, 12, 8.5), .move(12, 7.5), .line(12, 12), .line(15, 14)]
        case .star, .starFilled:
            return starOps
        case .trash:
            return [
                .move(4, 7), .line(20, 7), .move(9.5, 7), .line(9.5, 4.5), .line(14.5, 4.5), .line(14.5, 7),
                .move(6.5, 7), .line(7.5, 20), .line(16.5, 20), .line(17.5, 7), .move(10, 11), .line(10, 17), .move(14, 11), .line(14, 17),
            ]
        case .plus:
            return [.move(12, 5), .line(12, 19), .move(5, 12), .line(19, 12)]
        case .grid:
            return [.rounded(4, 4, 6.5, 6.5, 1.2), .rounded(13.5, 4, 6.5, 6.5, 1.2), .rounded(4, 13.5, 6.5, 6.5, 1.2), .rounded(13.5, 13.5, 6.5, 6.5, 1.2)]
        case .list:
            return [.move(5, 7), .line(19, 7), .move(5, 12), .line(19, 12), .move(5, 17), .line(19, 17)]
        case .sidebar:
            return [.rounded(4, 4, 16, 16, 2), .move(10, 4), .line(10, 20)]
        case .more:
            return [.circle(6, 12, 0.6), .circle(12, 12, 0.6), .circle(18, 12, 0.6)]
        case .folder, .folderFilled:
            return [
                .move(3.5, 7.5), .line(3.5, 18), .line(20.5, 18), .line(20.5, 8.5), .line(11.5, 8.5), .line(9.5, 6), .line(3.5, 6), .close,
            ]
        case .settings:
            var ops: [IconOp] = [.circle(12, 12, 3), .circle(12, 12, 6.5)]
            for index in 0..<8 {
                let angle = CGFloat(index) * .pi / 4
                ops.append(.move(12 + cos(angle) * 6.5, 12 + sin(angle) * 6.5))
                ops.append(.line(12 + cos(angle) * 9, 12 + sin(angle) * 9))
            }
            return ops
        case .cloud:
            return cloudOps
        case .cloudUp:
            return cloudOps + [.move(12, 16.5), .line(12, 11), .move(9.8, 13.2), .line(12, 11), .line(14.2, 13.2)]
        case .close:
            return [.move(7, 7), .line(17, 17), .move(17, 7), .line(7, 17)]
        case .tabs:
            return [.rounded(4, 8, 16, 12, 2), .move(7, 5), .line(17, 5)]
        case .search:
            return [.circle(10.5, 10.5, 6), .move(15, 15), .line(20, 20)]
        case .page:
            return [.move(6.5, 3.5), .line(14, 3.5), .line(18.5, 8), .line(18.5, 20.5), .line(6.5, 20.5), .close, .move(14, 3.5), .line(14, 8), .line(18.5, 8)]
        case .pdf:
            return [.move(6.5, 3.5), .line(14, 3.5), .line(18.5, 8), .line(18.5, 20.5), .line(6.5, 20.5), .close, .move(9, 12.5), .line(16, 12.5), .move(9, 16), .line(14, 16)]
        case .sort:
            return [.move(5, 7), .line(19, 7), .move(7.5, 12), .line(16.5, 12), .move(10, 17), .line(14, 17)]
        case .selectItems:
            return [.circle(12, 12, 8.5), .move(8.5, 12.3), .line(11, 14.8), .line(15.8, 9.6)]
        }
    }
}

private enum IconBuilder {
    static func path(_ ops: [IconOp], in rect: CGRect) -> CGPath {
        let scale = min(rect.width, rect.height) / 24
        let path = CGMutablePath()
        var cursor = CGPoint.zero
        func map(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * scale, y: rect.minY + y * scale)
        }
        func ellipse(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) {
            path.addEllipse(in: CGRect(
                x: rect.minX + (cx - rx) * scale,
                y: rect.minY + (cy - ry) * scale,
                width: rx * 2 * scale,
                height: ry * 2 * scale
            ))
        }
        for op in ops {
            switch op {
            case .move(let x, let y):
                cursor = CGPoint(x: x, y: y)
                path.move(to: map(x, y))
            case .line(let x, let y):
                cursor = CGPoint(x: x, y: y)
                path.addLine(to: map(x, y))
            case .close:
                path.closeSubpath()
            case .rounded(let x, let y, let w, let h, let radius):
                addContinuousRoundedRect(
                    to: path,
                    rect: CGRect(x: rect.minX + x * scale, y: rect.minY + y * scale, width: w * scale, height: h * scale),
                    radius: radius * scale
                )
            case .ellipse(let cx, let cy, let rx, let ry):
                ellipse(cx, cy, rx, ry)
            case .circle(let cx, let cy, let r):
                ellipse(cx, cy, r, r)
            case .arc(let rx, let ry, let large, let sweep, let x, let y, let relative):
                let end = relative ? CGPoint(x: cursor.x + x, y: cursor.y + y) : CGPoint(x: x, y: y)
                for point in IconArc.samples(from: cursor, to: end, rx: rx, ry: ry, large: large, sweep: sweep) {
                    path.addLine(to: map(point.x, point.y))
                }
                cursor = end
            case .curve(let c1x, let c1y, let c2x, let c2y, let x, let y):
                path.addCurve(to: map(x, y), control1: map(c1x, c1y), control2: map(c2x, c2y))
                cursor = CGPoint(x: x, y: y)
            }
        }
        return path
    }

    /// A rounded rectangle with the "continuous" (smooth) corner of Apple's design system, which the
    /// icons were first drawn with. CoreGraphics only has the circular corner. Each corner is three
    /// cubics; the numbers are multiples of the radius, measured from the corner point.
    /// Every icon's radius is small enough that neighbouring corners never meet.
    private static func addContinuousRoundedRect(to path: CGMutablePath, rect: CGRect, radius: CGFloat) {
        /// (along the incoming edge, along the outgoing edge)
        let corner: [(CGFloat, CGFloat)] = [
            (1.08849, 0), (0.868407, 0), (0.631494, 0.0749114),
            (0.372824, 0.16906), (0.16906, 0.372824), (0.0749114, 0.631494),
            (0, 0.868407), (0, 1.08849), (0, 1.5286649),
        ]
        let reach: CGFloat = 1.5286649 * radius
        // Clockwise on screen, starting half way down the right edge.
        let corners: [(point: CGPoint, incoming: CGVector, outgoing: CGVector)] = [
            (CGPoint(x: rect.maxX, y: rect.maxY), CGVector(dx: 0, dy: -1), CGVector(dx: -1, dy: 0)),
            (CGPoint(x: rect.minX, y: rect.maxY), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: -1)),
            (CGPoint(x: rect.minX, y: rect.minY), CGVector(dx: 0, dy: 1), CGVector(dx: 1, dy: 0)),
            (CGPoint(x: rect.maxX, y: rect.minY), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: 1)),
        ]
        path.move(to: CGPoint(x: rect.maxX, y: rect.midY))
        for (point, incoming, outgoing) in corners {
            /// `back` steps from the corner towards where the curve starts, `ahead` towards where it ends.
            func at(_ back: CGFloat, _ ahead: CGFloat) -> CGPoint {
                CGPoint(
                    x: point.x + (incoming.dx * back + outgoing.dx * ahead) * radius,
                    y: point.y + (incoming.dy * back + outgoing.dy * ahead) * radius
                )
            }
            path.addLine(to: CGPoint(x: point.x + incoming.dx * reach, y: point.y + incoming.dy * reach))
            for first in stride(from: 0, to: corner.count, by: 3) {
                path.addCurve(
                    to: at(corner[first + 2].0, corner[first + 2].1),
                    control1: at(corner[first].0, corner[first].1),
                    control2: at(corner[first + 1].0, corner[first + 1].1)
                )
            }
        }
        path.closeSubpath()
    }
}

/// One step of an icon path in the 24-unit view box.
private enum IconOp {
    case move(CGFloat, CGFloat)
    case line(CGFloat, CGFloat)
    case close
    case rounded(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)
    case ellipse(CGFloat, CGFloat, CGFloat, CGFloat)
    case circle(CGFloat, CGFloat, CGFloat)
    /// SVG arc. `relative` is the lowercase command (deltas from the current point).
    case arc(rx: CGFloat, ry: CGFloat, large: Bool, sweep: Bool, x: CGFloat, y: CGFloat, relative: Bool)
    /// Absolute cubic Bezier curve in the 24-unit view box.
    case curve(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)
}

private enum IconArc {
    /// Endpoint-to-centre conversion from the SVG spec, sampled in the same y-down space as the icon.
    static func samples(
        from start: CGPoint,
        to end: CGPoint,
        rx rx0: CGFloat,
        ry ry0: CGFloat,
        large: Bool,
        sweep: Bool,
        steps: Int = 10
    ) -> [CGPoint] {
        var rx = abs(rx0)
        var ry = abs(ry0)
        if rx < 1e-5 || ry < 1e-5 || hypot(end.x - start.x, end.y - start.y) < 1e-5 {
            return [end]
        }
        let dx = (start.x - end.x) / 2
        let dy = (start.y - end.y) / 2
        let lambda = (dx * dx) / (rx * rx) + (dy * dy) / (ry * ry)
        if lambda > 1 {
            let grow = sqrt(lambda)
            rx *= grow
            ry *= grow
        }
        let sign: CGFloat = large == sweep ? -1 : 1
        let numer = max(0, rx * rx * ry * ry - rx * rx * dy * dy - ry * ry * dx * dx)
        let denom = max(1e-8, rx * rx * dy * dy + ry * ry * dx * dx)
        let coef = sign * sqrt(numer / denom)
        let cxp = coef * (rx * dy / ry)
        let cyp = coef * (-ry * dx / rx)
        let cx = cxp + (start.x + end.x) / 2
        let cy = cyp + (start.y + end.y) / 2
        let theta1 = angle(1, 0, dx - cxp, dy - cyp)
        var delta = angle(dx - cxp, dy - cyp, -dx - cxp, -dy - cyp)
        if !sweep, delta > 0 { delta -= 2 * .pi }
        if sweep, delta < 0 { delta += 2 * .pi }
        var points: [CGPoint] = []
        for step in 1...steps {
            let theta = theta1 + delta * CGFloat(step) / CGFloat(steps)
            points.append(CGPoint(x: cx + rx * cos(theta), y: cy + ry * sin(theta)))
        }
        return points
    }

    private static func angle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
        atan2(ux * vy - uy * vx, ux * vx + uy * vy)
    }
}

private let menuIcon: [IconOp] = [.move(4, 7), .line(20, 7), .move(4, 12), .line(20, 12), .move(4, 17), .line(20, 17)]
private let library: [IconOp] = [
    .rounded(4, 4, 7, 7, 1.5), .rounded(13, 4, 7, 7, 1.5),
    .rounded(4, 13, 7, 7, 1.5), .rounded(13, 13, 7, 7, 1.5),
]
private let pagesIcon: [IconOp] = [
    .rounded(3.5, 4, 17, 16, 2),
    .move(9, 4), .line(9, 20),
    .move(5.5, 8), .line(7, 8),
    .move(5.5, 11.5), .line(7, 11.5),
    .move(5.5, 15), .line(7, 15),
]
private let penIcon: [IconOp] = [
    .move(4.5, 19.5), .line(8.6, 18.45), .line(19, 8.05), .line(15.95, 5), .line(5.55, 15.4), .line(4.5, 19.5), .close,
    .move(13.7, 7.25), .line(16.75, 10.3),
]
private let highlighterIcon: [IconOp] = [
    .move(4, 19), .line(11, 19),
    .move(8.2, 15.5), .line(16.5, 7.2),
    .arc(rx: 1.6, ry: 1.6, large: false, sweep: true, x: 2.3, y: 0, relative: true),
    .line(19.3, 7.7),
    .arc(rx: 1.6, ry: 1.6, large: false, sweep: true, x: 0, y: 2.3, relative: true),
    .line(11, 18.3), .line(8.2, 18.3), .line(8.2, 15.5), .close,
]
private let eraserIcon: [IconOp] = [
    .move(14.5, 5.5), .line(18.5, 9.5),
    .arc(rx: 2, ry: 2, large: false, sweep: true, x: 0, y: 2.8, relative: true),
    .line(13, 18), .line(7.5, 18), .line(4.7, 15.2),
    .arc(rx: 2, ry: 2, large: false, sweep: true, x: 0, y: -2.8, relative: true),
    .line(11.7, 5.4),
    .arc(rx: 2, ry: 2, large: false, sweep: true, x: 2.8, y: 0, relative: true),
    .close,
    .move(9, 13.5), .line(13.5, 18),
    .move(7.5, 18), .line(18.5, 18),
]
private let textIcon: [IconOp] = [.move(5, 6), .line(19, 6), .move(12, 6), .line(12, 19)]
/// A dashed rectangle drawn dash by dash (four corners, four sides), so the gaps stay open at 22 pt.
private let marqueeIcon: [IconOp] = [
    .move(3.5, 7.5), .line(3.5, 6),
    .arc(rx: 1.5, ry: 1.5, large: false, sweep: true, x: 5, y: 4.5, relative: false),
    .line(6.5, 4.5),
    .move(10.5, 4.5), .line(13.5, 4.5),
    .move(17.5, 4.5), .line(19, 4.5),
    .arc(rx: 1.5, ry: 1.5, large: false, sweep: true, x: 20.5, y: 6, relative: false),
    .line(20.5, 7.5),
    .move(20.5, 11), .line(20.5, 13),
    .move(20.5, 16.5), .line(20.5, 18),
    .arc(rx: 1.5, ry: 1.5, large: false, sweep: true, x: 19, y: 19.5, relative: false),
    .line(17.5, 19.5),
    .move(13.5, 19.5), .line(10.5, 19.5),
    .move(6.5, 19.5), .line(5, 19.5),
    .arc(rx: 1.5, ry: 1.5, large: false, sweep: true, x: 3.5, y: 18, relative: false),
    .line(3.5, 16.5),
    .move(3.5, 13), .line(3.5, 11),
]
/// Rope lasso: open loop, knot and tail. The Lucide "lasso" shape (ISC), as in the Android app.
private let lassoIcon: [IconOp] = [
    .move(3.3, 14),
    .arc(rx: 6.8, ry: 6.8, large: false, sweep: true, x: 2, y: 10, relative: false),
    .curve(2, 5.6, 6.5, 2, 12, 2),
    .curve(17.5, 2, 22, 5.6, 22, 10),
    .curve(22, 14.4, 17.5, 18, 12, 18),
    .arc(rx: 12, ry: 12, large: false, sweep: true, x: -5, y: -1, relative: true),
    .circle(5, 16, 2),
    .move(7, 22),
    .arc(rx: 5, ry: 5, large: false, sweep: true, x: -2, y: -4, relative: true),
]
private let arrow: [IconOp] = [.move(5, 19), .line(19, 5), .move(11, 5), .line(19, 5), .line(19, 13)]
private let undoIcon: [IconOp] = [
    .move(8, 8), .line(4.5, 8), .line(4.5, 4.5),
    .move(5, 8.2), .arc(rx: 7.5, ry: 7.5, large: true, sweep: true, x: -1, y: 4.3, relative: true),
]
private let redoIcon: [IconOp] = [
    .move(16, 8), .line(19.5, 8), .line(19.5, 4.5),
    .move(19, 8.2), .arc(rx: 7.5, ry: 7.5, large: true, sweep: false, x: 1, y: 4.3, relative: true),
]
private let rulerIcon: [IconOp] = [
    .move(3.5, 15.5), .line(15.5, 3.5), .line(20.5, 8.5), .line(8.5, 20.5), .close,
    .move(7, 12), .line(8.6, 13.6),
    .move(9.5, 9.5), .line(11.7, 11.7),
    .move(12, 7), .line(13.6, 8.6),
    .move(14.5, 4.5), .line(16.7, 6.7),
]
/// Matches `LaserIcon` in `xournal-web/src/ui/icons.tsx`:
/// `<circle cx="17" cy="7" r="2.5" /><path d="M4 20c3-6 7-9 11-11" />`
private let laserIcon: [IconOp] = [
    .circle(17, 7, 2.5),
    .move(4, 20),
    .curve(7, 14, 11, 11, 15, 9),
]
private let moreIcon: [IconOp] = [
    .circle(6, 12, 1.0),
    .circle(12, 12, 1.0),
    .circle(18, 12, 1.0),
]
private let hideIcon: [IconOp] = [.move(6, 10), .line(12, 15), .line(18, 10)]
private let showIcon: [IconOp] = [.move(6, 14), .line(12, 9), .line(18, 14)]
private let shareIcon: [IconOp] = [
    .move(12, 3.5), .line(12, 14.5),
    .move(8, 7.5), .line(12, 3.5), .line(16, 7.5),
    .move(8, 10.5), .line(6.5, 10.5),
    .arc(rx: 1.5, ry: 1.5, large: false, sweep: false, x: 5, y: 12, relative: false),
    .line(5, 19),
    .arc(rx: 1.5, ry: 1.5, large: false, sweep: false, x: 6.5, y: 20.5, relative: false),
    .line(17.5, 20.5),
    .arc(rx: 1.5, ry: 1.5, large: false, sweep: false, x: 19, y: 19, relative: false),
    .line(19, 12),
    .arc(rx: 1.5, ry: 1.5, large: false, sweep: false, x: 17.5, y: 10.5, relative: false),
    .line(16, 10.5),
]
private let fitContentIcon: [IconOp] = [
    .move(4.5, 9), .line(4.5, 4.5), .line(9, 4.5),
    .move(15, 4.5), .line(19.5, 4.5), .line(19.5, 9),
    .move(19.5, 15), .line(19.5, 19.5), .line(15, 19.5),
    .move(9, 19.5), .line(4.5, 19.5), .line(4.5, 15),
    .rounded(9, 9, 6, 6, 1.2),
]

private let ribbonIcon: [IconOp] = [
    .move(6.5, 5.2), .curve(6.5, 4.3, 7.3, 3.5, 8.2, 3.5), .line(15.8, 3.5),
    .curve(16.7, 3.5, 17.5, 4.3, 17.5, 5.2), .line(17.5, 20.5), .line(12, 16.5), .line(6.5, 20.5), .close,
]

private let starOps: [IconOp] = [
    .move(12, 3.4), .line(14.35, 8.45), .line(19.9, 9.15), .line(15.8, 12.95), .line(16.9, 18.45),
    .line(12, 15.9), .line(7.1, 18.45), .line(8.2, 12.95), .line(4.1, 9.15), .line(9.65, 8.45), .close,
]

private let cloudOps: [IconOp] = [
    .move(7, 18.5),
    .arc(rx: 4, ry: 4, large: false, sweep: true, x: 7.4, y: 10.6, relative: false),
    .arc(rx: 5.5, ry: 5.5, large: false, sweep: true, x: 17.6, y: 10.2, relative: false),
    .arc(rx: 4.2, ry: 4.2, large: false, sweep: true, x: 17, y: 18.5, relative: false),
    .close,
]
