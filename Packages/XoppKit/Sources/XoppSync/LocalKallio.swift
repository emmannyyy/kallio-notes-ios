import Foundation
import KallioKit

/// Reads only what the library needs from a `doc.kallio`: its manifest.
public enum KallioManifestReader {
    /// Nil when the file is not a readable `.kallio`.
    public static func manifest(at url: URL) -> KallioManifest? {
        guard let archive = try? KallioArchive.open(url),
              let data = try? archive.read("manifest.json") else { return nil }
        return try? KallioManifest.parse(data)
    }

    /// True when the file now ends in another save than `base`: someone else wrote it. Appending to,
    /// or compacting from, `base` would drop that save. An unreadable file says false, so that the
    /// writer reports it.
    public static func hasMovedOn(_ url: URL, from base: KallioArchive) -> Bool {
        guard let current = try? KallioArchive.open(url) else { return false }
        return current.commitPoint != base.commitPoint || current.entries != base.entries
    }
}

public enum KallioMigrationResult: Equatable, Sendable {
    /// `doc.kallio` now holds the notebook.
    case migrated
    /// There is nothing to convert (already `.kallio`, or no `doc.xopp`).
    case notNeeded
    /// `doc.xopp` is as it was; keep using it and try again next time.
    case failed(String)
}

private struct KallioMigrationFailure: Error, CustomStringConvertible {
    var description: String
}

/// One migration at a time: two opens of the same notebook must not share `doc.kallio.writing`.
private let kallioMigrationLock = NSLock()

/// The file steps for `.kallio` notebooks. Encoding and checking a `.kallio` are the caller's
/// (closures), so nothing here can change a notebook's content: it only renames files.
extension LocalDirectory {
    public static let legacyBackupLifetime: TimeInterval = 14 * 24 * 60 * 60

    /// Room asked for before a migration. Unknown free space does not block it.
    public static func hasRoomToMigrate(available: Int64?, xoppBytes: Int, pdfBytes: Int) -> Bool {
        guard let available else { return true }
        return available >= 2 * (Int64(xoppBytes) + Int64(pdfBytes)) + 50 * 1024 * 1024
    }

    /// Converts `doc.xopp` to `doc.kallio`. `create` writes the new file at the URL it is given from
    /// the `.xopp` bytes; `verify` throws unless that file holds the same notebook. Only then does the
    /// new file take its real name and `doc.xopp` become `doc.xopp.migrated`.
    ///
    /// Call off the main thread and not on `writer`: the final swap runs on `writer`, so a save or a
    /// download of the same notebook cannot slip between the check and the renames.
    public func migrateToKallio(
        id: String,
        availableBytes: Int64?,
        now: Date = Date(),
        create: (_ xopp: Data, _ writing: URL) throws -> Void,
        verify: (_ xopp: Data, _ written: URL) throws -> Void
    ) -> KallioMigrationResult {
        kallioMigrationLock.lock()
        defer { kallioMigrationLock.unlock() }
        guard documentKind(id: id) == .xopp,
              let xopp = fileURL(id: id, name: LocalNotebookName.document),
              let writing = fileURL(id: id, name: LocalNotebookName.kallioWriting),
              let kallio = fileURL(id: id, name: LocalNotebookName.kallio),
              let backup = fileURL(id: id, name: LocalNotebookName.legacyBackup),
              let background = fileURL(id: id, name: LocalNotebookName.background) else {
            return .notNeeded
        }
        let fm = FileManager.default
        // Left by an interrupted migration. `doc.xopp` is still the notebook.
        try? fm.removeItem(at: writing)
        guard Self.hasRoomToMigrate(
            available: availableBytes,
            xoppBytes: Self.size(of: xopp),
            pdfBytes: Self.size(of: background)
        ) else {
            return .failed("low-space")
        }
        do {
            let data = try readDocument(id: id)
            try autoreleasepool { try create(data, writing) }
            try autoreleasepool { try verify(data, writing) }
            try writer.sync {
                guard try readDocument(id: id) == data else {
                    throw KallioMigrationFailure(description: "doc.xopp changed while converting")
                }
                // `moveItem` refuses to replace a `doc.kallio` that appeared meanwhile.
                try fm.moveItem(at: writing, to: kallio)
                // If this rename fails, both files stay and `doc.kallio` wins.
                if Self.replace(backup, with: xopp) {
                    // The 14 days start now, not when the notebook was last saved.
                    try? fm.setAttributes([.modificationDate: now], ofItemAtPath: backup.path)
                }
            }
            return .migrated
        } catch {
            try? fm.removeItem(at: writing)
            return .failed(String(describing: error))
        }
    }

