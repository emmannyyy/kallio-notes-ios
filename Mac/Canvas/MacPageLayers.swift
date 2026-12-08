import KallioEditor
import QuartzCore
import XoppCore
import XoppRender

/// The layers of one mounted page, bottom to top: white paper with a soft shadow, then a
/// clipped child holding the low-resolution preview, the tiles, and the overlay slot.
final class MacPageLayers {
    let index: Int
    /// White paper and shadow. Add this to the document view's layer.
    let root = CALayer()
    /// Clips to the page.
    let content = CALayer()
    let preview = CALayer()
    let tileHost = CALayer()
    /// Above the tiles, clipped to the page, in page points. Card 004 puts wet ink here.
    let overlay = CALayer()
    let tiles: TileLayerController
    /// The tile specs last applied to `tiles`.
    var specs: [TileLayerController.Spec] = []
    /// Page revision and backdrop epoch of the preview on screen; nil when there is none.
    private(set) var previewStamp: (revision: Int, epoch: Int)?

    init(index: Int) {
        self.index = index
        tiles = TileLayerController(host: tileHost)
        for layer in [root, content, preview, tileHost, overlay] {
            layer.actions = NoAnimation.actions
        }
        root.backgroundColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        root.masksToBounds = false
        root.shadowColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        root.shadowOpacity = 0.18
        root.shadowRadius = 3
        root.shadowOffset = CGSize(width: 0, height: 1)
        content.masksToBounds = true
        preview.contentsGravity = .resize
        root.addSublayer(content)
        content.addSublayer(preview)
        content.addSublayer(tileHost)
        content.addSublayer(overlay)
    }

    /// `frame` is in document-view coordinates. The caller disables implicit animations.
    func setFrame(_ frame: CGRect) {
        guard root.frame != frame else { return }
        let resized = root.bounds.size != frame.size
        root.frame = frame
        guard resized else { return }
        let bounds = CGRect(origin: .zero, size: frame.size)
        root.shadowPath = CGPath(rect: bounds, transform: nil)
        content.frame = bounds
        preview.frame = bounds
        tileHost.frame = bounds
        overlay.frame = bounds
    }

    func setPreview(_ image: CGImage, revision: Int, epoch: Int) {
        preview.contents = image
        previewStamp = (revision, epoch)
    }

    func hasPreview(revision: Int, epoch: Int) -> Bool {
        previewStamp?.revision == revision && previewStamp?.epoch == epoch
    }

    /// True when something of the page's content is on screen: a preview or any tile bitmap.
    var showsContent: Bool {
        preview.contents != nil || tiles.records.values.contains { $0.layer.contents != nil }
    }

    func release() {
        tiles.removeAll()
        specs = []
        preview.contents = nil
        previewStamp = nil
        root.removeFromSuperlayer()
    }
}
