import CoreGraphics
import Foundation
import ImageIO
import XoppCore

/// PNG and JPEG through ImageIO. A teximage is a PNG in fileversion 1.0 and a PDF
/// in 1.1 and later; the kind is decided by the magic bytes, not the version.
/// Sizes match `edit/geometry.ts` `pngSize` / `jpegSize`.
enum ImageDecoder {
    static func decode(_ box: ImageBox) -> CGImage? {
        guard let data = box.payload.decodedData(), !data.isEmpty else { return nil }
        return decode(data)
    }

    static func decode(_ data: Data) -> CGImage? {
        if data.isEmpty { return nil }
        if isPDF(data) { return renderPDF(data) }
        return decodeBitmap(data)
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

    private static func decodeBitmap(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// First page at 1 pt = 1 px, crop box. The image's top row is the top of the page.
    static func renderPDF(_ data: Data) -> CGImage? {
        guard let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider),
              let page = document.page(at: 1) else { return nil }
        var box = page.getBoxRect(.cropBox)
        if box.isEmpty || box.width < 1 || box.height < 1 {
            box = page.getBoxRect(.mediaBox)
        }
        let pixelsW = min(4096, max(1, Int(ceil(box.width))))
        let pixelsH = min(4096, max(1, Int(ceil(box.height))))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: pixelsW,
                height: pixelsH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.clear(CGRect(x: 0, y: 0, width: pixelsW, height: pixelsH))
        context.saveGState()
        context.scaleBy(x: CGFloat(pixelsW) / box.width, y: CGFloat(pixelsH) / box.height)
        context.translateBy(x: -box.origin.x, y: -box.origin.y)
        context.drawPDFPage(page)
        context.restoreGState()
        return context.makeImage()
    }
}
