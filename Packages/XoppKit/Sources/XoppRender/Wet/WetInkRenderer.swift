import CoreGraphics
import XoppCore

/// Draws one wet frame through `StrokePainter`.
///
/// `opaqueOverlay` matches the web overlay: the stroke is painted as opaque pen, and the
/// view supplies highlighter multiply. Otherwise the draft's own tool is used, so a frame
/// matches a committed draw of the same points.
public enum WetInkRenderer {
    public static func draw(
        _ frame: WetFrame,
        confirmed: [StrokePoint],
        tool: DrawingTool,
        color: Rgba,
        width: Double,
        view: InkView,
        into bitmap: BitmapContext,
        regionFill: Rgba?,
        opaqueOverlay: Bool
    ) {
        guard let region = frame.region, region.width > 0, region.height > 0 else { return }
        let ctx = bitmap.context
        ctx.saveGState()
        bitmap.resetToPixels()
        ctx.beginPath()
        ctx.addRect(region)
        ctx.clip()
        if let regionFill {
            ctx.setFillColor(
                red: CGFloat(regionFill.r) / 255,
                green: CGFloat(regionFill.g) / 255,
                blue: CGFloat(regionFill.b) / 255,
                alpha: CGFloat(regionFill.a) / 255
            )
            ctx.fill(region)
        } else {
            ctx.clear(region)
        }
        ctx.translateBy(x: CGFloat(-view.x * view.sx), y: CGFloat(-view.y * view.sy))
        ctx.scaleBy(x: CGFloat(view.sx), y: CGFloat(view.sy))

        let drawnTool = opaqueOverlay ? DrawingTool.pen.rawValue : tool.rawValue
        var drawnColor = color
        drawnColor.a = 255
        for run in frame.runs where run.count >= 2 {
            StrokePainter.draw(
                in: ctx,
                tool: drawnTool,
                color: drawnColor,
                width: width,
                points: confirmed,
                range: run,
                fill: -1,
                cap: .round,
                dashes: []
            )
        }
        if frame.tail.count >= 2 {
            StrokePainter.draw(
                in: ctx,
                tool: drawnTool,
                color: drawnColor,
                width: width,
                points: frame.tail,
                fill: -1,
                cap: .round,
                dashes: []
            )
        }
        ctx.restoreGState()
    }
}
