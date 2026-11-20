import CoreGraphics
import XoppCore

/// Draws an image or teximage through its matrix, or the legacy left/top/right/bottom frame.
/// The context is y-down. `CGImage` is stored top-row-first, so the draw flips once inside
/// the element's transform and the picture stays upright.
enum ImagePainter {
    static func draw(_ box: ImageBox, in context: CGContext, cache: ImageCache) {
        guard let image = cache.image(for: box) else { return }
        let naturalW = Double(image.width)
        let naturalH = Double(image.height)
        guard naturalW > 0, naturalH > 0 else { return }
        let matrix = box.matrix ?? legacyMatrix(box.legacy, naturalW: naturalW, naturalH: naturalH)
        guard let matrix else { return }
        context.saveGState()
        context.interpolationQuality = .high
        context.concatenate(CGAffineTransform(
            a: matrix.xx, b: matrix.yx, c: matrix.xy, d: matrix.yy, tx: matrix.x, ty: matrix.y
        ))
        draw(image, in: CGRect(x: 0, y: 0, width: naturalW, height: naturalH), context: context)
        context.restoreGState()
    }

    /// Upright `image` in a y-down context. `rect.maxY` is the bottom edge.
    static func draw(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
        context.restoreGState()
    }

    /// Port of `legacyImageMatrix`. The scale is the frame divided by the natural pixel size.
    static func legacyMatrix(_ frame: LegacyFrame?, naturalW: Double, naturalH: Double) -> Matrix? {
        guard let frame else { return nil }
        let useW = (frame.naturalWidth ?? 0) > 0 ? (frame.naturalWidth ?? naturalW) : naturalW
        let useH = (frame.naturalHeight ?? 0) > 0 ? (frame.naturalHeight ?? naturalH) : naturalH
        let sx = useW != 0 ? (frame.right - frame.left) / useW : 1
        let sy = useH != 0 ? (frame.bottom - frame.top) / useH : 1
        return Matrix(xx: sx, yx: 0, xy: 0, yy: sy, x: frame.left, y: frame.top)
    }
}
