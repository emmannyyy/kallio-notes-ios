import CoreGraphics
import XoppCore

/// Draws an image or teximage through its matrix, or the legacy left/top/right/bottom frame.
/// The context is y-down. A PNG or JPEG is a bitmap. A PDF formula is drawn as vectors
/// into the element's rectangle, at the crop box's exact point size. A PNG formula that
/// would look soft is redrawn from its LaTeX source (`FormulaPainter`).
enum ImagePainter {
    /// `vectorFormulas` draws a formula from its source whatever the context's scale, for
    /// PDF export, where the context's units say nothing about the final resolution.
    static func draw(_ box: ImageBox, in context: CGContext, cache: ImageCache, vectorFormulas: Bool = false) {
        guard let decoded = cache.decoded(for: box) else { return }
        draw(box, decoded: decoded, in: context, vectorFormulas: vectorFormulas)
    }

    static func draw(_ box: ImageBox, decoded: DecodedImage, in context: CGContext, vectorFormulas: Bool = false) {
        let naturalW = decoded.naturalWidth
        let naturalH = decoded.naturalHeight
        guard naturalW > 0, naturalH > 0 else { return }
        let matrix = box.matrix ?? legacyMatrix(box.legacy, naturalW: naturalW, naturalH: naturalH)
        guard let matrix else { return }
        context.saveGState()
        context.interpolationQuality = .high
        context.concatenate(CGAffineTransform(
            a: matrix.xx, b: matrix.yx, c: matrix.xy, d: matrix.yy, tx: matrix.x, ty: matrix.y
        ))
        switch decoded {
        case .bitmap(let image, _, _):
            let sharp = box.kind == .teximage
                && (vectorFormulas || FormulaPainter.wantsVectors(context))
                && FormulaPainter.draw(box, png: image, width: naturalW, height: naturalH, in: context)
            if !sharp {
                draw(image, in: CGRect(x: 0, y: 0, width: naturalW, height: naturalH), context: context)
            }
        case .pdf(let document, _, _, _):
            drawPDF(document, width: naturalW, height: naturalH, in: context)
        }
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

    /// PDF page into the local y-down rectangle `(0, 0, width, height)`.
    /// `getDrawingTransform` maps the crop box, including `/Rotate`, with no pixel rounding.
    private static func drawPDF(_ document: CGPDFDocument, width: Double, height: Double, in context: CGContext) {
        guard let page = document.page(at: 1) else { return }
        context.saveGState()
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        let dest = CGRect(x: 0, y: 0, width: width, height: height)
        context.clip(to: dest)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: dest, rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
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
