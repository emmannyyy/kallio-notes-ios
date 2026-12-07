import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XoppCore

public enum PhotosPdfError: Error, Equatable {
    case empty
    case unreadableImage(Int)
    case couldNotCreatePdf
}

/// Turns one or more photos or camera scans into a multi-page A4 PDF (portrait for
/// portrait/square, landscape for wider-than-tall), with each photo centred as large as fits
/// keeping its aspect ratio, upright via EXIF, capped at `maxLongSide` px, and JPEG-encoded
/// on a white backdrop. Mirrors `docs/NOTEBOOK_FLOWS.md` ("From photos").
public enum PhotosPdfBuilder {
    public static let defaultMaxLongSide = 2400
    public static let defaultJpegQuality: CGFloat = 0.85

    /// A4 page size for an image: landscape when wider than tall, otherwise portrait.
    public static func pageSize(pixelWidth: Int, pixelHeight: Int) -> (width: Double, height: Double) {
        if pixelWidth > pixelHeight {
            return (width: a4Height, height: a4Width)
        }
        return (width: a4Width, height: a4Height)
    }

    /// Centred image rectangle fitted inside its A4 page, keeping aspect ratio.
    public static func imageRect(pixelWidth: Int, pixelHeight: Int) -> CGRect {
        let page = pageSize(pixelWidth: pixelWidth, pixelHeight: pixelHeight)
        let w = Double(max(1, pixelWidth))
        let h = Double(max(1, pixelHeight))
        let scale = min(page.width / w, page.height / h)
        let drawW = w * scale
        let drawH = h * scale
        return CGRect(
            x: (page.width - drawW) / 2,
            y: (page.height - drawH) / 2,
            width: drawW,
            height: drawH
        )
    }

