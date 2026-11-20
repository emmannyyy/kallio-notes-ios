import CoreGraphics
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
