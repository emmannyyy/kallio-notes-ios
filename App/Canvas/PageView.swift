import KallioEditor
import UIKit
import XoppCore
import XoppRender

/// One page: a small preview underneath, then 512 px tiles at the current zoom.
/// `appendStroke` is the pen-up path M1d will call. It is a no-op unless this stroke
/// would be painted last, and it swaps the new bitmaps inside one disabled transaction.
final class PageView: UIView {
    let index: Int
    let page: Page
    /// The PDF page whose link places are on this view (set by the Select tool), if any.
    var linkedPdfPage: Int?
    private(set) var tiles: TileLayerController!
    private let previewLayer = CALayer()

    init(index: Int, page: Page) {
        self.index = index
        self.page = page
        super.init(frame: .zero)
        tiles = TileLayerController(host: layer)
        clipsToBounds = true
        backgroundColor = .white
        isOpaque = true
        layer.actions = NoAnimation.actions
        previewLayer.actions = NoAnimation.actions
        previewLayer.contentsGravity = .resize
        layer.addSublayer(previewLayer)
        // Tile layers are added later, so they sit above the preview.
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.frame = bounds
        CATransaction.commit()
    }

    func setPreview(_ image: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.contents = image
        CATransaction.commit()
    }

    func releaseTiles() {
        tiles.removeAll()
    }

    /// `TileLayerController.appendStroke` for this page.
    func appendStroke(
        _ stroke: Stroke,
        layerIndex: Int,
        fromRevision: Int,
        counters: PerfCounters
    ) -> AppendStrokeResult {
        tiles.appendStroke(stroke, page: page, layerIndex: layerIndex, fromRevision: fromRevision, counters: counters)
    }
}
