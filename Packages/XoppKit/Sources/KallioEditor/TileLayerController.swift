import Foundation
import QuartzCore
import XoppRender

/// `CALayer`s for the visible tiles. Not a `CATiledLayer`: we place each bitmap ourselves,
/// on whole device pixels, with implicit animations off.
public final class TileLayerController {
    public struct Spec: Equatable {
        public var index: TileIndex
        public var region: CGRect
        public var pixelWidth: Int
        public var pixelHeight: Int
        public var scale: Double
        public var inMargin: Bool

        public init(index: TileIndex, region: CGRect, pixelWidth: Int, pixelHeight: Int, scale: Double, inMargin: Bool) {
            self.index = index
            self.region = region
            self.pixelWidth = pixelWidth
            self.pixelHeight = pixelHeight
            self.scale = scale
            self.inMargin = inMargin
        }
    }

    public final class Record {
        public let index: TileIndex
        public let layer: CALayer
        public internal(set) var region: CGRect
        public internal(set) var scale: Double
        public internal(set) var imageScale: Double?
        public internal(set) var backdrop: Int?
        /// Page revision this bitmap belongs to. Nil until a render or an append stamps it.
        public var imageRevision: Int?
        public internal(set) var image: CGImage?
        public internal(set) var bytes: Int
        public internal(set) var inMargin: Bool

        init(index: TileIndex, layer: CALayer, region: CGRect, scale: Double, inMargin: Bool) {
            self.index = index
            self.layer = layer
            self.region = region
            self.scale = scale
            self.bytes = 0
            self.inMargin = inMargin
        }
    }

    private let host: CALayer
    /// Tiles at the current scale. The same index is a different page rect after a zoom.
    public private(set) var records: [TileIndex: Record] = [:]
    /// The previous scale, frames left where they were, drawn under the new tiles.
    /// One generation only. Counted in `bytes` so the budget can drop them.
    private var stale: [Record] = []

    public init(host: CALayer) {
        self.host = host
    }

    /// Live generation only. Stale tiles are extra coverage, not part of the tile limit.
    public var count: Int { records.count }

    public var bytes: Int {
        records.values.reduce(0) { $0 + $1.bytes } + stale.reduce(0) { $0 + $1.bytes }
    }

    public var readyImageScales: [Double] {
        records.values.compactMap(\.imageScale)
    }

    public func imageScale(at index: TileIndex) -> Double? {
        records[index]?.imageScale
    }

    /// The tile already shows this scale, backdrop and page revision.
    public func matches(scale: Double, backdrop: Int, revision: Int, at index: TileIndex) -> Bool {
        guard let record = records[index], record.image != nil, record.imageRevision == revision else { return false }
        guard let shown = record.imageScale, abs(shown - scale) < 0.0001 else { return false }
        return record.backdrop == backdrop
    }

    /// Stamp `revision` on tiles that still show `previous`. A tile from an older render is left
    /// alone, so a later append cannot treat it as current.
    public func stampRevision(_ revision: Int, from previous: Int, except skipped: Set<TileIndex>) {
        for (index, record) in records where !skipped.contains(index) {
            guard record.image != nil, record.imageRevision == previous else { continue }
            guard let shown = record.imageScale, abs(shown - record.scale) < 0.0001 else { continue }
            record.imageRevision = revision
        }
    }

