import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XoppCore

/// One page as a PNG at a chosen width. Height follows the page. Used for library covers.
public enum Thumbnailer {
    /// Cover with the page's PDF under the ink, the same way the page sidebar paints it.
    /// A nil handle, a non-PDF page or a page index past the PDF's end draws the page without it.
    public static func png(
        snapshot: PageSnapshot,
        width: Int,
        cache: ImageCache,
        assets: PdfAssetBag,
        pdfDocument: PdfDocumentHandle?
    ) -> Data? {
        guard width > 0, snapshot.width > 0 else { return nil }
        let paint = pdfDocument.flatMap {
            pdfPaint(snapshot: snapshot, handle: $0, scale: Double(width) / snapshot.width)
        }
        return png(snapshot: snapshot, width: width, cache: cache, assets: assets, pdf: paint)
    }

    /// Whole-page backdrop for a thumbnail, under the bitmap cap. Stretched over the model page.
    public static func pdfPaint(snapshot: PageSnapshot, handle: PdfDocumentHandle, scale: Double) -> PdfPaint? {
        guard case .pdf(let pageIndex, _, _) = snapshot.background else { return nil }
        guard pageIndex >= 0, pageIndex < handle.pageCount else { return nil }
        let size = handle.pageSizes[pageIndex]
        let capped = PdfBackdropRenderer.capBitmapScale(scale, widthPts: size.width, heightPts: size.height)
        guard let rendered = PdfBackdropRenderer.renderPage(handle, pageIndex: pageIndex, zoom: capped) else {
            return nil
        }
        return PdfPaint(image: rendered.image, placement: .page)
    }

    public static func png(
        snapshot: PageSnapshot,
        width: Int,
        cache: ImageCache,
        assets: PdfAssetBag,
        pdf: PdfPaint? = nil
    ) -> Data? {
        guard width > 0, snapshot.width > 0, snapshot.height > 0 else { return nil }
        let height = max(1, Int((Double(width) * snapshot.height / snapshot.width).rounded()))
        guard let bitmap = BitmapContext(width: width, height: height) else { return nil }
        PageRenderer.render(
            snapshot: snapshot,
            region: CGRect(x: 0, y: 0, width: snapshot.width, height: snapshot.height),
            scale: Double(width) / snapshot.width,
            into: bitmap,
            cache: cache,
            assets: assets,
            pdf: pdf
        )
        guard let image = bitmap.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
