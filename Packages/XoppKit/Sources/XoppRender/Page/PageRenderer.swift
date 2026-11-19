import CoreGraphics
import XoppCore

/// How far past the point box ink can reach. The box is the points only.
/// Square caps need the corner, which is half the width times √2 (1.42). Plus one pixel.
public enum StrokeCull {
    public static let squareCapFactor = 1.42

    public static func pad(for stroke: Stroke, scale: Double) -> Double {
        let half = max(0, stroke.bounds?.maxWidth ?? stroke.width) / 2
        let factor = stroke.cap == .square ? squareCapFactor : 1
        let pixel = scale > 0 ? 1 / scale : 1
        return half * factor + pixel
    }

    public static func intersects(_ stroke: Stroke, region: CGRect, scale: Double) -> Bool {
        guard let bounds = stroke.bounds else { return false }
        let extra = pad(for: stroke, scale: scale)
        let box = CGRect(
            x: bounds.minX - extra,
            y: bounds.minY - extra,
            width: (bounds.maxX - bounds.minX) + extra * 2,
            height: (bounds.maxY - bounds.minY) + extra * 2
        )
        return box.intersects(region)
    }
}

/// Draws one page region into a y-down bitmap. Plain and lined paper, then strokes.
/// The other paper styles, text, images and PDF backdrops arrive in later milestones;
/// until then a solid page is a fill plus ruling, and anything else is the paper colour.
public enum PageRenderer {
    public static func render(
        snapshot: PageSnapshot,
        region: CGRect,
        scale: Double,
        into bitmap: BitmapContext
    ) {
        guard scale > 0, region.width > 0, region.height > 0 else { return }
        bitmap.setPageTransform(
            scaleX: scale,
            scaleY: scale,
            originX: region.minX,
            originY: region.minY
        )
        let ctx = bitmap.context
        drawBackground(snapshot, in: ctx)
        for layer in snapshot.layers {
            for element in layer {
                guard case .stroke(let stroke) = element else { continue }
                guard StrokeCull.intersects(stroke, region: region, scale: scale) else { continue }
                StrokePainter.draw(stroke, in: ctx)
            }
        }
    }
}

private func drawBackground(_ snapshot: PageSnapshot, in ctx: CGContext) {
    let width = snapshot.width
    let height = snapshot.height
    switch snapshot.background {
    case .solid(let color, let style, _):
        fill(color, width: width, height: height, in: ctx)
        if style == "lined" {
            drawLined(width: width, height: height, paper: color, in: ctx)
        }
    case .pdf, .pixmap:
        fill(white, width: width, height: height, in: ctx)
    }
}

private func fill(_ color: Rgba, width: Double, height: Double, in ctx: CGContext) {
    ctx.setFillColor(
        red: CGFloat(color.r) / 255,
        green: CGFloat(color.g) / 255,
        blue: CGFloat(color.b) / 255,
        alpha: 1
    )
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
}

/// Xournal++ lined paper: ruled lines (`r1` 24, header 80, footer 60) and a margin at 72.
/// `M2d` replaces this with the full paper painter. Defaults only; `config` is ignored for now.
private func drawLined(width: Double, height: Double, paper: Rgba, in ctx: CGContext) {
    let lineWidth = 0.5
    let spacing = 24.0
    let header = 80.0
    let footer = 60.0
    let ruling = isLight(paper) ? dodgerBlue : darkSlate
    let marginColor = isLight(paper) ? deepPink : midnightBlue
    ctx.setLineCap(.butt)
    ctx.setLineWidth(CGFloat(lineWidth))
    ctx.beginPath()
    let lower = 0 - header - 0.5 * lineWidth
    let upper = height - header + 0.5 * lineWidth
    let limit = height - header - footer
    let first = Int(ceil(max(lower, 0) / spacing))
    let last = Int(floor(min(upper, limit) / spacing))
    if last >= first {
        for index in first...last {
            let y = header + Double(index) * spacing
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: width, y: y))
        }
    }
    setStroke(ruling, in: ctx)
    ctx.strokePath()

    var margin = 72.0
    if margin < 0 { margin += width }
    ctx.beginPath()
    ctx.move(to: CGPoint(x: margin, y: 0))
    ctx.addLine(to: CGPoint(x: margin, y: height))
    ctx.setLineWidth(CGFloat(lineWidth))
    ctx.setLineCap(.butt)
    setStroke(marginColor, in: ctx)
    ctx.strokePath()
}

private func setStroke(_ color: Rgba, in ctx: CGContext) {
    ctx.setStrokeColor(
        red: CGFloat(color.r) / 255,
        green: CGFloat(color.g) / 255,
        blue: CGFloat(color.b) / 255,
        alpha: 1
    )
}
