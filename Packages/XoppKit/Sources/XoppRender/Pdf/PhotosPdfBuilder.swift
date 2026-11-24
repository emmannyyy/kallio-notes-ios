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
    public static func makePDF(
        imageData: [Data],
        maxLongSide: Int = defaultMaxLongSide,
        jpegQuality: CGFloat = defaultJpegQuality,
        onPage: ((Int, Int) -> Void)? = nil
    ) throws -> Data {
        guard !imageData.isEmpty else { throw PhotosPdfError.empty }
        var prepared: [(jpeg: Data, width: Int, height: Int)] = []
        prepared.reserveCapacity(imageData.count)
        for (index, bytes) in imageData.enumerated() {
            onPage?(index + 1, imageData.count)
            let item: (jpeg: Data, width: Int, height: Int) = try autoreleasepool {
                guard let decoded = decodeAndDownscale(bytes, maxLongSide: maxLongSide) else {
                    throw PhotosPdfError.unreadableImage(index)
                }
                let opaque = flattenOnWhite(decoded)
                guard let jpeg = encodeJPEG(opaque, quality: jpegQuality) else {
                    throw PhotosPdfError.unreadableImage(index)
                }
                return (jpeg, opaque.width, opaque.height)
            }
            prepared.append(item)
        }
        return try assemblePDF(pages: prepared)
    }

    /// Build a PDF from already-oriented `CGImage`s (for example from `VNDocumentCameraScan`).
    public static func makePDF(
        cgImages: [CGImage],
        maxLongSide: Int = defaultMaxLongSide,
        jpegQuality: CGFloat = defaultJpegQuality,
        onPage: ((Int, Int) -> Void)? = nil
    ) throws -> Data {
        guard !cgImages.isEmpty else { throw PhotosPdfError.empty }
        var prepared: [(jpeg: Data, width: Int, height: Int)] = []
        prepared.reserveCapacity(cgImages.count)
        for (index, image) in cgImages.enumerated() {
            onPage?(index + 1, cgImages.count)
            let item: (jpeg: Data, width: Int, height: Int) = try autoreleasepool {
                let sized = downscaleAndFlattenOnWhite(image, maxLongSide: maxLongSide)
                guard let jpeg = encodeJPEG(sized, quality: jpegQuality) else {
                    throw PhotosPdfError.unreadableImage(index)
                }
                return (jpeg, sized.width, sized.height)
            }
            prepared.append(item)
        }
        return try assemblePDF(pages: prepared)
    }

    private static func assemblePDF(pages: [(jpeg: Data, width: Int, height: Int)]) throws -> Data {
        let out = NSMutableData()
        guard let consumer = CGDataConsumer(data: out as CFMutableData) else {
            throw PhotosPdfError.couldNotCreatePdf
        }
        let firstSize = pageSize(pixelWidth: pages[0].width, pixelHeight: pages[0].height)
        var media = CGRect(x: 0, y: 0, width: firstSize.width, height: firstSize.height)
        guard let context = CGContext(consumer: consumer, mediaBox: &media, nil) else {
            throw PhotosPdfError.couldNotCreatePdf
        }
        for (index, entry) in pages.enumerated() {
            try autoreleasepool {
                guard let provider = CGDataProvider(data: entry.jpeg as CFData),
                      let jpegImage = CGImage(
                        jpegDataProviderSource: provider,
                        decode: nil,
                        shouldInterpolate: true,
                        intent: .defaultIntent
                      ) else {
                    throw PhotosPdfError.unreadableImage(index)
                }
                let size = pageSize(pixelWidth: entry.width, pixelHeight: entry.height)
                var box = CGRect(x: 0, y: 0, width: size.width, height: size.height)
                let boxData = Data(bytes: &box, count: MemoryLayout<CGRect>.size) as CFData
                context.beginPDFPage([kCGPDFContextMediaBox: boxData] as CFDictionary)
                context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
                context.fill(box)
                let dest = imageRect(pixelWidth: entry.width, pixelHeight: entry.height)
                context.draw(jpegImage, in: dest)
                context.endPDFPage()
            }
        }
        context.closePDF()
        guard out.length > 0 else { throw PhotosPdfError.couldNotCreatePdf }
        return out as Data
    }

    private static func decodeAndDownscale(_ data: Data, maxLongSide: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let rawW = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let rawH = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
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
