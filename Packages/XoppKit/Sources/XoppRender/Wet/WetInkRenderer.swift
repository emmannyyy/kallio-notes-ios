import CoreGraphics
import XoppCore

/// Draws one wet frame through `StrokePainter`.
///
/// `opaqueOverlay` matches the web overlay: the stroke is painted as opaque pen, and the
/// view supplies highlighter multiply. Otherwise the draft's own tool is used, so a frame
/// matches a committed draw of the same points.
public enum WetInkRenderer {
    /// Bitmap helper. Puts the context back into y-down pixels, then draws.
    /// The caller's transform is restored.
    public static func draw(
        _ frame: WetFrame,
        confirmed: [StrokePoint],
        tool: DrawingTool,
        color: Rgba,
        width: Double,
        dashes: [Double] = [],
        view: InkView,
        into bitmap: BitmapContext,
        regionFill: Rgba?,
        opaqueOverlay: Bool
    ) {
        let ctx = bitmap.context
        ctx.saveGState()
        bitmap.resetToPixels()
        draw(
            frame,
            confirmed: confirmed,
            tool: tool,
            color: color,
            width: width,
            dashes: dashes,
            view: view,
            into: ctx,
            regionFill: regionFill,
            opaqueOverlay: opaqueOverlay
        )
        ctx.restoreGState()
    }

    /// `context` is already y-down pixels (a tile, a PDF page, or a bitmap after `resetToPixels`).
    public static func draw(
        _ frame: WetFrame,
        confirmed: [StrokePoint],
        tool: DrawingTool,
        color: Rgba,
        width: Double,
        dashes: [Double] = [],
        view: InkView,
        into context: CGContext,
        regionFill: Rgba?,
        opaqueOverlay: Bool
    ) {
        guard let region = frame.region, region.width > 0, region.height > 0 else { return }
        context.saveGState()
        context.beginPath()
        context.addRect(region)
        context.clip()
        if let regionFill {
            context.setFillColor(
                red: CGFloat(regionFill.r) / 255,
                green: CGFloat(regionFill.g) / 255,
                blue: CGFloat(regionFill.b) / 255,
                alpha: CGFloat(regionFill.a) / 255
            )
            context.fill(region)
        } else {
            context.clear(region)
        }
        context.translateBy(x: CGFloat(-view.x * view.sx), y: CGFloat(-view.y * view.sy))
        context.scaleBy(x: CGFloat(view.sx), y: CGFloat(view.sy))

        let drawnTool = opaqueOverlay ? DrawingTool.pen.rawValue : tool.rawValue
        var drawnColor = color
        drawnColor.a = 255
        for (index, run) in frame.runs.enumerated() where run.count >= 2 {
            let phase = index < frame.runDashPhases.count ? frame.runDashPhases[index] : 0
            StrokePainter.draw(
                in: context,
                tool: drawnTool,
                color: drawnColor,
                width: width,
                points: confirmed,
                range: run,
                fill: -1,
                cap: .round,
                dashes: dashes,
                dashPhase: phase
            )
        }
        if frame.tail.count >= 2 {
            StrokePainter.draw(
                in: context,
                tool: drawnTool,
                color: drawnColor,
                width: width,
                points: frame.tail,
                fill: -1,
                cap: .round,
                dashes: dashes,
                dashPhase: frame.tailDashPhase
            )
        }
        context.restoreGState()
    }
}
