import CoreGraphics
import Foundation
import XoppCore

/// Decoded images keyed by the image node. The base64 string is never stored.
/// Budget matches plan section 2.5: 64 MB of decoded pixels, oldest dropped first.
public final class ImageCache: @unchecked Sendable {
    public let byteBudget: Int
    public private(set) var decodes = 0

    private let lock = NSLock()
    private var images: [ObjectIdentifier: CGImage] = [:]
    private var order: [ObjectIdentifier] = []
    private var cost = 0

    public init(byteBudget: Int = 64 * 1024 * 1024) {
        self.byteBudget = byteBudget
    }

    public func image(for box: ImageBox) -> CGImage? {
        let key = ObjectIdentifier(box)
        lock.lock()
        if let hit = images[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        guard let decoded = ImageDecoder.decode(box) else { return nil }
        let bytes = decoded.width * decoded.height * 4
        lock.lock()
        defer { lock.unlock() }
        if let existing = images[key] { return existing }
        decodes += 1
        while cost + bytes > byteBudget, let oldest = order.first {
            order.removeFirst()
            if let dropped = images.removeValue(forKey: oldest) {
                cost -= dropped.width * dropped.height * 4
            }
        }
        images[key] = decoded
        order.append(key)
        cost += bytes
        return decoded
    }
}
