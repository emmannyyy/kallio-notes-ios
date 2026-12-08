import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import KallioKit
import XoppCore

/// The three interchange types a `.kallio` asset may have (spec §3.5).
enum KallioAssetKind {
    case pdf
    case png
    case jpeg

    var type: String {
        switch self {
        case .pdf: return "application/pdf"
        case .png: return "image/png"
        case .jpeg: return "image/jpeg"
        }
    }

    var fileExtension: String {
        switch self {
        case .pdf: return "pdf"
        case .png: return "png"
        case .jpeg: return "jpg"
        }
    }

    func path(_ key: String) -> String {
        "assets/\(key).\(fileExtension)"
    }

    /// By the first bytes; nil for anything that is not PDF, PNG or JPEG.
    static func sniff(_ data: Data) -> KallioAssetKind? {
        let head = [UInt8](data.prefix(4))
        if head == [0x89, 0x50, 0x4E, 0x47] { return .png }
        if head.count >= 3, head[0] == 0xFF, head[1] == 0xD8, head[2] == 0xFF { return .jpeg }
        if head == Array("%PDF".utf8) { return .pdf }
        return nil
    }
}

enum KallioHash {
    static func hex(_ digest: SHA256.Digest) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var out: [UInt8] = []
        out.reserveCapacity(64)
        for byte in digest {
            out.append(digits[Int(byte >> 4)])
            out.append(digits[Int(byte & 0x0F)])
        }
        return String(decoding: out, as: UTF8.self)
    }

    static func sha256(_ data: Data) -> String {
        hex(SHA256.hash(data: data))
    }

    /// Streams the file in 256 KB pieces, so a large PDF is never held in memory.
    static func sha256(contentsOf url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        var done = false
        while !done {
            try autoreleasepool {
                if let chunk = try handle.read(upToCount: 256 * 1024), !chunk.isEmpty {
                    hasher.update(data: chunk)
                } else {
                    done = true
                }
            }
        }
        return hex(hasher.finalize())
    }
}

/// Any picture ImageIO can read, as PNG with its EXIF orientation applied (spec §4: image space is
/// the natural size after orientation). Nil when the bytes are not a picture.
func kallioPngData(converting data: Data) -> Data? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          CGImageSourceGetCount(source) > 0 else { return nil }
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    let orientation = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
    let image: CGImage?
    if orientation == 1 {
        image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    } else {
        let width = (properties?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let height = (properties?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        ]
        image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
    guard let image else { return nil }
    let out = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else {
        return nil
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return out as Data
}

/// The bytes to store for a picture payload: kept when already an interchange type, else PNG.
/// Nil when they are neither.
func kallioInterchangeBytes(_ data: Data) -> (data: Data, kind: KallioAssetKind)? {
    if let kind = KallioAssetKind.sniff(data) { return (data, kind) }
    guard let png = kallioPngData(converting: data) else { return nil }
    return (png, .png)
}

/// Hash caches for one notebook session. Used on the main thread and on the save queue.
final class KallioAssetStore: @unchecked Sendable {
    private struct PdfIdentity: Hashable {
        var path: String
        var size: Int
        var modified: Date
    }

    private let lock = NSLock()
    /// The payload is kept alive so its address cannot be reused by another one.
    private var payloadKeys: [ObjectIdentifier: (payload: PayloadRef, key: String)] = [:]
    private var pdfKeys: [PdfIdentity: String] = [:]
    /// Every asset this session has seen, listed or not any more, so a restored page can list it again.
    private var assets: [String: KAsset] = [:]

    func key(for payload: PayloadRef) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return payloadKeys[ObjectIdentifier(payload)]?.key
    }

    func remember(_ payload: PayloadRef, key: String) {
        lock.lock()
        defer { lock.unlock() }
        payloadKeys[ObjectIdentifier(payload)] = (payload, key)
    }

    func asset(_ key: String) -> KAsset? {
        lock.lock()
        defer { lock.unlock() }
        return assets[key]
    }

    func register(_ asset: KAsset, key: String) {
        lock.lock()
        defer { lock.unlock() }
        assets[key] = asset
    }

    private static func identity(_ url: URL) throws -> PdfIdentity {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return PdfIdentity(
            path: url.standardizedFileURL.path,
            size: (attributes[.size] as? NSNumber)?.intValue ?? 0,
            modified: attributes[.modificationDate] as? Date ?? .distantPast
        )
    }

    /// SHA-256 and size of a PDF file, hashed again only when its path, size or date changed.
    func pdfKey(_ url: URL) throws -> (key: String, size: Int) {
        let identity = try Self.identity(url)
        lock.lock()
        let cached = pdfKeys[identity]
        lock.unlock()
        if let cached { return (cached, identity.size) }
        let key = try KallioHash.sha256(contentsOf: url)
        lock.lock()
        pdfKeys[identity] = key
        lock.unlock()
        return (key, identity.size)
    }

    /// Records the key of a file whose bytes are already known (an extracted PDF).
    func rememberPdf(_ url: URL, key: String) {
        guard let identity = try? Self.identity(url) else { return }
        lock.lock()
        defer { lock.unlock() }
        pdfKeys[identity] = key
    }
}

/// Where entries are read from. What a save removes (a deleted page, an unused asset) stays readable,
/// so undo can bring it back: a removed page is kept in memory (it is small), and a removed asset is
/// read from the archive it was last in, which stays valid because saves only append. Thread-safe.
final class KallioEntrySource: @unchecked Sendable {
    private let lock = NSLock()
    private var current: KallioArchive?
    private var removedPages: [String: Data] = [:]
    private var retiredAssets: [String: KallioArchive] = [:]
    private var prefetched: [String: KPageContent] = [:]
    private let queue = DispatchQueue(label: "kallio.prefetch", qos: .utility)

    init(_ archive: KallioArchive?) {
        current = archive
    }

    func read(_ name: String) throws -> Data {
        lock.lock()
        var archive = current
        if current?.entry(name) == nil {
            if let data = removedPages[name] {
                lock.unlock()
                return data
            }
            archive = retiredAssets[name] ?? current
        }
        lock.unlock()
        guard let archive else { throw KallioZipError.missingEntry(name) }
        return try archive.read(name)
    }

    /// Switches to a newer archive.
    func install(_ archive: KallioArchive) {
        lock.lock()
        defer { lock.unlock() }
        if let old = current {
            for entry in old.entries where archive.entry(entry.name) == nil {
                if entry.name.hasPrefix("pages/") {
                    // A damaged entry cannot be read, and is not kept.
                    removedPages[entry.name] = try? old.read(entry.name)
                } else if entry.name.hasPrefix("assets/") {
                    retiredAssets[entry.name] = old
                }
            }
        }
        current = archive
        prefetched = [:]
    }

    func prefetch(_ names: [String]) {
        guard !names.isEmpty else { return }
        queue.async { [self] in
            for name in names {
                lock.lock()
                let done = prefetched[name] != nil
                lock.unlock()
                // A failure is not stored: the page's own load reads again and reports it.
                guard !done, let data = try? read(name),
                      let content = try? KallioPageCodec.decode(data) else { continue }
                lock.lock()
                prefetched[name] = content
                lock.unlock()
            }
        }
    }

    func takePrefetched(_ name: String) -> KPageContent? {
        lock.lock()
        defer { lock.unlock() }
        return prefetched.removeValue(forKey: name)
    }
}
