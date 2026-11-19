import UIKit
import XoppCore
import XoppRender

/// One page: a small preview underneath, then 512 px tiles at the current zoom.
/// `appendStroke` is the pen-up path M1d will call. It is a no-op unless this stroke
/// would be painted last, and it swaps the new bitmaps inside one disabled transaction.
final class PageView: UIView {
    let index: Int
    let page: Page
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

    /// Draw `stroke` onto each visible tile it crosses: old image plus the stroke.
    /// Returns false when a full tile render is required instead (the stroke is not last,
    /// or a tile it crosses has no current image).
    @discardableResult
    func appendStroke(_ stroke: Stroke, layerIndex: Int, counters: PerfCounters) -> Bool {
        guard canAppendStroke(page, layerIndex: layerIndex, stroke) else { return false }
        let records = Array(tiles.records.values)
        guard let scale = records.first?.scale, scale > 0 else { return true }
        var updates: [(TileIndex, CGImage)] = []
        for record in records {
            guard StrokeCull.intersects(stroke, region: record.region, scale: scale) else { continue }
            guard let image = record.image, record.imageScale == scale else { return false }
            guard let updated = appendStrokeImage(base: image, stroke: stroke, region: record.region, scale: scale) else {
                return false
            }
            updates.append((record.index, updated))
        }
        guard !updates.isEmpty else { return true }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, image) in updates {
            tiles.setImage(image, scale: scale, at: index)
        }
        CATransaction.commit()
        counters.addIncrementalCommit()
        return true
    }
}
