import CoreGraphics
import Foundation
import XoppCore
import XoppLatex

/// A `<teximage>` stores a PNG, which goes soft when the page is zoomed past its pixels.
/// When the LaTeX source is there and SwiftMath draws the same box, the formula is drawn
/// from the source as vectors instead, in the same frame. Anything else keeps the PNG:
/// a formula SwiftMath cannot read, one whose shape differs (made by another LaTeX engine),
/// one with its own `\color`, or a picture with an opaque background.
enum FormulaPainter {
    /// Device pixels per PNG pixel from which the vectors are used. The stored PNG is 3 pixels
    /// per point, so 0.6 is 1.8 device pixels per point: a 2× screen at 90% zoom and up.
    /// Below that (zoomed out, thumbnails) the PNG is shrunk and looks fine.
    static let sharpFrom = 0.6

    /// True when `context` shows each source pixel large enough for the vectors to matter.
    static func wantsVectors(_ context: CGContext) -> Bool {
        let t = context.ctm
        return Double(max(hypot(t.a, t.b), hypot(t.c, t.d))) >= sharpFrom
    }

    /// Draws into `(0, 0, width, height)`, the PNG's own pixel rectangle in a y-down context.
    /// False when the caller should draw the PNG.
    static func draw(_ box: ImageBox, png: CGImage, width: Double, height: Double, in context: CGContext) -> Bool {
        guard box.kind == .teximage, let latex = box.latex, !latex.isEmpty,
              !latex.contains("\\color"), !latex.contains("\\textcolor") else { return false }
        guard let ink = inks.ink(for: box, png: png) else { return false }
        guard case .layout(let formula) = LatexRenderer.layout(latex, color: ink) else { return false }
        let page = LatexRenderer.pageBox(formula)
        guard sameShape(width: width, height: height, as: page) else { return false }
        context.saveGState()
        context.scaleBy(x: CGFloat(width / page.width), y: CGFloat(height / page.height))
        formula.draw(in: context)
        context.restoreGState()
        return true
    }

    /// Within pixel rounding. A different engine's layout of the same source rarely is.
    static func sameShape(width: Double, height: Double, as box: (width: Double, height: Double)) -> Bool {
        guard width > 0, height > 0, box.width > 0, box.height > 0 else { return false }
        let expected = box.height * width / box.width
        return abs(expected - height) <= max(2.5, 0.025 * height)
    }

    /// The colour the formula was made in. The file does not store it, so it is read from the PNG:
    /// the most common colour among its most opaque pixels. Nil for an opaque or empty picture.
    static func inkColour(of image: CGImage) -> Rgba? {
        let long = max(image.width, image.height)
        guard long > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let shrink = min(1, 512 / Double(long))
        let width = max(1, Int(Double(image.width) * shrink))
        let height = max(1, Int(Double(image.height) * shrink))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var peak = 0
        var clear = 0
        for index in stride(from: 3, to: bytes.count, by: 4) {
            let alpha = Int(bytes[index])
            peak = max(peak, alpha)
            if alpha < 8 { clear += 1 }
        }
        guard peak > 32, clear * 20 >= width * height else { return nil }
        var bins: [Int: (n: Int, r: Int, g: Int, b: Int)] = [:]
        for index in stride(from: 0, to: bytes.count, by: 4) {
            let alpha = Int(bytes[index + 3])
            guard alpha * 10 >= peak * 9 else { continue }
            let r = min(255, (Int(bytes[index]) * 255 + alpha / 2) / alpha)
            let g = min(255, (Int(bytes[index + 1]) * 255 + alpha / 2) / alpha)
            let b = min(255, (Int(bytes[index + 2]) * 255 + alpha / 2) / alpha)
            let key = (r >> 4) << 8 | (g >> 4) << 4 | (b >> 4)
            var bin = bins[key] ?? (0, 0, 0, 0)
            bin = (bin.n + 1, bin.r + r, bin.g + g, bin.b + b)
            bins[key] = bin
        }
        guard let top = bins.values.max(by: { $0.n < $1.n }), top.n > 0 else { return nil }
        return Rgba(
            r: UInt8(top.r / top.n),
            g: UInt8(top.g / top.n),
            b: UInt8(top.b / top.n),
            a: UInt8(peak >= 250 ? 255 : peak)
        )
    }

    private static let inks = InkMemo()

    /// One colour read per image box, so each tile does not scan the PNG again.
    private final class InkMemo: @unchecked Sendable {
        private struct Entry {
            weak var box: ImageBox?
            var ink: Rgba?
        }

        private let lock = NSLock()
        private var entries: [ObjectIdentifier: Entry] = [:]

        func ink(for box: ImageBox, png: CGImage) -> Rgba? {
            let id = ObjectIdentifier(box)
            lock.lock()
            if let entry = entries[id], entry.box === box {
                lock.unlock()
                return entry.ink
            }
            lock.unlock()
            let ink = FormulaPainter.inkColour(of: png)
            lock.lock()
            if entries.count >= 256 { entries.removeAll() }
            entries[id] = Entry(box: box, ink: ink)
            lock.unlock()
            return ink
        }
    }
}
