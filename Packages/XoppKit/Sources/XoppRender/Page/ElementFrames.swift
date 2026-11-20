import CoreGraphics
import Foundation
import XoppCore

/// Page-space boxes for culling text and images against a tile.
enum ElementFrames {
    static func intersects(_ bounds: CGRect, region: CGRect) -> Bool {
        guard bounds.width > 0 || bounds.height > 0 else { return false }
        let pad = bounds.insetBy(dx: -1, dy: -1)
        return pad.intersects(region)
    }

    static func textBounds(_ box: TextBox) -> CGRect {
        let measured = TextMeasure.measure(box)
        let local = CGRect(x: 0, y: 0, width: measured.width, height: measured.height)
        return map(local, box.matrix)
    }

    /// Page-space box without decoding pixels. A legacy frame is the box.
    /// A matrix needs the header size (PNG, JPEG, or a PDF crop box).
    static func pageBounds(_ box: ImageBox) -> CGRect? {
        if box.matrix == nil, let frame = legacyRect(box.legacy) {
            return frame
        }
        if let matrix = box.matrix, let data = box.payload.decodedData(), !data.isEmpty {
            if let size = ImageDecoder.pixelSize(data) {
                return map(CGRect(x: 0, y: 0, width: Double(size.w), height: Double(size.h)), matrix)
            }
            if ImageDecoder.isPDF(data), let size = pdfPointSize(data) {
                return map(CGRect(x: 0, y: 0, width: size.w, height: size.h), matrix)
            }
        }
        return legacyRect(box.legacy)
    }

    /// Longest side, in pixels, of the part of `bounds` that lands in the tile.
    static func pixelBudget(bounds: CGRect, region: CGRect, scale: Double) -> Int {
        let hit = bounds.intersection(region)
        let rect = hit.isNull || hit.isEmpty ? bounds : hit
        let side = max(Double(rect.width), Double(rect.height)) * max(scale, 0)
        let pixels = Int((side - 1e-6).rounded(.up))
        return min(ImageDecoder.thumbnailMaxPixelSize, max(1, pixels))
    }

    private static func legacyRect(_ frame: LegacyFrame?) -> CGRect? {
        guard let frame else { return nil }
        let width = frame.right - frame.left
        let height = frame.bottom - frame.top
        guard width != 0 || height != 0 else { return nil }
        return CGRect(x: frame.left, y: frame.top, width: width, height: height)
    }

    /// Crop box of a one-page formula, in points. Does not rasterise.
    private static func pdfPointSize(_ data: Data) -> (w: Double, h: Double)? {
        guard let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider),
              let page = document.page(at: 1) else { return nil }
        var box = page.getBoxRect(.cropBox)
        if box.isNull || box.isEmpty { box = page.getBoxRect(.mediaBox) }
        let turns = ((page.rotationAngle % 360) + 360) % 360 / 90
        let swap = turns % 2 == 1
        let width = Double(swap ? box.height : box.width)
        let height = Double(swap ? box.width : box.height)
        guard width > 0, height > 0 else { return nil }
        return (width, height)
    }

    static func imageBounds(_ box: ImageBox, decoded: DecodedImage) -> CGRect {
        let naturalW = decoded.naturalWidth
        let naturalH = decoded.naturalHeight
        guard naturalW > 0, naturalH > 0 else { return .null }
        let matrix = box.matrix ?? ImagePainter.legacyMatrix(box.legacy, naturalW: naturalW, naturalH: naturalH)
        guard let matrix else { return .null }
        return map(CGRect(x: 0, y: 0, width: naturalW, height: naturalH), matrix)
    }

    static func map(_ rect: CGRect, _ matrix: Matrix) -> CGRect {
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.maxY),
        ]
        var minX = Double.greatestFiniteMagnitude
        var minY = Double.greatestFiniteMagnitude
        var maxX = -Double.greatestFiniteMagnitude
        var maxY = -Double.greatestFiniteMagnitude
        for point in corners {
            let x = matrix.xx * point.x + matrix.xy * point.y + matrix.x
            let y = matrix.yx * point.x + matrix.yy * point.y + matrix.y
            if x < minX { minX = x }
            if y < minY { minY = y }
            if x > maxX { maxX = x }
            if y > maxY { maxY = y }
        }
        guard minX.isFinite, minY.isFinite, maxX.isFinite, maxY.isFinite, maxX >= minX, maxY >= minY else {
            return .null
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
