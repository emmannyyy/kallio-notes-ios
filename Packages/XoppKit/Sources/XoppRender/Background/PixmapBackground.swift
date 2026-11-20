import CoreGraphics
import Foundation
import ImageIO

/// A pixmap page stretches the image to the page. A missing file stays the paper colour
/// the caller already painted (white, for a page that has no solid colour).
enum PixmapBackground {
    static func draw(
        filename: String?,
        domain: String?,
        assets: [String: Data],
        width: Double,
        height: Double,
        in context: CGContext
    ) {
        guard let data = lookup(assets, filename: filename, domain: domain),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }
        context.saveGState()
        context.interpolationQuality = .high
        ImagePainter.draw(
            image,
            in: CGRect(x: 0, y: 0, width: width, height: height),
            context: context
        )
        context.restoreGState()
    }

    /// `filename`, then its last path component. `domain` is accepted so the call matches
    /// the file; attach sidecars are passed in under the name the page stores.
    static func lookup(_ assets: [String: Data], filename: String?, domain: String?) -> Data? {
        guard let filename, !filename.isEmpty else { return nil }
        if let hit = assets[filename] { return hit }
        let base = (filename as NSString).lastPathComponent
        if base != filename, let hit = assets[base] { return hit }
        if domain == "attach" {
            for (key, value) in assets where key.hasSuffix(".\(base)") || key.hasSuffix(base) {
                return value
            }
        }
        return nil
    }
}
