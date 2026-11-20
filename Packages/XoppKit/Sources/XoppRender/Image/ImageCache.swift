import CoreGraphics
import Foundation
import XoppCore

/// Decoded images keyed by the image node, and pixmap files keyed by filename.
/// The base64 string is never stored. A hit counts only while the entry still
/// points at that same box (`===`); a recycled address decodes again.
/// Least recently used entries are dropped first.
///
/// Budget is 128 MB so two photos, each downsampled to 3072 px on the long side
/// (about 36 MB), stay resident together. Plan section 2.5's 64 MB was the
/// full-resolution figure and thrashed that pair.
public final class ImageCache: @unchecked Sendable {
    public static let defaultByteBudget = 128 * 1024 * 1024

    public let byteBudget: Int

    private let lock = NSLock()
    private var decodedCount = 0
    private var boxes: [ObjectIdentifier: Entry] = [:]
    private var files: [String: FileEntry] = [:]
    private var order: [Key] = []
    private var cost = 0

    private struct Entry {
        weak var box: ImageBox?
        var decoded: DecodedImage
        var cost: Int
    }

    private struct FileEntry {
        var image: CGImage
        var cost: Int
    }

    private enum Key: Hashable {
        case box(ObjectIdentifier)
        case file(String)
    }

    public init(byteBudget: Int = ImageCache.defaultByteBudget) {
        self.byteBudget = byteBudget
    }

    public var decodes: Int {
        lock.lock()
        defer { lock.unlock() }
        return decodedCount
    }

    public var usedBytes: Int {
        lock.lock()
        defer { lock.unlock() }
        return cost
    }

    public func removeAll() {
        lock.lock()
        boxes.removeAll()
        files.removeAll()
        order.removeAll()
        cost = 0
        lock.unlock()
    }

    func contains(_ box: ImageBox) -> Bool {
        let id = ObjectIdentifier(box)
        lock.lock()
        defer { lock.unlock() }
        return boxes[id]?.box === box
    }

    func decoded(for box: ImageBox) -> DecodedImage? {
        let id = ObjectIdentifier(box)
        let key = Key.box(id)
        lock.lock()
        if let entry = boxes[id] {
            if entry.box === box {
                touch(key)
                let decoded = entry.decoded
                lock.unlock()
                return decoded
            }
            release(key)
        }
        lock.unlock()

        guard let data = box.payload.decodedData(), !data.isEmpty,
              let decoded = ImageDecoder.decode(data) else { return nil }
        let bytes = byteCost(decoded, dataCount: data.count)

        lock.lock()
        defer { lock.unlock() }
        if let entry = boxes[id], entry.box === box {
            touch(key)
            return entry.decoded
        }
        if boxes[id] != nil { release(key) }
        decodedCount += 1
        evict(adding: bytes)
        boxes[id] = Entry(box: box, decoded: decoded, cost: bytes)
        order.append(key)
        cost += bytes
        return decoded
    }

    /// Pixmap backgrounds. The key is the filename the page stores.
    func fileImage(named name: String, data: Data) -> CGImage? {
        let key = Key.file(name)
        lock.lock()
        if let hit = files[name] {
            touch(key)
            lock.unlock()
            return hit.image
        }
        lock.unlock()
        guard let decoded = ImageDecoder.decode(data),
              case .bitmap(let image, _, _) = decoded else { return nil }
        let bytes = max(1, decoded.storageCost)
        lock.lock()
        defer { lock.unlock() }
        if let hit = files[name] {
            touch(key)
            return hit.image
        }
        decodedCount += 1
        evict(adding: bytes)
        files[name] = FileEntry(image: image, cost: bytes)
        order.append(key)
        cost += bytes
        return image
    }

    private func byteCost(_ decoded: DecodedImage, dataCount: Int) -> Int {
        switch decoded {
        case .bitmap:
            return max(1, decoded.storageCost)
        case .pdf:
            return max(1, dataCount)
        }
    }

    private func touch(_ key: Key) {
        if let index = order.firstIndex(of: key) {
            order.remove(at: index)
        }
        order.append(key)
    }

    /// Drops the oldest entries until `bytes` fit. One item larger than the
    /// budget is kept on its own so the next tile does not decode it again.
    private func evict(adding bytes: Int) {
        while cost + bytes > byteBudget, let oldest = order.first {
            order.removeFirst()
            release(oldest)
        }
    }

    private func release(_ key: Key) {
        switch key {
        case .box(let id):
            if let entry = boxes.removeValue(forKey: id) {
                cost -= entry.cost
            }
        case .file(let name):
            if let entry = files.removeValue(forKey: name) {
                cost -= entry.cost
            }
        }
        if cost < 0 { cost = 0 }
    }
}
