import CoreGraphics

/// Whole-page previews, 320 px wide, least recently used. Cap 120 and about 60 MB.
/// The page sidebar (later) reads the same store.
public final class PagePreviewStore {
    public static let maxCount = 120
    public static let pixelWidth = 320

    private struct Key: Hashable {
        var page: Int
        var revision: Int
        var structure: Int
    }

    private var images: [Key: CGImage] = [:]
    private var order: [Key] = []
    private var bytes = 0

    public init() {}

    public var count: Int { images.count }

    public func image(page: Int, revision: Int, structure: Int) -> CGImage? {
        let key = Key(page: page, revision: revision, structure: structure)
        guard let image = images[key] else { return nil }
        if let index = order.firstIndex(of: key) {
            order.remove(at: index)
            order.append(key)
        }
        return image
    }

    public func store(page: Int, revision: Int, structure: Int, image: CGImage) {
        let key = Key(page: page, revision: revision, structure: structure)
        if let previous = images.removeValue(forKey: key) {
            bytes -= Self.bytes(of: previous)
            order.removeAll { $0 == key }
        }
        images[key] = image
        order.append(key)
        bytes += Self.bytes(of: image)
        evict()
    }

    public func removeAll() {
        images.removeAll()
        order.removeAll()
        bytes = 0
    }

    /// Memory warning: keep only the pages still on screen.
    public func drop(except pages: Set<Int>) {
        for key in Array(images.keys) where !pages.contains(key.page) {
            if let image = images.removeValue(forKey: key) {
                bytes -= Self.bytes(of: image)
            }
        }
        order.removeAll { images[$0] == nil }
    }

    private func evict() {
        while order.count > Self.maxCount || bytes > PageRasterizer.previewBudgetBytes {
            let oldest = order.removeFirst()
            if let image = images.removeValue(forKey: oldest) {
                bytes -= Self.bytes(of: image)
            }
            if order.isEmpty { break }
        }
    }

    private static func bytes(of image: CGImage) -> Int {
        image.width * image.height * 4
    }
}
