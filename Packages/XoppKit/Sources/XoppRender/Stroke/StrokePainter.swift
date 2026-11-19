import CoreGraphics
import XoppCore

/// One stroke painter for wet ink, tiles, thumbnails and export.
/// The context is y-down (see `BitmapContext`). Highlighter ink is multiply at alpha 0.47,
/// unless the stroke is filled, in which case the fill goes through an off-screen mask.
public enum StrokePainter {
    public static let highlighterAlpha = 0.47

    public static func draw(_ stroke: Stroke, in context: CGContext) {
        draw(
            in: context,
            tool: stroke.tool,
            color: stroke.color,
            width: stroke.width,
            points: stroke.points,
            fill: stroke.fill,
            cap: stroke.cap,
            dashes: stroke.dashes
        )
    }

    /// `range` limits the draw to those indexes. The point storage is only read.
    public static func draw(
        in context: CGContext,
        tool: String,
        color: Rgba,
        width: Double,
        points: [StrokePoint],
        range: Range<Int>? = nil,
        fill: Int = -1,
        cap: CapStyle = .round,
        dashes: [Double] = []
    ) {
        let span = StrokePointSpan(points, range: range)
        if span.count < 2 { return }
        let highlighter = tool == "highlighter"
        let rgb = opaque(color)
        context.saveGState()
        context.setLineJoin(.round)
        context.setLineCap(cgCap(cap))
        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)

        if !highlighter && fill != -1 {
            context.beginPath()
            trace(context, span)
            setFill(context, rgb, alpha: CGFloat(fill) / 255)
            context.fillPath()
        }

        if highlighter {
            let alpha = fill != -1 ? Double(fill) / 255 : highlighterAlpha
            let paint = { (target: CGContext) in
                setStroke(target, rgb, alpha: 1)
                setFill(target, rgb, alpha: 1)
                target.setLineWidth(CGFloat(width))
                target.setLineCap(cgCap(cap))
                target.setLineJoin(.round)
                setDash(target, dashes)
                target.beginPath()
                trace(target, span)
                if fill != -1 { target.fillPath() }
                let first = span[0]
                let last = span[span.count - 1]
                let zero = span.count == 2 && first.x == last.x && first.y == last.y
                if zero && cap == .round {
                    target.beginPath()
                    target.addArc(
                        center: CGPoint(x: first.x, y: first.y),
                        radius: CGFloat(width / 2),
                        startAngle: 0,
                        endAngle: CGFloat(tau),
                        clockwise: false
                    )
                    target.fillPath()
                } else if !(zero && cap == .round) {
                    if fill != -1 { target.beginPath(); trace(target, span) }
                    target.strokePath()
                }
            }
            if fill != -1 {
                blitColoredMask(context, alpha: alpha, paint: paint)
            } else {
                context.setBlendMode(.multiply)
                context.setAlpha(CGFloat(alpha))
                setStroke(context, rgb, alpha: 1)
                setFill(context, rgb, alpha: 1)
                drawNoPressure(context, width: width, cap: cap, dashes: dashes, span: span)
            }
        } else if spanHasPressure(span) {
            setFill(context, rgb, alpha: 1)
            drawPressure(context, dashes: dashes, span: span)
        } else {
            setStroke(context, rgb, alpha: 1)
            setFill(context, rgb, alpha: 1)
            drawNoPressure(context, width: width, cap: cap, dashes: dashes, span: span)
        }
        context.restoreGState()
    }
}

private let tau = Double.pi * 2

private func cgCap(_ cap: CapStyle) -> CGLineCap {
    switch cap {
    case .round: return .round
    case .butt: return .butt
    case .square: return .square
    }
}

private func setStroke(_ ctx: CGContext, _ color: Rgba, alpha: CGFloat) {
    ctx.setStrokeColor(red: CGFloat(color.r) / 255, green: CGFloat(color.g) / 255, blue: CGFloat(color.b) / 255, alpha: alpha)
}

private func setFill(_ ctx: CGContext, _ color: Rgba, alpha: CGFloat) {
    ctx.setFillColor(red: CGFloat(color.r) / 255, green: CGFloat(color.g) / 255, blue: CGFloat(color.b) / 255, alpha: alpha)
}

