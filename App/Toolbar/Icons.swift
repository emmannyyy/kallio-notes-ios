import KallioEditor
import UIKit
import XoppCore

/// The editor's glyphs as template images, drawn at 22 pt from the shared `KallioIcon` paths.
enum ToolbarIcon {
    static let documents = glyph(.documents)
    static let pages = glyph(.pages)
    static let file = glyph(.menu)
    static let pen = glyph(.pen)
    static let highlighter = glyph(.highlighter)
    static let eraser = glyph(.eraser)
    static let shapes = glyph(.shapes)
    static let text = glyph(.text)
    /// Select is the rope lasso on every app (UI_SPEC §4); also the freeform choice in its options.
    static let select = glyph(.lasso)
    /// The rectangle choice in the Select options: a dashed marquee.
    static let selectRect = glyph(.marquee)
    static let ruler = glyph(.ruler)
    static let laser = glyph(.laser)
    static let more = glyph(.moreTools)
    static let undo = glyph(.undo)
    static let redo = glyph(.redo)
    static let hide = glyph(.hideBar)
    static let show = glyph(.showBar)
    static let share = glyph(.share)
    static let fitContent = glyph(.fitContent)
    static let search = glyph(.find)
    static let resultList = glyph(.resultList)
    /// Sigma, for LaTeX formulas.
    static let latex = glyph(.latex)
    static let check = glyph(.check)
    static let close = glyph(.close)
    /// SHP-12: three vertex dots on a polyline.
    static let editPoints = glyph(.editPoints)
    /// PDF-10: the bookmark ribbon, outlined and filled.
    static let bookmark = glyph(.bookmark)
    static let bookmarkFilled = glyph(.bookmarkFilled)
    /// PDF-09: a table of contents (empty state of the Contents tab).
    static let contents = glyph(.contents)
    static let chevronUp = glyph(.chevronUp)
    static let chevronRight = glyph(.chevronRight)
    static let chevronDown = glyph(.chevronDown)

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

    private static func glyph(_ icon: KallioIcon) -> UIImage {
        icon.image(size: 22)
    }
}

extension KallioIcon {
    /// A tintable template image, `size` points square.
    func image(size: CGFloat = 20) -> UIImage {
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { _ in
            let path = UIBezierPath(cgPath: path(in: bounds))
            path.lineWidth = KallioIcon.lineWidth(forSide: size)
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            UIColor.black.setStroke()
            UIColor.black.setFill()
            let fill = fillPath(in: bounds).map { UIBezierPath(cgPath: $0) }
            // The vertex dots sit on top of their line; a filled glyph is filled under its outline.
            if self != .editPoints { fill?.fill() }
            path.stroke()
            if self == .editPoints { fill?.fill() }
        }
        return image.withRenderingMode(.alwaysTemplate)
    }
}

enum BarChrome {
    static let bar = adaptive(KallioPalette.bar)
    static let ink = adaptive(KallioPalette.ink)
    static let muted = adaptive(KallioPalette.muted)
    static let chip = adaptive(KallioPalette.button)
    static let pop = adaptive(KallioPalette.pop)
    static let line = adaptive(KallioPalette.line)
    static let accent = adaptive(KallioPalette.accent)
    static let onAccent = uiColor(KallioPalette.onAccent.light)
    /// Desk behind the pages (the paper itself stays white), UI_SPEC §3 `canvas-desk`.
    static let desk = adaptive(KallioPalette.canvasDesk)
    static let ring = adaptive(KallioPalette.ring)
    // differs from UI_SPEC: a translucent wash, not the solid `btn-hover` token.
    static let pressed = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.16)
            : UIColor(red: 20 / 255, green: 24 / 255, blue: 40 / 255, alpha: 0.08)
    }
    static let shadow = UIColor(red: 20 / 255, green: 24 / 255, blue: 40 / 255, alpha: 0.16)

    static func uiColor(_ color: Rgba) -> UIColor {
        UIColor(red: CGFloat(color.r) / 255, green: CGFloat(color.g) / 255, blue: CGFloat(color.b) / 255, alpha: 1)
    }

    private static func adaptive(_ token: KallioColor) -> UIColor {
        UIColor { traits in uiColor(token.rgba(dark: traits.userInterfaceStyle == .dark)) }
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