    /// Name derived from the first photo's filename (without extension), or `"Photos"`.
    public static func notebookTitle(fromSuggestedName suggested: String?) -> String {
        guard let raw = suggested?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return "Photos"
        }
        let base = URL(fileURLWithPath: raw).deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return base.isEmpty ? "Photos" : base
    }

    /// Build a PDF from raw image bytes (PNG, JPEG, HEIC, etc.). EXIF orientation is applied.
    /// Each photo is decoded, drawn and released before the next one is touched.
    public static func makePDF(
        imageData: [Data],
        maxLongSide: Int = defaultMaxLongSide,
        jpegQuality: CGFloat = defaultJpegQuality,
        onPage: ((Int, Int) -> Void)? = nil
    ) throws -> Data {
        guard !imageData.isEmpty else { throw PhotosPdfError.empty }
        let out = NSMutableData()
        guard let consumer = CGDataConsumer(data: out as CFMutableData) else {
            throw PhotosPdfError.couldNotCreatePdf
        }
        let writer = try PageWriter(consumer: consumer)
        for (index, bytes) in imageData.enumerated() {
            onPage?(index + 1, imageData.count)
            try autoreleasepool {
                guard let source = CGImageSourceCreateWithData(bytes as CFData, nil) else {
                    throw PhotosPdfError.unreadableImage(index)
                }
                try writer.addPhoto(source: source, index: index, maxLongSide: maxLongSide, quality: jpegQuality)
            }
        }
        try writer.finish()
        guard out.length > 0 else { throw PhotosPdfError.couldNotCreatePdf }
        return out as Data
    }

    /// Streams photo files straight into a PDF file. `imageFile(index)` is asked for one photo at a
    /// time, after the previous page is written, so at most one decoded photo is ever alive.
    /// `onPage(i, n)` fires before photo `i` (1-based) is read.
    public static func writePDF(
        photoCount: Int,
        to destination: URL,
        maxLongSide: Int = defaultMaxLongSide,
        jpegQuality: CGFloat = defaultJpegQuality,
        imageFile: (Int) -> URL,
        onPage: ((Int, Int) -> Void)? = nil,
        onPageWritten: ((Int) -> Void)? = nil
    ) throws {
        guard photoCount > 0 else { throw PhotosPdfError.empty }
        guard let consumer = CGDataConsumer(url: destination as CFURL) else {
            throw PhotosPdfError.couldNotCreatePdf
        }
        let writer = try PageWriter(consumer: consumer)
        for index in 0..<photoCount {
            onPage?(index + 1, photoCount)
            try autoreleasepool {
                guard let source = CGImageSourceCreateWithURL(imageFile(index) as CFURL, nil) else {
                    throw PhotosPdfError.unreadableImage(index)
                }
                try writer.addPhoto(source: source, index: index, maxLongSide: maxLongSide, quality: jpegQuality)
            }
            onPageWritten?(index)
        }
        try writer.finish()
    }

    /// Build a PDF from already-oriented `CGImage`s (for example from `VNDocumentCameraScan`).
    public static func makePDF(
        cgImages: [CGImage],
        maxLongSide: Int = defaultMaxLongSide,
        jpegQuality: CGFloat = defaultJpegQuality,
        onPage: ((Int, Int) -> Void)? = nil
    ) throws -> Data {
        guard !cgImages.isEmpty else { throw PhotosPdfError.empty }
        let out = NSMutableData()
        guard let consumer = CGDataConsumer(data: out as CFMutableData) else {
            throw PhotosPdfError.couldNotCreatePdf
        }
        let writer = try PageWriter(consumer: consumer)
        for (index, image) in cgImages.enumerated() {
            onPage?(index + 1, cgImages.count)
            try autoreleasepool {
                let sized = downscaleAndFlattenOnWhite(image, maxLongSide: maxLongSide)
                guard let jpeg = encodeJPEG(sized, quality: jpegQuality) else {
                    throw PhotosPdfError.unreadableImage(index)
                }
                try writer.addPage(jpeg: jpeg, width: sized.width, height: sized.height, index: index)
            }
        }
        try writer.finish()
        guard out.length > 0 else { throw PhotosPdfError.couldNotCreatePdf }
        return out as Data
    }

    /// Writes each page as soon as its photo is ready, so finished pages hold only PDF bytes.
    private final class PageWriter {
        private let context: CGContext
        private var pages = 0

        init(consumer: CGDataConsumer) throws {
            var media = CGRect(x: 0, y: 0, width: a4Width, height: a4Height)
            guard let context = CGContext(consumer: consumer, mediaBox: &media, nil) else {
                throw PhotosPdfError.couldNotCreatePdf
            }
            self.context = context
        }

        func addPhoto(source: CGImageSource, index: Int, maxLongSide: Int, quality: CGFloat) throws {
            guard let decoded = decodeAndDownscale(source, maxLongSide: maxLongSide) else {
                throw PhotosPdfError.unreadableImage(index)
            }
            let opaque = flattenOnWhite(decoded)
            guard let jpeg = encodeJPEG(opaque, quality: quality) else {
                throw PhotosPdfError.unreadableImage(index)
            }
            try addPage(jpeg: jpeg, width: opaque.width, height: opaque.height, index: index)
        }

        func addPage(jpeg: Data, width: Int, height: Int, index: Int) throws {
            guard let provider = CGDataProvider(data: jpeg as CFData),
                  let jpegImage = CGImage(
                    jpegDataProviderSource: provider,
                    decode: nil,
                    shouldInterpolate: true,
                    intent: .defaultIntent
                  ) else {
                throw PhotosPdfError.unreadableImage(index)
            }
            let size = pageSize(pixelWidth: width, pixelHeight: height)
            var box = CGRect(x: 0, y: 0, width: size.width, height: size.height)
            let boxData = Data(bytes: &box, count: MemoryLayout<CGRect>.size) as CFData
            context.beginPDFPage([kCGPDFContextMediaBox: boxData] as CFDictionary)
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            context.fill(box)
            context.draw(jpegImage, in: imageRect(pixelWidth: width, pixelHeight: height))
            context.endPDFPage()
            pages += 1
        }

        func finish() throws {
            context.closePDF()
            if pages == 0 { throw PhotosPdfError.couldNotCreatePdf }
        }
    }

    private static func decodeAndDownscale(_ source: CGImageSource, maxLongSide: Int) -> CGImage? {
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let rawW = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let rawH = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        guard isDecodableImageSize(width: Double(rawW), height: Double(rawH)) else { return nil }
        let naturalLong = max(rawW, rawH)
        let targetMax = naturalLong > 0 ? min(max(1, maxLongSide), naturalLong) : max(1, maxLongSide)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: targetMax,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func flattenOnWhite(_ image: CGImage) -> CGImage {
        let alpha = image.alphaInfo
        if alpha == .none || alpha == .noneSkipLast || alpha == .noneSkipFirst {
            return image
        }
        return renderOpaqueWhite(image, width: image.width, height: image.height)
    }

    private static func downscaleAndFlattenOnWhite(_ image: CGImage, maxLongSide: Int) -> CGImage {
        let limit = max(1, maxLongSide)
        let w = image.width
        let h = image.height
        let longest = max(w, h)
        if longest <= limit {
            return flattenOnWhite(image)
        }
        let scale = Double(limit) / Double(longest)
        let targetW = max(1, Int((Double(w) * scale).rounded()))
        let targetH = max(1, Int((Double(h) * scale).rounded()))
        return renderOpaqueWhite(image, width: targetW, height: targetH)
    }

    private static func renderOpaqueWhite(_ image: CGImage, width: Int, height: Int) -> CGImage {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else {
            return image
        }
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage() ?? image
    }

    private static func encodeJPEG(_ image: CGImage, quality: CGFloat) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let clamped = min(max(quality, 0.1), 1.0)
        let opts: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: clamped]
        CGImageDestinationAddImage(dest, image, opts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}
