import Foundation
import KallioKit

extension KallioNotebook {
    /// Writes a whole copy of the notebook to `destination` with no dead bytes (spec §5.1), ready
    /// to be sent: `mimetype` first, then the manifest, the pages and everything else in the §5.1
    /// order. This is what "Save a copy" and "Share" hand out. The notebook's own file is only
    /// read, never written or replaced (`planCompact` is the one that rewrites a file in place).
    public func writeCompactCopy(to destination: URL) throws {
        try writeCompactCopy(to: destination, notebookId: nil)
    }

    /// As above. `notebookId`, when given, replaces the manifest's id, for a copy that must become
    /// a separate notebook: an import whose file already belongs to a notebook in the library.
    /// Every other manifest byte is kept, unknown keys included (spec §7).
    ///
    /// An entry that cannot be read back (a damaged page, spec §8) is left out rather than failing
    /// the whole copy: a backup of a notebook with one bad page still holds every other page.
    public func writeCompactCopy(to destination: URL, notebookId: String?) throws {
        guard destination.standardizedFileURL != url.standardizedFileURL else {
            throw KallioZipError.io("a compact copy cannot replace the notebook itself")
        }
        var items: [KallioZipItem] = []
        for name in kallioEntryOrder(manifest, names: archive.entries.map(\.name)) {
            guard let entry = archive.entry(name) else { continue }
            if name == "mimetype" {
                items.append(KallioZipItem(name: name, data: try archive.read(name), method: .stored))
                continue
            }
            guard let data = try? archive.read(name) else {
                if name == "manifest.json" { throw KallioOpenError.damaged("manifest.json cannot be read") }
                continue
            }
            var kept = data
            if name == "manifest.json", let notebookId, !notebookId.isEmpty {
                kept = try manifestJSONRenamed(data, to: notebookId)
            }
            items.append(KallioZipItem(name: name, data: kept, method: entry.method))
        }
        guard items.first?.name == "mimetype" else {
            throw KallioOpenError.damaged("the notebook has no mimetype entry")
        }
        _ = try KallioZipWriter.writeNew(items, to: destination)
    }

    /// `manifest.json` with only the top-level `id` replaced. A manifest that would not read back
    /// as an object is refused here rather than written out as something else.
    private func manifestJSONRenamed(_ data: Data, to id: String) throws -> Data {
        guard var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw KallioOpenError.damaged("manifest.json is not an object")
        }
        root["id"] = id.lowercased()
        guard let out = try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys]) else {
            throw KallioOpenError.damaged("manifest.json could not be written")
        }
        return out
    }
}
