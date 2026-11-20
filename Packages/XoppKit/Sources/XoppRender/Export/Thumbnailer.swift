import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XoppCore

/// One page as a PNG at a chosen width. Height follows the page. Used later for covers.
public enum Thumbnailer {
    public static func png(
        snapshot: PageSnapshot,
        width: Int,
        cache: ImageCache,
        assets: PdfAssetBag,
        pdf: PdfPaint? = nil
    ) -> Data? {
        guard width > 0, snapshot.width > 0, snapshot.height > 0 else { return nil }
        let height = max(1, Int((Double(width) * snapshot.height / snapshot.width).rounded()))
        guard let bitmap = BitmapContext(width: width, height: height) else { return nil }
        PageRenderer.render(
            snapshot: snapshot,
            region: CGRect(x: 0, y: 0, width: snapshot.width, height: snapshot.height),
            scale: Double(width) / snapshot.width,
            into: bitmap,
            cache: cache,
            assets: assets,
            pdf: pdf
        )
        guard let image = bitmap.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
