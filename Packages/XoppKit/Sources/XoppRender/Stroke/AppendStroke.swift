import CoreGraphics
import XoppCore

/// A new stroke can be drawn straight onto the page bitmap only when a full repaint would
/// draw it last: it is the last element of a visible layer, and no visible layer above it
/// has anything in it.
public func canAppendStroke(_ page: Page, layerIndex: Int, _ stroke: Stroke) -> Bool {
    guard layerIndex >= 0, layerIndex < page.layers.count else { return false }
    let layer = page.layers[layerIndex]
    guard layer.visible else { return false }
    guard let last = layer.elements.last, case .stroke(let existing) = last, existing === stroke else { return false }
    let next = layerIndex + 1
    if next < page.layers.count {
        for above in page.layers[next...] {
            if above.visible && !above.elements.isEmpty { return false }
        }
    }
    return true
}

/// Old tile image plus one stroke, in a new bitmap of the same pixel size.
/// `region` is the tile's page rect and `scale` is pixels per page point.
/// The context is y-down, matching `PageRenderer`.
public func appendStrokeImage(base: CGImage, stroke: Stroke, region: CGRect, scale: Double) -> CGImage? {
    guard scale > 0, base.width > 0, base.height > 0 else { return nil }
    guard let bitmap = BitmapContext(width: base.width, height: base.height) else { return nil }
    bitmap.context.saveGState()
    bitmap.context.concatenate(bitmap.context.ctm.inverted())
    bitmap.context.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
    bitmap.context.restoreGState()
    bitmap.setPageTransform(scaleX: scale, scaleY: scale, originX: region.minX, originY: region.minY)
    // Clip to the ink box so a long stroke does not rasterise the whole tile.
    // The pad is wider than the antialiased fringe, so the pixels match an unclipped draw.
    if let bounds = stroke.bounds {
        let extra = StrokeCull.pad(for: stroke, scale: scale) + (scale > 0 ? 4 / scale : 4)
        let box = CGRect(
            x: bounds.minX - extra,
            y: bounds.minY - extra,
            width: (bounds.maxX - bounds.minX) + extra * 2,
            height: (bounds.maxY - bounds.minY) + extra * 2
        )
        bitmap.context.saveGState()
        bitmap.context.clip(to: box)
        StrokePainter.draw(stroke, in: bitmap.context)
        bitmap.context.restoreGState()
    } else {
        StrokePainter.draw(stroke, in: bitmap.context)
    }
    return bitmap.makeImage()
}
