import SwiftUI
import UIKit
import XoppCore

/// The web toolbar SVGs (`ui/icons.tsx`): a 24-unit box, stroke 1.8, round caps, drawn at 22 pt.
enum ToolbarIcon {
    static let documents = glyph(library)
    static let pages = glyph(pagesIcon)
    static let file = glyph(menu)
    static let pen = glyph(penIcon)
    static let highlighter = glyph(highlighterIcon)
    static let eraser = glyph(eraserIcon)
    static let shapes = glyph(arrow)
    static let text = glyph(textIcon)
    /// Select is the rope lasso on every app (UI_SPEC §4); also the freeform choice in its options.
    static let select = glyph(lassoIcon)
    /// The rectangle choice in the Select options: a dashed marquee.
    static let selectRect = glyph(marqueeIcon)
    static let ruler = glyph(rulerIcon)
    static let laser = glyph(laserIcon)
    static let more = glyph(moreIcon)
    static let undo = glyph(undoIcon)
    static let redo = glyph(redoIcon)
    static let hide = glyph(hideIcon)
    static let show = glyph(showIcon)
    static let share = glyph(shareIcon)
    static let fitContent = glyph(fitContentIcon)
    /// Find: a magnifier (circle r 6.5 at 10.5, handle to 20, 20).
    static let search = glyph([.circle(10.5, 10.5, 6.5), .move(15.2, 15.2), .line(20, 20)])
    /// Find results: a list with bullets.
    static let resultList = glyph([
        .move(9, 6.5), .line(20, 6.5), .move(9, 12), .line(20, 12), .move(9, 17.5), .line(20, 17.5),
        .move(4.5, 6.5), .line(4.6, 6.5), .move(4.5, 12), .line(4.6, 12), .move(4.5, 17.5), .line(4.6, 17.5),
    ])
    /// Sigma, for LaTeX formulas.
    static let latex = glyph([.move(17, 5.5), .line(7, 5.5), .line(12.5, 12), .line(7, 18.5), .line(17, 18.5)])
    static let check = glyph([.move(5, 12.5), .line(10, 17.5), .line(19, 7)])
    static let close = glyph([.move(7, 7), .line(17, 17), .move(17, 7), .line(7, 17)])
    /// Web `ReadIcon`: an open book.
    static let read = glyph([
        .move(12, 6.5), .curve(10, 5, 7, 4.5, 3.5, 5), .line(3.5, 18), .curve(7, 17.5, 10, 18, 12, 19.5),
        .curve(14, 18, 17, 17.5, 20.5, 18), .line(20.5, 5), .curve(17, 4.5, 14, 5, 12, 6.5), .close,
        .move(12, 6.5), .line(12, 19.5),
    ])
    /// Web `EditPointsIcon` (SHP-12): three vertex dots on a polyline, Kallio stroke-1.8 style.
    static let editPoints: UIImage = {
        let bounds = CGRect(x: 0, y: 0, width: 22, height: 22)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { _ in
            stroke(IconShape(ops: [.move(5, 17.5), .line(12, 7.5), .line(19, 15.5)]), in: bounds)
            UIColor.black.setFill()
            let scale = bounds.width / 24
            for (x, y) in [(5.0, 17.5), (12.0, 7.5), (19.0, 15.5)] {
                let r = 2.1 * scale
                UIBezierPath(ovalIn: CGRect(x: x * scale - r, y: y * scale - r, width: r * 2, height: r * 2)).fill()
            }
        }
        return image.withRenderingMode(.alwaysTemplate)
    }()
    /// PDF-10: the bookmark ribbon, outlined and filled.
    static let bookmark = glyph(ribbonIcon)
    static let bookmarkFilled = filledGlyph(ribbonIcon)
    /// PDF-09: a table of contents (empty state of the Contents tab).
    static let contents = glyph([
        .move(9, 6.5), .line(19.5, 6.5), .move(9, 12), .line(19.5, 12), .move(9, 17.5), .line(19.5, 17.5),
        .circle(5, 6.5, 0.6), .circle(5, 12, 0.6), .circle(5, 17.5, 0.6),
    ])
    private static let ribbonIcon: [IconOp] = [
        .move(6.5, 5.2), .curve(6.5, 4.3, 7.3, 3.5, 8.2, 3.5), .line(15.8, 3.5),
        .curve(16.7, 3.5, 17.5, 4.3, 17.5, 5.2), .line(17.5, 20.5), .line(12, 16.5), .line(6.5, 20.5), .close,
    ]

