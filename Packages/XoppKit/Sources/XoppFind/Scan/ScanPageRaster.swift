import CoreGraphics
import Foundation
import XoppRender

/// One PDF page (the PDF only, no ink) in grayscale for recognition.
///
/// It is drawn by the app's own `PdfBackdropRenderer`, so crop box and rotation match what is on
/// screen. The raster's region is the page's displayed size (the rotated crop box) with the origin
/// at the top left: the space `PdfHits` uses. The app stretches it onto the model page.
public enum ScanPageRaster {
    /// Blocking: call off the main thread.
    public static func render(_ handle: PdfDocumentHandle, pageIndex: Int) -> InkRaster? {
        guard pageIndex >= 0, pageIndex < handle.pageCount else { return nil }
        let size = handle.pageSizes[pageIndex]
        let long = max(size.width, size.height)
        guard long.isFinite, size.width > 0, size.height > 0 else { return nil }
        guard let rendered = PdfBackdropRenderer.renderPage(
            handle,
            pageIndex: pageIndex,
            zoom: InkPageRaster.longSidePixels / long
        ) else { return nil }
        guard let context = CGContext(
            data: nil,
            width: rendered.pixelWidth,
            height: rendered.pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.draw(rendered.image, in: CGRect(x: 0, y: 0, width: rendered.pixelWidth, height: rendered.pixelHeight))
        guard let image = context.makeImage() else { return nil }
        // The renderer stretches the page over the whole bitmap.
        return InkRaster(image: image, region: CGRect(x: 0, y: 0, width: size.width, height: size.height))
    }
}
