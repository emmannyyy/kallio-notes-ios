import CoreGraphics
import Foundation
import XoppRender

/// Whole-page PDF bitmaps. 96 MB, least recently used first. A pinned page
/// (mounted, so it can still be on screen) is not evicted.
final class BackdropStore {
    static let budgetBytes = BackdropBudget.limitBytes

    struct Key: Hashable {
        var page: Int
        var scaleKey: Int
    }

    private struct Entry {
        var image: CGImage
        var bytes: Int
        var pinned: Bool
    }

    private let lock = NSLock()
    private var entries: [Key: Entry] = [:]
    private var order: [Key] = []
    private var pinnedPages: Set<Int> = []

    static func scaleKey(_ scale: Double) -> Int {
        Int((scale * 100_000).rounded())
    }

    func setPinnedPages(_ pages: Set<Int>) {
        lock.lock()
        pinnedPages = pages
        for key in entries.keys {
            entries[key]?.pinned = pages.contains(key.page)
        }
        trimLocked()
        lock.unlock()
    }

    func image(page: Int, scaleKey: Int) -> CGImage? {
        let key = Key(page: page, scaleKey: scaleKey)
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[key] else { return nil }
        touchLocked(key)
        return entry.image
    }

    func store(page: Int, scaleKey: Int, image: CGImage) {
        let key = Key(page: page, scaleKey: scaleKey)
        let bytes = image.width * image.height * 4
        lock.lock()
        if entries[key] != nil {
            order.removeAll { $0 == key }
        }
        entries[key] = Entry(image: image, bytes: bytes, pinned: pinnedPages.contains(page))
        order.append(key)
        trimLocked()
        lock.unlock()
    }

    func release(page: Int) {
        lock.lock()
        let keys = entries.keys.filter { $0.page == page }
        for key in keys {
            entries[key] = nil
            order.removeAll { $0 == key }
        }
        lock.unlock()
    }

    func removeAll() {
        lock.lock()
        entries.removeAll()
        order.removeAll()
        lock.unlock()
    }

    private func touchLocked(_ key: Key) {
        order.removeAll { $0 == key }
        order.append(key)
    }

    private func trimLocked() {
        let items = order.map { key in
            BackdropBudget.Item(
                id: "\(key.page).\(key.scaleKey)",
                bytes: entries[key]?.bytes ?? 0,
                pinned: entries[key]?.pinned ?? false
            )
        }
        let drop = Set(BackdropBudget.evictions(items: items, limit: Self.budgetBytes))
        guard !drop.isEmpty else { return }
        order.removeAll { key in
            let id = "\(key.page).\(key.scaleKey)"
            if drop.contains(id) {
                entries[key] = nil
                return true
            }
            return false
        }
    }
}
