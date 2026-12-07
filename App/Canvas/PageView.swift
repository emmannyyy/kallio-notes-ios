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

    /// Draw `stroke` onto each visible tile it crosses: old image plus the stroke, clipped to the ink box.
    /// Only a tile whose bitmap is still `fromRevision` may be updated or stamped. `fromRevision` is the
    /// page revision from before this stroke was inserted (an empty page bumps twice).
    /// The caller wraps this in the pen-up transaction (`transaction: false` on each image swap).
    func appendStroke(
        _ stroke: Stroke,
        layerIndex: Int,
        fromRevision: Int,
        counters: PerfCounters
    ) -> AppendStrokeResult {
        let revision = page.revision
        let records = Array(tiles.records.values)
        let crossed = records.filter { record in
            record.scale > 0 && StrokeCull.intersects(stroke, region: record.region, scale: record.scale)
        }
        let crossedIndexes = Set(crossed.map(\.index))
        if records.isEmpty {
            return AppendStrokeResult(committed: false, tileCount: 0, missed: [], needsTiles: true)
        }
        guard canAppendStroke(page, layerIndex: layerIndex, stroke) else {
            tiles.stampRevision(revision, from: fromRevision, except: crossedIndexes)
            return AppendStrokeResult(committed: false, tileCount: 0, missed: crossed.map(\.index))
        }
        if crossed.isEmpty {
            tiles.stampRevision(revision, from: fromRevision, except: [])
            counters.addIncrementalCommit()
            counters.noteCommitTiles(0)
            return AppendStrokeResult(committed: true, tileCount: 0, missed: [])
        }
        var updates: [(TileIndex, CGImage, Double)] = []
        var missed: [TileIndex] = []
        for record in crossed {
            guard let image = record.image,
                  record.imageRevision == fromRevision,
                  let shown = record.imageScale,
                  abs(shown - record.scale) < 0.0001 else {
                missed.append(record.index)
                continue
            }
            guard let updated = appendStrokeImage(base: image, stroke: stroke, region: record.region, scale: record.scale) else {
                missed.append(record.index)
                continue
            }
            updates.append((record.index, updated, record.scale))
        }
        if !missed.isEmpty {
            var skip = Set(missed)
            for update in updates { skip.insert(update.0) }
            tiles.stampRevision(revision, from: fromRevision, except: skip)
            return AppendStrokeResult(committed: false, tileCount: 0, missed: missed)
        }
        for (index, image, scale) in updates {
            tiles.setImage(image, scale: scale, at: index, revision: revision, transaction: false)
        }
        tiles.stampRevision(revision, from: fromRevision, except: [])
        counters.addIncrementalCommit()
        counters.noteCommitTiles(updates.count)
        return AppendStrokeResult(committed: true, tileCount: updates.count, missed: [])
    }
}

struct AppendStrokeResult {
    var committed: Bool
    var tileCount: Int
    var missed: [TileIndex]
    /// No tile records existed under the stroke. The overlay stays until a settled sync paints them.
    var needsTiles: Bool = false
}
