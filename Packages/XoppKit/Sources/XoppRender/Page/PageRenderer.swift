import CoreGraphics
import Foundation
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

/// Draws one page region into a y-down bitmap: paper or PDF, then each visible
/// layer's elements in order. Hidden layers are already absent from the snapshot.
/// A PDF paint sits under the strokes. `nil` leaves a PDF page white.
public enum PageRenderer {
    public static func render(
        snapshot: PageSnapshot,
        region: CGRect,
        scale: Double,
        into bitmap: BitmapContext,
        cache: ImageCache,
        assets: PdfAssetBag,
        pdf: PdfPaint? = nil,
        paintBackground: Bool = true
    ) {
        guard scale > 0, region.width > 0, region.height > 0 else { return }
        bitmap.setPageTransform(
            scaleX: scale,
            scaleY: scale,
            originX: region.minX,
            originY: region.minY
        )
        let ctx = bitmap.context
        if paintBackground {
            drawBackground(snapshot, assets: assets, cache: cache, pdf: pdf, bitmap: bitmap, in: ctx)
        }
        for layer in snapshot.layers {
            for element in layer {
                switch element {
                case .stroke(let stroke):
                    guard StrokeCull.intersects(stroke, region: region, scale: scale) else { continue }
                    StrokePainter.draw(stroke, in: ctx)
                case .text(let box):
                    guard ElementFrames.intersects(ElementFrames.textBounds(box), region: region) else { continue }
                    TextPainter.draw(box, in: ctx)
                case .image(let box):
                    guard box.matrix != nil || box.legacy != nil else { continue }
                    let known = ElementFrames.pageBounds(box)
                    if let known, !ElementFrames.intersects(known, region: region) { continue }
                    let budget: Int
                    if let known {
                        budget = ElementFrames.pixelBudget(bounds: known, region: region, scale: scale)
                    } else {
                        budget = ImageDecoder.thumbnailMaxPixelSize
                    }
                    guard let decoded = cache.decoded(for: box, maxPixelSize: budget) else { continue }
                    guard ElementFrames.intersects(ElementFrames.imageBounds(box, decoded: decoded), region: region) else {
                        continue
                    }
                    ImagePainter.draw(box, decoded: decoded, in: ctx)
                case .unknown:
                    break
                }
            }
        }
    }
}

private func drawBackground(
    _ snapshot: PageSnapshot,
    assets: PdfAssetBag,
    cache: ImageCache,
    pdf: PdfPaint?,
    bitmap: BitmapContext,
    in ctx: CGContext
) {
    let width = snapshot.width
    let height = snapshot.height
    switch snapshot.background {
    case .solid(let color, let style, let config):
        PaperPainter.draw(width: width, height: height, color: color, style: style, config: config, in: ctx)
    case .pdf:
        fill(white, width: width, height: height, in: ctx)
        guard let pdf else { return }
        switch pdf.placement {
        case .page:
            ImagePainter.draw(pdf.image, in: CGRect(x: 0, y: 0, width: width, height: height), context: ctx)
        case .tile:
            ctx.saveGState()
            bitmap.resetToPixels()
            ImagePainter.draw(
                pdf.image,
                in: CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height),
                context: ctx
            )
            ctx.restoreGState()
        case .region(let rect):
            ImagePainter.draw(pdf.image, in: rect, context: ctx)
        }
    case .pixmap(let filename, let domain):
        fill(white, width: width, height: height, in: ctx)
        PixmapBackground.draw(
            filename: filename,
            domain: domain,
            assets: assets,
            cache: cache,
            width: width,
            height: height,
            in: ctx
        )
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