    public func apply(_ specs: [Spec]) {
        let incoming = specs.first?.scale
        let scaleChanged = incoming.map { scale in
            records.values.contains { abs($0.scale - scale) > 0.0001 }
        } ?? false
        if scaleChanged {
            dropStale()
            stale = Array(records.values)
            records.removeAll(keepingCapacity: true)
        } else {
            let wanted = Set(specs.map(\.index))
            for index in Array(records.keys) where !wanted.contains(index) {
                records[index]?.layer.removeFromSuperlayer()
                records.removeValue(forKey: index)
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for spec in specs {
            let frame = Self.deviceFrame(spec)
            if let record = records[spec.index] {
                // A whiteboard edge tile that was cut short at the page edge grows with the
                // page. Its bitmap no longer covers the region, so it is painted again.
                let oldRegion = record.region
                let resized = abs(oldRegion.width - spec.region.width) > 0.0001
                    || abs(oldRegion.height - spec.region.height) > 0.0001
                record.layer.frame = frame
                record.layer.contentsScale = spec.scale
                record.region = spec.region
                record.scale = spec.scale
                record.inMargin = spec.inMargin
                if resized {
                    // Not current any more, so it is painted again. Until then the old bitmap
                    // stays at its true size (contentsRect past the unit square extends the
                    // edge pixels, which are paper), so the ink there does not flash white.
                    record.imageScale = nil
                    record.imageRevision = nil
                    record.image = nil
                    if record.layer.contents != nil, spec.region.width > 0, spec.region.height > 0 {
                        record.layer.contentsRect = CGRect(
                            x: 0,
                            y: 0,
                            width: spec.region.width / max(oldRegion.width, 0.0001),
                            height: spec.region.height / max(oldRegion.height, 0.0001)
                        )
                    }
                } else if let shown = record.imageScale, abs(shown - spec.scale) > 0.0001 {
                    record.imageScale = nil
                    record.image = nil
                    record.bytes = 0
                    record.layer.contents = nil
                }
            } else {
                let layer = CALayer()
                layer.actions = NoAnimation.actions
                layer.contentsGravity = .resize
                layer.frame = frame
                layer.contentsScale = spec.scale
                host.addSublayer(layer)
                records[spec.index] = Record(
                    index: spec.index,
                    layer: layer,
                    region: spec.region,
                    scale: spec.scale,
                    inMargin: spec.inMargin
                )
            }
        }
        CATransaction.commit()
    }

    public func setImage(
        _ image: CGImage,
        scale: Double,
        at index: TileIndex,
        backdrop: Int? = nil,
        revision: Int? = nil,
        transaction: Bool = true
    ) {
        guard let record = records[index], abs(record.scale - scale) < 0.0001 else { return }
        let apply = {
            record.image = image
            record.imageScale = scale
            if let backdrop { record.backdrop = backdrop }
            if let revision { record.imageRevision = revision }
            record.bytes = image.width * image.height * 4
            record.layer.contents = image
            record.layer.contentsRect = CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        if transaction {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            apply()
            CATransaction.commit()
        } else {
            apply()
        }
        dropStaleIfCovered()
    }

    /// Farthest first: stale tiles outside the viewport, then live margin tiles, then stale
    /// tiles that still cover the page. `remove(_:)` deletes that record, not the live tile
    /// that reused its index.
    public func recordsToEvict(outside visible: CGRect, anchor: CGPoint) -> [Record] {
        func distance(_ record: Record) -> CGFloat {
            hypot(record.region.midX - anchor.x, record.region.midY - anchor.y)
        }
        let staleOutside = stale.filter { !$0.region.intersects(visible) }.sorted { distance($0) > distance($1) }
        let margin = records.values.filter { !$0.region.intersects(visible) }.sorted { distance($0) > distance($1) }
        let staleInside = stale.filter { $0.region.intersects(visible) }.sorted { distance($0) > distance($1) }
        return staleOutside + margin + staleInside
    }

    public func remove(_ record: Record) {
        if let index = stale.firstIndex(where: { $0 === record }) {
            record.layer.removeFromSuperlayer()
            stale.remove(at: index)
            return
        }
        if records[record.index] === record {
            record.layer.removeFromSuperlayer()
            records.removeValue(forKey: record.index)
        }
    }

    public func removeAll() {
        for record in records.values {
            record.layer.removeFromSuperlayer()
        }
        records.removeAll()
        dropStale()
    }

    /// Origin and size land on device pixels at `scale` pixels per page point.
    static func deviceFrame(_ spec: Spec) -> CGRect {
        let scale = CGFloat(spec.scale)
        guard scale > 0 else {
            return spec.region
        }
        return CGRect(
            x: (spec.region.minX * scale).rounded() / scale,
            y: (spec.region.minY * scale).rounded() / scale,
            width: CGFloat(spec.pixelWidth) / scale,
            height: CGFloat(spec.pixelHeight) / scale
        )
    }

    /// Once every tile that covers the viewport has a bitmap at this scale, the old
    /// generation is no longer visible underneath.
    private func dropStaleIfCovered() {
        guard !stale.isEmpty else { return }
        let covering = records.values.filter { !$0.inMargin }
        guard !covering.isEmpty else { return }
        let ready = covering.allSatisfy { record in
            guard let imageScale = record.imageScale else { return false }
            return abs(imageScale - record.scale) < 0.0001
        }
        if ready { dropStale() }
    }

    private func dropStale() {
        for record in stale {
            record.layer.removeFromSuperlayer()
        }
        stale.removeAll()
    }
}

/// Layer actions that switch every implicit animation off.
public enum NoAnimation {
    private final class Action: NSObject, CAAction {
        static let shared = Action()
        func run(forKey event: String, object anObject: Any, arguments dict: [AnyHashable: Any]?) {}
    }

    public static let actions: [String: CAAction] = [
        "contents": Action.shared,
        "bounds": Action.shared,
        "position": Action.shared,
        "frame": Action.shared,
        "opacity": Action.shared,
        "hidden": Action.shared,
        "sublayers": Action.shared,
        "onOrderIn": Action.shared,
        "onOrderOut": Action.shared,
    ]
}
