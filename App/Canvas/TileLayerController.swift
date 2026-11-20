import QuartzCore
import XoppRender

/// `CALayer`s for the visible tiles. Not a `CATiledLayer`: we place each bitmap ourselves,
/// on whole device pixels, with implicit animations off.
final class TileLayerController {
    struct Spec: Equatable {
        var index: TileIndex
        var region: CGRect
        var pixelWidth: Int
        var pixelHeight: Int
        var scale: Double
        var inMargin: Bool
    }

    final class Record {
        let index: TileIndex
        let layer: CALayer
        var region: CGRect
        var scale: Double
        var imageScale: Double?
        var backdrop: Int?
        var image: CGImage?
        var bytes: Int

        init(index: TileIndex, layer: CALayer, region: CGRect, scale: Double) {
            self.index = index
            self.layer = layer
            self.region = region
            self.scale = scale
            self.bytes = 0
        }
    }

    private let host: CALayer
    private(set) var records: [TileIndex: Record] = [:]

    init(host: CALayer) {
        self.host = host
    }

    var count: Int { records.count }

    var bytes: Int {
        records.values.reduce(0) { $0 + $1.bytes }
    }

    func imageScale(at index: TileIndex) -> Double? {
        records[index]?.imageScale
    }

    /// The tile already shows this scale and this backdrop generation.
    func matches(scale: Double, backdrop: Int, at index: TileIndex) -> Bool {
        guard let record = records[index] else { return false }
        return record.imageScale == scale && record.backdrop == backdrop
    }

    func apply(_ specs: [Spec]) {
        let wanted = Set(specs.map(\.index))
        for index in Array(records.keys) where !wanted.contains(index) {
            records[index]?.layer.removeFromSuperlayer()
            records.removeValue(forKey: index)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for spec in specs {
            let frame = Self.deviceFrame(spec)
            if let record = records[spec.index] {
                record.layer.frame = frame
                record.layer.contentsScale = spec.scale
                record.region = spec.region
                record.scale = spec.scale
                if record.imageScale != spec.scale {
                    record.imageScale = nil
                }
            } else {
                let layer = CALayer()
                layer.actions = NoAnimation.actions
                layer.contentsGravity = .resize
                layer.frame = frame
                layer.contentsScale = spec.scale
                host.addSublayer(layer)
                records[spec.index] = Record(index: spec.index, layer: layer, region: spec.region, scale: spec.scale)
            }
        }
        CATransaction.commit()
    }

    func setImage(_ image: CGImage, scale: Double, at index: TileIndex, backdrop: Int? = nil) {
        guard let record = records[index], abs(record.scale - scale) < 0.0001 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        record.image = image
        record.imageScale = scale
        if let backdrop { record.backdrop = backdrop }
        record.bytes = image.width * image.height * 4
        record.layer.contents = image
        CATransaction.commit()
    }

    /// Tiles whose page rect does not meet `visible`, farthest from `anchor` first.
    func marginRecords(outside visible: CGRect, anchor: CGPoint) -> [Record] {
        records.values
            .filter { !$0.region.intersects(visible) }
            .sorted { lhs, rhs in
                let ld = hypot(lhs.region.midX - anchor.x, lhs.region.midY - anchor.y)
                let rd = hypot(rhs.region.midX - anchor.x, rhs.region.midY - anchor.y)
                return ld > rd
            }
    }

    func remove(_ index: TileIndex) {
        records[index]?.layer.removeFromSuperlayer()
        records.removeValue(forKey: index)
    }

    func removeAll() {
        for record in records.values {
            record.layer.removeFromSuperlayer()
        }
        records.removeAll()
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
}

enum NoAnimation {
    private final class Action: NSObject, CAAction {
        static let shared = Action()
        func run(forKey event: String, object anObject: Any, arguments dict: [AnyHashable: Any]?) {}
    }

    static let actions: [String: CAAction] = [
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
