import CoreGraphics
import Foundation

/// Identity of a deep-zoom region bitmap, in thousandths of a page point.
public struct BackdropRegion: Equatable, Hashable, Sendable {
    public var minX: Int
    public var minY: Int
    public var width: Int
    public var height: Int

    public init(_ rect: CGRect) {
        minX = Int((Double(rect.minX) * 1000).rounded())
        minY = Int((Double(rect.minY) * 1000).rounded())
        width = Int((Double(rect.width) * 1000).rounded())
        height = Int((Double(rect.height) * 1000).rounded())
    }

    public var rect: CGRect {
        CGRect(
            x: Double(minX) / 1000,
            y: Double(minY) / 1000,
            width: Double(width) / 1000,
            height: Double(height) / 1000
        )
    }
}

/// One PDF bitmap per page. 96 MB, least recently used first.
/// A pinned page (on screen) is not evicted. `epoch` advances when the store is cleared
/// so a render that started against the previous PDF cannot write into the new one.
public final class BackdropStore {
    public static let budgetBytes = BackdropBudget.limitBytes

    private struct Entry {
        var image: CGImage
        var bytes: Int
        var pinned: Bool
        var scaleKey: Int
        var region: BackdropRegion?
    }

    private let lock = NSLock()
    private var entries: [Int: Entry] = [:]
    /// Oldest first.
    private var order: [Int] = []
    private var pinnedPages: Set<Int> = []
    private var generation = 0

    public init() {}

    /// Read under the lock. Bumped by `removeAll`.
    public var epoch: Int {
        lock.lock()
        defer { lock.unlock() }
        return generation
    }

    public var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    public var totalBytes: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.values.reduce(0) { $0 + $1.bytes }
    }

    public func contains(page: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return entries[page] != nil
    }

    public static func scaleKey(_ scale: Double) -> Int {
        Int((scale * 100_000).rounded())
    }

    public func setPinnedPages(_ pages: Set<Int>) {
        lock.lock()
        pinnedPages = pages
        for page in entries.keys {
            entries[page]?.pinned = pages.contains(page)
        }
        trimLocked()
        lock.unlock()
    }

    /// The page's full-page bitmap at `scaleKey`, or a larger one the caller can scale down.
    /// A region bitmap is not returned here.
    public func image(page: Int, scaleKey: Int) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[page], entry.region == nil else { return nil }
        guard entry.scaleKey == scaleKey || entry.scaleKey > scaleKey else { return nil }
        touchLocked(page)
        return entry.image
    }

    public func regionImage(page: Int, scaleKey: Int, region: BackdropRegion) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[page], entry.region == region, entry.scaleKey == scaleKey else { return nil }
        touchLocked(page)
        return entry.image
    }

    /// A region bitmap at this scale whose rect contains `tile`. Tiles share one draw.
    public func regionCovering(page: Int, scaleKey: Int, tile: CGRect) -> (image: CGImage, rect: CGRect)? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[page], let region = entry.region, entry.scaleKey == scaleKey else { return nil }
        let rect = region.rect
        let pad = 0.51
        guard rect.minX <= tile.minX + pad, rect.minY <= tile.minY + pad,
              rect.maxX + pad >= tile.maxX, rect.maxY + pad >= tile.maxY else { return nil }
        touchLocked(page)
        return (entry.image, rect)
    }

    /// Replaces any bitmap already stored for `page`. A call from a retired generation is ignored.
    public func store(page: Int, scaleKey: Int, image: CGImage, region: BackdropRegion? = nil, epoch: Int) {
        let bytes = image.width * image.height * 4
        lock.lock()
        guard epoch == generation else {
            lock.unlock()
            return
        }
        if entries[page] != nil {
            order.removeAll { $0 == page }
        }
        entries[page] = Entry(
            image: image,
            bytes: bytes,
            pinned: pinnedPages.contains(page),
            scaleKey: scaleKey,
            region: region
        )
        order.append(page)
        trimLocked()
        lock.unlock()
    }

    public func release(page: Int) {
        lock.lock()
        entries[page] = nil
        order.removeAll { $0 == page }
        lock.unlock()
    }

    public func removeAll() {
        lock.lock()
        entries.removeAll()
        order.removeAll()
        generation += 1
        lock.unlock()
    }

    private func touchLocked(_ page: Int) {
        order.removeAll { $0 == page }
        order.append(page)
    }

    private func trimLocked() {
        let items = order.map { page in
            BackdropBudget.Item(
                id: "\(page)",
                bytes: entries[page]?.bytes ?? 0,
                pinned: entries[page]?.pinned ?? false
            )
        }
        let drop = Set(BackdropBudget.evictions(items: items, limit: Self.budgetBytes))
        guard !drop.isEmpty else { return }
        order.removeAll { page in
            if drop.contains("\(page)") {
                entries[page] = nil
                return true
            }
            return false
        }
    }
}
