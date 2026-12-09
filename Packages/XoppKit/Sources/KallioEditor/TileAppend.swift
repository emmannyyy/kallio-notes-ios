import CoreGraphics
import XoppCore
import XoppRender

/// What `TileLayerController.appendStroke` did.
public struct AppendStrokeResult {
    public var committed: Bool
    public var tileCount: Int
    public var missed: [TileIndex]
    /// No tile records existed under the stroke. The overlay stays until a settled sync paints them.
    public var needsTiles: Bool

    public init(committed: Bool, tileCount: Int, missed: [TileIndex], needsTiles: Bool = false) {
        self.committed = committed
        self.tileCount = tileCount
        self.missed = missed
        self.needsTiles = needsTiles
    }
}

extension TileLayerController {
    /// The pen-up path. Draw `stroke` onto each tile of `page` it crosses: old image plus the stroke,
    /// clipped to the ink box. It is a no-op unless this stroke would be painted last.
    /// Only a tile whose bitmap is still `fromRevision` may be updated or stamped. `fromRevision` is the
    /// page revision from before this stroke was inserted (an empty page bumps twice).
    /// The caller wraps this in the pen-up transaction (`transaction: false` on each image swap).
    public func appendStroke(
        _ stroke: Stroke,
        page: Page,
        layerIndex: Int,
        fromRevision: Int,
        counters: PerfCounters
    ) -> AppendStrokeResult {
        let revision = page.revision
        let records = Array(self.records.values)
        let crossed = records.filter { record in
            record.scale > 0 && StrokeCull.intersects(stroke, region: record.region, scale: record.scale)
        }
        let crossedIndexes = Set(crossed.map(\.index))
        if records.isEmpty {
            return AppendStrokeResult(committed: false, tileCount: 0, missed: [], needsTiles: true)
        }
        guard canAppendStroke(page, layerIndex: layerIndex, stroke) else {
            stampRevision(revision, from: fromRevision, except: crossedIndexes)
            return AppendStrokeResult(committed: false, tileCount: 0, missed: crossed.map(\.index))
        }
        if crossed.isEmpty {
            stampRevision(revision, from: fromRevision, except: [])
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
            stampRevision(revision, from: fromRevision, except: skip)
            // The updated bitmaps are not installed, so every crossed tile still lacks the stroke:
            // the caller must paint (or wait for) all of them, not only the ones that failed.
            return AppendStrokeResult(committed: false, tileCount: 0, missed: crossed.map(\.index))
        }
        for (index, image, scale) in updates {
            setImage(image, scale: scale, at: index, revision: revision, transaction: false)
        }
        stampRevision(revision, from: fromRevision, except: [])
        counters.addIncrementalCommit()
        counters.noteCommitTiles(updates.count)
        return AppendStrokeResult(committed: true, tileCount: updates.count, missed: [])
    }
}
