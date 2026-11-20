import CoreGraphics
import Foundation

/// A PDF backdrop the page painter can draw under the ink.
public struct PdfPaint: @unchecked Sendable {
    public enum Placement: Sendable {
        /// Stretch `image` over the whole model page.
        case page
        /// `image` is this tile's pixels. Draw it in pixel space.
        case tile
    }

    public var image: CGImage
    public var placement: Placement

    public init(image: CGImage, placement: Placement) {
        self.image = image
        self.placement = placement
    }
}

public struct PdfRenderedPage: @unchecked Sendable {
    public let image: CGImage
    public let widthPts: Double
    public let heightPts: Double
    public let scale: Double
    public let pixelWidth: Int
    public let pixelHeight: Int
}

/// Whole-page and deep-zoom region renders. Bitmaps stay under the web canvas cap.
public enum PdfBackdropRenderer {
    public static let maxSide = 4096
    public static let maxPixels = 8_000_000
    /// `render/detail.ts` `PDF_SIZE_TOLERANCE`. Past this, a region render would misalign.
    public static let sizeTolerance = 0.5

    public static func canvasIsDrawable(width: Int, height: Int) -> Bool {
        width >= 1 && height >= 1 && width <= maxSide && height <= maxSide && width * height <= maxPixels
    }

    /// Port of `capBitmapScale`. Shrinks until the rounded-up bitmap still fits.
    public static func capBitmapScale(_ scale: Double, widthPts: Double, heightPts: Double) -> Double {
        var s = scale.isFinite ? max(scale, 1e-4) : 1e-4
        let w = max(widthPts, 1)
        let h = max(heightPts, 1)
        let side = max(w, h) * s
        if side > Double(maxSide) {
            s *= Double(maxSide) / side
        }
        let pixels = w * s * h * s
        if pixels > Double(maxPixels) {
            s *= (Double(maxPixels) / pixels).squareRoot()
        }
        var guardIndex = 0
        while guardIndex < 64
            && !canvasIsDrawable(width: Int(ceil(w * s - 1e-6)), height: Int(ceil(h * s - 1e-6)))
            && s > 1e-4
        {
            s *= 0.9995
            guardIndex += 1
        }
        return s
    }

    public static func pdfMatchesPage(
        pdfWidth: Double,
        pdfHeight: Double,
        modelWidth: Double,
        modelHeight: Double
    ) -> Bool {
        abs(pdfWidth - modelWidth) <= sizeTolerance && abs(pdfHeight - modelHeight) <= sizeTolerance
    }

    /// Deep zoom past the pixel cap, and only when the PDF page matches the model page.
    /// A mismatch stretches the whole-page backdrop instead (`detail.ts` `pdfMatchesPage`).
    public static func usesRegionRender(
        zoom: Double,
        pdfWidth: Double,
        pdfHeight: Double,
        modelWidth: Double,
        modelHeight: Double
    ) -> Bool {
        guard pdfMatchesPage(
            pdfWidth: pdfWidth,
            pdfHeight: pdfHeight,
            modelWidth: modelWidth,
            modelHeight: modelHeight
        ) else { return false }
        let capped = capBitmapScale(zoom, widthPts: pdfWidth, heightPts: pdfHeight)
        return capped + 1e-6 < zoom
    }

    /// The whole page, capped so the bitmap stays drawable. `zoom` is pixels per point.
    public static func renderPage(_ handle: PdfDocumentHandle, pageIndex: Int, zoom: Double) -> PdfRenderedPage? {
        guard pageIndex >= 0, pageIndex < handle.pageCount else { return nil }
        let size = handle.pageSizes[pageIndex]
        let scale = capBitmapScale(max(zoom, 1e-6), widthPts: size.width, heightPts: size.height)
        let pixelWidth = max(1, Int(ceil(size.width * scale - 1e-6)))
        let pixelHeight = max(1, Int(ceil(size.height * scale - 1e-6)))
        guard canvasIsDrawable(width: pixelWidth, height: pixelHeight) else { return nil }
        let dest = CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight)
        guard let image = draw(handle, pageIndex: pageIndex, pixelWidth: pixelWidth, pixelHeight: pixelHeight, dest: dest) else {
            return nil
        }
        return PdfRenderedPage(
            image: image,
            widthPts: size.width,
            heightPts: size.height,
            scale: scale,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight
        )
    }

    /// `rect` is in displayed page points, origin at the top left, y down.
    /// The image is just that rectangle at `scale` pixels per point.
    public static func renderRegion(
        _ handle: PdfDocumentHandle,
        pageIndex: Int,
        scale: Double,
        rect: CGRect
    ) -> CGImage? {
        guard pageIndex >= 0, pageIndex < handle.pageCount else { return nil }
        guard scale > 0, rect.width > 0, rect.height > 0 else { return nil }
        let size = handle.pageSizes[pageIndex]
        let pixelWidth = max(1, Int((rect.width * scale).rounded()))
        let pixelHeight = max(1, Int((rect.height * scale).rounded()))
        guard canvasIsDrawable(width: pixelWidth, height: pixelHeight) else { return nil }
        let dest = CGRect(
            x: -rect.minX * scale,
            y: -(size.height - rect.maxY) * scale,
            width: size.width * scale,
            height: size.height * scale
        )
        return draw(handle, pageIndex: pageIndex, pixelWidth: pixelWidth, pixelHeight: pixelHeight, dest: dest)
    }

    private static func draw(
        _ handle: PdfDocumentHandle,
        pageIndex: Int,
        pixelWidth: Int,
        pixelHeight: Int,
        dest: CGRect
    ) -> CGImage? {
        handle.withPage(pageIndex) { page in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            guard let context = CGContext(
                data: nil,
                width: pixelWidth,
                height: pixelHeight,
                bitsPerComponent: 8,
                bytesPerRow: pixelWidth * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
            context.interpolationQuality = .high
            context.setAllowsAntialiasing(true)
            context.setShouldAntialias(true)
            let transform = page.getDrawingTransform(.cropBox, rect: dest, rotate: 0, preserveAspectRatio: true)
            context.concatenate(transform)
            context.drawPDFPage(page)
            return context.makeImage()
        }
    }
}

/// Which backdrop bitmaps to drop so the unpinned total fits the budget.
/// `items` is oldest first. Pinned entries stay.
public enum BackdropBudget {
    public static let limitBytes = 96 * 1024 * 1024

    public struct Item: Equatable, Sendable {
        public var id: String
        public var bytes: Int
        public var pinned: Bool

        public init(id: String, bytes: Int, pinned: Bool) {
            self.id = id
            self.bytes = bytes
            self.pinned = pinned
        }
    }

    public static func evictions(items: [Item], limit: Int = limitBytes) -> [String] {
        var total = items.reduce(0) { $0 + $1.bytes }
        var drop: [String] = []
        for item in items {
            if total <= limit { break }
            if item.pinned { continue }
            drop.append(item.id)
            total -= item.bytes
        }
        return drop
    }
}