private func setDash(_ ctx: CGContext, _ dashes: [Double]) {
    ctx.setLineDash(phase: 0, lengths: dashes.map { CGFloat($0) })
}

private func trace(_ ctx: CGContext, _ span: StrokePointSpan) {
    let first = span[0]
    ctx.move(to: CGPoint(x: first.x, y: first.y))
    if span.count > 1 {
        for index in 1..<span.count {
            let point = span[index]
            ctx.addLine(to: CGPoint(x: point.x, y: point.y))
        }
    }
}

private func spanHasPressure(_ span: StrokePointSpan) -> Bool {
    for index in 0..<span.count where span[index].z != noPressure {
        return true
    }
    return false
}

/// Split on non-positive pressure the way `LoadHandler::fixNullPressureValues` does.
private func pressurePortions(_ span: StrokePointSpan) -> [[StrokePoint]] {
    var out: [[StrokePoint]] = []
    var index = 0
    while index < span.count {
        while index < span.count && !(span[index].z > 0) { index += 1 }
        if index >= span.count { break }
        let start = index
        index += 1
        while index < span.count && span[index].z > 0 { index += 1 }
        let end = min(span.count, index + 1)
        var portion: [StrokePoint] = []
        portion.reserveCapacity(end - start)
        for cursor in start..<end { portion.append(span[cursor]) }
        portion[portion.count - 1].z = noPressure
        if portion.count >= 2 { out.append(portion) }
        if index < span.count && !(span[index].z > 0) { index += 1 }
    }
    return out
}

private func drawNoPressure(
    _ ctx: CGContext,
    width: Double,
    cap: CapStyle,
    dashes: [Double],
    span: StrokePointSpan
) {
    let first = span[0]
    let last = span[span.count - 1]
    let zero = span.count == 2 && first.x == last.x && first.y == last.y
    ctx.setLineWidth(CGFloat(width))
    setDash(ctx, dashes)
    ctx.setLineCap(cgCap(cap))
    ctx.setLineJoin(.round)
    if zero && cap == .round {
        ctx.beginPath()
        ctx.addArc(
            center: CGPoint(x: first.x, y: first.y),
            radius: CGFloat(width / 2),
            startAngle: 0,
            endAngle: CGFloat(tau),
            clockwise: false
        )
        ctx.fillPath()
        return
    }
    ctx.beginPath()
    trace(ctx, span)
    ctx.strokePath()
}

private func drawPressure(_ ctx: CGContext, dashes: [Double], span: StrokePointSpan) {
    for portion in pressurePortions(span) where portion.count >= 2 {
        let first = portion[0]
        let last = portion[portion.count - 1]
        ctx.beginPath()
        if portion.count == 2 && first.x == last.x && first.y == last.y && first.z > 0 {
            ctx.addArc(
                center: CGPoint(x: first.x, y: first.y),
                radius: CGFloat(0.5 * first.z),
                startAngle: 0,
                endAngle: CGFloat(tau),
                clockwise: false
            )
        } else if !dashes.isEmpty {
            addDashedContour(ctx, portion, dashes)
        } else {
            addContour(ctx, portion)
        }
        ctx.fillPath()
    }
}

/// Filled highlighter: paint opaque into a mask, then multiply that image on at `alpha`.
private func blitColoredMask(_ ctx: CGContext, alpha: Double, paint: (CGContext) -> Void) {
    let width = ctx.width
    let height = ctx.height
    guard width > 0, height > 0, let space = ctx.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB) else { return }
    guard let off = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return }
    off.concatenate(ctx.ctm)
    off.setAllowsAntialiasing(true)
    off.setShouldAntialias(true)
    off.setLineJoin(.round)
    paint(off)
    guard let image = off.makeImage() else { return }
    ctx.saveGState()
    ctx.concatenate(ctx.ctm.inverted())
    ctx.setBlendMode(.multiply)
    ctx.setAlpha(CGFloat(alpha))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    ctx.restoreGState()
}
