import Foundation
import KallioKit

extension KallioNotebook {
    /// Writes a whole copy of the notebook to `destination` with no dead bytes (spec §5.1), ready
    /// to be sent: `mimetype` first, then the manifest, the pages and everything else in the §5.1
    /// order. This is what "Save a copy" and "Share" hand out. The notebook's own file is only
    /// read, never written or replaced (`planCompact` is the one that rewrites a file in place).
    public func writeCompactCopy(to destination: URL) throws {
        try writeCompactCopy(to: destination, notebookId: nil, title: nil)
    }

    /// As above. `notebookId` and/or `title`, when given, replace the manifest's `id` and `title`,
    /// for a copy that becomes a separate notebook ("Save a copy" or duplicate-id import).
    /// Every other manifest byte is kept, unknown keys included (spec §7).
    ///
    /// Live entries copy raw compressed bytes without decompressing or re-deflating, so large PDFs
    /// never buffer uncompressed in RAM and damaged `.kpage` entries keep their raw bytes intact
    /// (spec §5.4, §8).
    public func writeCompactCopy(to destination: URL, notebookId: String?, title: String? = nil) throws {
        guard destination.standardizedFileURL != url.standardizedFileURL else {
            throw KallioZipError.io("a compact copy cannot replace the notebook itself")
        }
        guard archive.entry("mimetype") != nil else {
            throw KallioOpenError.damaged("the notebook has no mimetype entry")
        }
        guard let manifestEntry = archive.entry("manifest.json") else {
            throw KallioOpenError.damaged("manifest.json cannot be read")
        }
        var replace: [String: KallioZipItem] = [:]
        let newId = notebookId.flatMap { $0.isEmpty ? nil : $0 }
        if newId != nil || title != nil {
            guard let manifestData = try? archive.read("manifest.json") else {
                throw KallioOpenError.damaged("manifest.json cannot be read")
            }
            let updated = try manifestJSONUpdated(manifestData, id: newId, title: title)
            replace["manifest.json"] = KallioZipItem(
                name: "manifest.json",
                data: updated,
                method: manifestEntry.method
            )
        }
        let order = kallioEntryOrder(manifest, names: archive.entries.map(\.name))
        try KallioZipWriter.compactCopy(to: destination, base: archive, replace: replace, order: order)
    }

    /// `manifest.json` with only top-level `id` and/or `title` replaced. A manifest that would not
    /// read back as an object is refused here rather than written out as something else.
    private func manifestJSONUpdated(_ data: Data, id: String?, title: String?) throws -> Data {
        guard var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw KallioOpenError.damaged("manifest.json is not an object")
        }
        if let id { root["id"] = id.lowercased() }
        if let title { root["title"] = title }
        guard let out = try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys]) else {
            throw KallioOpenError.damaged("manifest.json could not be written")
        }
        return out
    }
}