    /// Writes a downloaded cloud `.xopp`. A `doc.kallio` beside it would win over the newer file,
    /// so it is set aside as `doc.kallio.stale`. Throws if it cannot be, so the caller does not
    /// record the cloud version as the local one. Call on `writer`.
    public func writeSupersedingDocument(id: String, data: Data) throws {
        try writeDocument(id: id, data: data)
        try setAsideKallio(id: id)
    }

    /// True when there was a `doc.kallio` to set aside. An older `.stale` is replaced.
    @discardableResult
    public func setAsideKallio(id: String) throws -> Bool {
        guard let kallio = fileURL(id: id, name: LocalNotebookName.kallio),
              let stale = fileURL(id: id, name: LocalNotebookName.kallioStale) else {
            throw LocalLayoutError.badId
        }
        guard FileManager.default.fileExists(atPath: kallio.path) else { return false }
        guard Self.replace(stale, with: kallio) else {
            throw KallioMigrationFailure(description: "could not set doc.kallio aside")
        }
        return true
    }

    /// Undoes `writeSupersedingDocument` when the download is abandoned: the set-aside `doc.kallio`
    /// returns and the downloaded `doc.xopp` goes. Does nothing unless `doc.kallio` is missing and a
    /// `.stale` exists. Call it only for a notebook that was `.kallio` before that download. Call on
    /// `writer`.
    @discardableResult
    public func restoreSetAsideKallio(id: String) -> Bool {
        guard let kallio = fileURL(id: id, name: LocalNotebookName.kallio),
              let stale = fileURL(id: id, name: LocalNotebookName.kallioStale),
              let xopp = fileURL(id: id, name: LocalNotebookName.document) else { return false }
        let fm = FileManager.default
        guard !fm.fileExists(atPath: kallio.path), fm.fileExists(atPath: stale.path) else { return false }
        // `doc.kallio` first: from this moment it wins, whatever happens next.
        guard Self.replace(kallio, with: stale) else { return false }
        try? fm.removeItem(at: xopp)
        return true
    }

    /// Bookmarks of the notebook's `doc.kallio` as (page index, label), the shape the iPad stored
    /// before `.kallio`. Nil when there is no readable `doc.kallio`.
    public func kallioBookmarks(id: String) -> [(index: Int, label: String)]? {
        guard let url = fileURL(id: id, name: LocalNotebookName.kallio),
              let manifest = KallioManifestReader.manifest(at: url) else { return nil }
        return manifest.pages.enumerated().compactMap { index, page in
            page.bookmark.map { (index: index, label: $0.label) }
        }
    }

    /// Deletes `doc.xopp.migrated` files older than 14 days, in every space, for notebooks whose
    /// `doc.kallio` `opens`.
    public func removeExpiredLegacyBackups(now: Date = Date(), opens: (URL) -> Bool) {
        let fm = FileManager.default
        let spaces = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for space in spaces {
            let folders = (try? fm.contentsOfDirectory(at: space, includingPropertiesForKeys: nil)) ?? []
            for folder in folders {
                let backup = folder.appendingPathComponent(LocalNotebookName.legacyBackup)
                let kallio = folder.appendingPathComponent(LocalNotebookName.kallio)
                guard let attributes = try? fm.attributesOfItem(atPath: backup.path),
                      let modified = attributes[.modificationDate] as? Date,
                      now.timeIntervalSince(modified) > Self.legacyBackupLifetime,
                      fm.fileExists(atPath: kallio.path),
                      opens(kallio) else { continue }
                try? fm.removeItem(at: backup)
            }
        }
    }

    /// Atomic rename over whatever is at `destination`.
    private static func replace(_ destination: URL, with source: URL) -> Bool {
        rename(source.path, destination.path) == 0
    }

    static func size(of url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
    }
}
