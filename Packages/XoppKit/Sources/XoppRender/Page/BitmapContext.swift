import CoreGraphics
import XoppCore

/// An RGBA bitmap whose user space is pixels, origin at the top left, y down.
/// Page-point drawing flips once (`setPageTransform`) and then uses the same
/// coordinates as the web canvas.
public final class BitmapContext {
    public let width: Int
    public let height: Int
    public let context: CGContext
    private let pixelSpace: CGAffineTransform

    public init?(width: Int, height: Int) {
        guard width > 0, height > 0 else { return nil }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)
        self.width = width
        self.height = height
        self.context = context
        self.pixelSpace = context.ctm
    }

    /// Back to y-down pixels, origin at the top left.
    public func resetToPixels() {
        context.concatenate(context.ctm.inverted())
        context.concatenate(pixelSpace)
    }

    /// Page points → pixels. `(pageX - originX) * scaleX`, y down.
    public func setPageTransform(scaleX: Double, scaleY: Double, originX: Double = 0, originY: Double = 0) {
        resetToPixels()
        context.translateBy(x: CGFloat(-originX * scaleX), y: CGFloat(-originY * scaleY))
        context.scaleBy(x: CGFloat(scaleX), y: CGFloat(scaleY))
    }

    public func fill(_ color: Rgba) {
        let saved = context.ctm
        resetToPixels()
        context.setFillColor(
            red: CGFloat(color.r) / 255,
            green: CGFloat(color.g) / 255,
            blue: CGFloat(color.b) / 255,
            alpha: CGFloat(color.a) / 255
        )
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.concatenate(context.ctm.inverted())
        context.concatenate(saved)
    }

    public func makeImage() -> CGImage? {
        context.makeImage()
    }

    /// `y = 0` is the top row.
    public func pixel(x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        guard let data = context.data, x >= 0, y >= 0, x < width, y < height else { return (0, 0, 0, 0) }
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        let index = y * context.bytesPerRow + x * 4
        return (bytes[index], bytes[index + 1], bytes[index + 2], bytes[index + 3])
    }
}
