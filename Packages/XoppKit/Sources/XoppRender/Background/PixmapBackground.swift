import CoreGraphics
import Foundation
import XoppCore

/// A pixmap page stretches the image to the page. A missing file stays the paper colour
/// the caller already painted (white, for a page that has no solid colour).
/// The decoded bitmap is cached by filename.
enum PixmapBackground {
    static func draw(
        filename: String?,
        domain: String?,
        assets: PdfAssetBag,
        cache: ImageCache,
        width: Double,
        height: Double,
        in context: CGContext
    ) {
        guard let filename, !filename.isEmpty,
              let data = PdfLookup.lookup(assets, filename: filename, domain: domain),
              let image = cache.fileImage(named: filename, data: data) else { return }
        context.saveGState()
        context.interpolationQuality = .high
        ImagePainter.draw(
            image,
            in: CGRect(x: 0, y: 0, width: width, height: height),
            context: context
        )
        context.restoreGState()
    }
}