    private static func filledGlyph(_ ops: [IconOp]) -> UIImage {
        let bounds = CGRect(x: 0, y: 0, width: 22, height: 22)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { _ in
            UIColor.black.setFill()
            UIBezierPath(cgPath: IconShape(ops: ops).path(in: bounds).cgPath).fill()
            stroke(IconShape(ops: ops), in: bounds)
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    static let chevronUp = glyph([.move(6, 14.5), .line(12, 8.5), .line(18, 14.5)])
    static let chevronRight = glyph([.move(9.5, 6), .line(15.5, 12), .line(9.5, 18)])
    static let chevronDown = glyph([.move(6, 9.5), .line(12, 15.5), .line(18, 9.5)])

    static let styleSolid = strokeStyleGlyph(.solid)
    static let styleDot = strokeStyleGlyph(.dot)
    static let styleDash = strokeStyleGlyph(.dash)
    static let styleDashDot = strokeStyleGlyph(.dashdot)

    static func lineStyle(_ style: LineStyle) -> UIImage {
        switch style {
        case .solid: return styleSolid
        case .dot: return styleDot
        case .dash: return styleDash
        case .dashdot: return styleDashDot
        }
    }

    /// The line-style picker's preview (32×12 pt template), drawn like the web's `LinePreview`:
    /// a 3 pt round-capped line, dots that are dots.
    private static func strokeStyleGlyph(_ style: LineStyle) -> UIImage {
        let size = CGSize(width: 32, height: 12)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.setStrokeColor(UIColor.black.cgColor)
            cg.setLineWidth(3)
            cg.setLineCap(.round)
            switch style {
            case .solid: cg.setLineDash(phase: 0, lengths: [])
            case .dot: cg.setLineDash(phase: 0, lengths: [0, 6])
            case .dash: cg.setLineDash(phase: 0, lengths: [8, 5])
            case .dashdot: cg.setLineDash(phase: 0, lengths: [8, 5, 0, 5])
            }
            cg.move(to: CGPoint(x: 3, y: 6))
            cg.addLine(to: CGPoint(x: 29, y: 6))
            cg.strokePath()
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    private static func glyph(_ ops: [IconOp]) -> UIImage {
        let bounds = CGRect(x: 0, y: 0, width: 22, height: 22)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { _ in
            stroke(IconShape(ops: ops), in: bounds)
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    private static func stroke(_ shape: IconShape, in bounds: CGRect) {
        let path = UIBezierPath(cgPath: shape.path(in: bounds).cgPath)
        path.lineWidth = 1.8 * 22 / 24
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        UIColor.black.setStroke()
        path.stroke()
    }
}

/// One icon path in the 24-unit view box. The stroke is applied by the caller.
struct IconShape: Shape {
    var ops: [IconOp]

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        var path = Path()
        var cursor = CGPoint.zero
        func map(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * scale, y: rect.minY + y * scale)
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
                path.addRoundedRect(
                    in: CGRect(x: rect.minX + x * scale, y: rect.minY + y * scale, width: w * scale, height: h * scale),
                    cornerSize: CGSize(width: radius * scale, height: radius * scale)
                )
            case .ellipse(let cx, let cy, let rx, let ry):
                path.addEllipse(in: CGRect(
                    x: rect.minX + (cx - rx) * scale,
                    y: rect.minY + (cy - ry) * scale,
                    width: rx * 2 * scale,
                    height: ry * 2 * scale
                ))
            case .circle(let cx, let cy, let r):
                path.addEllipse(in: CGRect(
                    x: rect.minX + (cx - r) * scale,
                    y: rect.minY + (cy - r) * scale,
                    width: r * 2 * scale,
                    height: r * 2 * scale
                ))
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
}

enum IconOp {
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

enum IconArc {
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

private let menu: [IconOp] = [.move(4, 7), .line(20, 7), .move(4, 12), .line(20, 12), .move(4, 17), .line(20, 17)]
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

enum BarChrome {
    static let bar = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x1f / 255, green: 0x24 / 255, blue: 0x30 / 255, alpha: 1)
            : UIColor(red: 0xf7 / 255, green: 0xf8 / 255, blue: 0xfa / 255, alpha: 1)
    }
    static let ink = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0xf4 / 255, green: 0xf6 / 255, blue: 0xfb / 255, alpha: 1)
            : UIColor(red: 0x1b / 255, green: 0x1f / 255, blue: 0x2a / 255, alpha: 1)
    }
    static let muted = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0xc5 / 255, green: 0xca / 255, blue: 0xda / 255, alpha: 1)
            : UIColor(red: 0x4f / 255, green: 0x56 / 255, blue: 0x6a / 255, alpha: 1)
    }
    static let chip = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x2e / 255, green: 0x36 / 255, blue: 0x48 / 255, alpha: 1)
            : UIColor(red: 0xe8 / 255, green: 0xeb / 255, blue: 0xf1 / 255, alpha: 1)
    }
    static let pop = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x2a / 255, green: 0x31 / 255, blue: 0x42 / 255, alpha: 1)
            : .white
    }
    static let line = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x34 / 255, green: 0x3b / 255, blue: 0x4c / 255, alpha: 1)
            : UIColor(red: 0xdf / 255, green: 0xe3 / 255, blue: 0xea / 255, alpha: 1)
    }
    static let accent = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x3b / 255, green: 0x6b / 255, blue: 0xf0 / 255, alpha: 1)
            : UIColor(red: 0x2f / 255, green: 0x62 / 255, blue: 0xe6 / 255, alpha: 1)
    }
    static let onAccent = UIColor.white
    /// Desk behind the pages (the paper itself stays white), UI_SPEC §3 `canvas-desk`.
    static let desk = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x14 / 255, green: 0x18 / 255, blue: 0x21 / 255, alpha: 1)
            : UIColor(red: 0xd5 / 255, green: 0xd8 / 255, blue: 0xe0 / 255, alpha: 1)
    }
    static let ring = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? .white
            : UIColor(red: 0x1b / 255, green: 0x1f / 255, blue: 0x2a / 255, alpha: 1)
    }
    static let pressed = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.16)
            : UIColor(red: 20 / 255, green: 24 / 255, blue: 40 / 255, alpha: 0.08)
    }
    static let shadow = UIColor(red: 20 / 255, green: 24 / 255, blue: 40 / 255, alpha: 0.16)

    static func uiColor(_ color: Rgba) -> UIColor {
        UIColor(red: CGFloat(color.r) / 255, green: CGFloat(color.g) / 255, blue: CGFloat(color.b) / 255, alpha: 1)
    }

    static func chip(_ button: UIButton, on: Bool) {
        button.backgroundColor = on ? accent : chip
        button.tintColor = on ? onAccent : ink
        button.layer.cornerRadius = 8
        button.layer.cornerCurve = .continuous
    }
}

func formatPointSize(_ value: Double) -> String {
    var text = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    while text.contains("."), text.hasSuffix("0") || text.hasSuffix(".") {
        text.removeLast()
    }
    return text
}
