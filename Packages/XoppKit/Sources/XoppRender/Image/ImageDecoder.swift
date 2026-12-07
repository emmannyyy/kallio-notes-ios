import CoreGraphics
import Foundation
import ImageIO
import XoppCore

/// A decoded image or a PDF formula kept as vectors.
/// Bitmap `naturalWidth` / `naturalHeight` are the full pixel size after EXIF
/// orientation, not the thumbnail that is actually stored.
enum DecodedImage {
    case bitmap(CGImage, naturalWidth: Double, naturalHeight: Double)
    case pdf(CGPDFDocument, box: CGRect, naturalWidth: Double, naturalHeight: Double)

    var naturalWidth: Double {
        switch self {
        case .bitmap(_, let width, _), .pdf(_, _, let width, _):
            return width
        }
    }

    var naturalHeight: Double {
        switch self {
        case .bitmap(_, _, let height), .pdf(_, _, _, let height):
            return height
        }
    }

    /// Decoded pixel bytes. A PDF payload reports 0; the cache uses the file size.
    var storageCost: Int {
        guard case .bitmap(let image, _, _) = self else { return 0 }
        if image.bytesPerRow > 0, image.height > 0 {
            return image.bytesPerRow * image.height
        }
        return image.width * image.height * 4
    }
}

/// PNG and JPEG through ImageIO. A teximage is a PNG in fileversion 1.0 and a PDF
/// in 1.1 and later; the kind is decided by the magic bytes, not the version.
/// Sizes match `edit/geometry.ts` `pngSize` / `jpegSize`.
enum ImageDecoder {
    /// Longest side of a cached photo. Two of these fit in `ImageCache`'s budget.
    static let thumbnailMaxPixelSize = 3072

    static func decode(_ box: ImageBox, maxPixelSize: Int = thumbnailMaxPixelSize) -> DecodedImage? {
        guard let data = box.payload.decodedData(), !data.isEmpty else { return nil }
        return decode(data, maxPixelSize: maxPixelSize)
    }

    static func decode(_ data: Data, maxPixelSize: Int = thumbnailMaxPixelSize) -> DecodedImage? {
        if data.isEmpty { return nil }
        if isPDF(data) { return decodePDF(data) }
        return decodeBitmap(data, maxPixelSize: maxPixelSize)
    }

    static func pixelSize(_ data: Data) -> (w: Int, h: Int)? {
        if let png = pngSize(data) { return png }
        if let jpeg = jpegSize(data) { return jpeg }
        return nil
    }

    static func isPNG(_ data: Data) -> Bool {
        data.count >= 4 && data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47
    }

    static func isJPEG(_ data: Data) -> Bool {
        data.count >= 2 && data[0] == 0xFF && data[1] == 0xD8
    }

    static func isPDF(_ data: Data) -> Bool {
        data.count >= 4 && data[0] == 0x25 && data[1] == 0x50 && data[2] == 0x44 && data[3] == 0x46
    }

    static func pngSize(_ data: Data) -> (w: Int, h: Int)? {
        guard data.count >= 24, isPNG(data) else { return nil }
        let width = int32(data, 16)
        let height = int32(data, 20)
        guard width > 0, height > 0, width <= 20_000, height <= 20_000 else { return nil }
        return (width, height)
    }

    static func jpegSize(_ data: Data) -> (w: Int, h: Int)? {
        guard isJPEG(data), data.count >= 10 else { return nil }
        var index = 2
        while index + 8 < data.count {
            if data[index] != 0xFF {
                index += 1
                continue
            }
            let marker = data[index + 1]
            if marker == 0xD8 || marker == 0xD9 {
                index += 2
                continue
            }
            let length = (Int(data[index + 2]) << 8) | Int(data[index + 3])
            if marker == 0xC0 || marker == 0xC1 || marker == 0xC2 {
                let height = (Int(data[index + 5]) << 8) | Int(data[index + 6])
                let width = (Int(data[index + 7]) << 8) | Int(data[index + 8])
                guard width > 0, height > 0, width <= 20_000, height <= 20_000 else { return nil }
                return (width, height)
            }
            if length < 2 { return nil }
            index += 2 + length
        }
        return nil
    }

    private static func int32(_ data: Data, _ offset: Int) -> Int {
        Int(data[offset]) << 24 | Int(data[offset + 1]) << 16 | Int(data[offset + 2]) << 8 | Int(data[offset + 3])
    }

    /// Downsamples to `maxPixelSize` on the long side and applies EXIF orientation.
    /// The natural size stays the full rotated pixel size, for the placement matrix.
    private static func decodeBitmap(_ data: Data, maxPixelSize: Int) -> DecodedImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let rawW = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0
        let rawH = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 0
        guard isDecodableImageSize(width: rawW, height: rawH) else { return nil }
        let orientation = (props?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let swap = (5...8).contains(orientation)
        var naturalW = swap ? rawH : rawW
        var naturalH = swap ? rawW : rawH
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixelSize),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        if !(naturalW > 0) || !(naturalH > 0) {
            naturalW = Double(image.width)
            naturalH = Double(image.height)
        }
        return .bitmap(image, naturalWidth: naturalW, naturalHeight: naturalH)
    }

    /// Keeps the PDF. Natural size is the crop box in points, swapped when rotated,
    /// with no rounding. Callers draw the page as vectors.
    private static func decodePDF(_ data: Data) -> DecodedImage? {
        guard let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider),
              let page = document.page(at: 1) else { return nil }
        var box = page.getBoxRect(.cropBox)
        if box.isNull || box.isEmpty || box.width < 1 || box.height < 1 {
            box = page.getBoxRect(.mediaBox)
        }
        let turns = ((page.rotationAngle % 360) + 360) % 360 / 90
        let swap = turns % 2 == 1
        let naturalW = Double(swap ? box.height : box.width)
        let naturalH = Double(swap ? box.width : box.height)
        guard naturalW > 0, naturalH > 0, naturalW.isFinite, naturalH.isFinite else { return nil }
        return .pdf(document, box: box, naturalWidth: naturalW, naturalHeight: naturalH)
    }
}
