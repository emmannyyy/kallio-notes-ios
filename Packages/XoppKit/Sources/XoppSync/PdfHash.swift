import CryptoKit
import Foundation

/// SHA-256 hashing and duplicate-PDF lookup for "Continue your notes / Start a fresh copy".
public enum PdfHash {
    public static func sha256Hex(data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Streams the file in 256 KB chunks so large PDFs do not spike memory.
    public static func sha256Hex(url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk: Data = try autoreleasepool {
                try handle.read(upToCount: 256 * 1024) ?? Data()
            }
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Returns the most recently changed non-trashed notebook matching `hash`.
    public static func findExisting(hash: String, in notebooks: [LocalNotebookMeta]) -> LocalNotebookMeta? {
        guard !hash.isEmpty else { return nil }
        let matches = notebooks.filter { meta in
            meta.trashedAt == nil && meta.pdfHash == hash
        }
        return matches.max { lhs, rhs in
            LocalLayout.isNewer(rhs.updatedAt, than: lhs.updatedAt)
        }
    }
}
