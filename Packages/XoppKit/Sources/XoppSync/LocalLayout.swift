import Foundation
import KallioKit

public enum LocalNotebookName {
    public static let document = "doc.xopp"
    public static let background = "background.pdf"
    public static let incoming = "incoming.pdf"
    public static let meta = "meta.json"
    public static let thumbnail = "thumb.png"
    /// Temp file in the notebook directory. `replaceItemAt` renames it over `doc.xopp`.
    public static let writing = "doc.xopp.writing"
    /// Queued cloud save. Lives in the notebook folder so deleting the folder deletes the queue entry.
    public static let pending = "pending.json"
    /// The library format. Wins over `doc.xopp` when a folder has both (`LocalDirectory.documentKind`).
    public static let kallio = "doc.kallio"
    /// A migration being written and checked. Never read as a notebook.
    public static let kallioWriting = "doc.kallio.writing"
    /// The `doc.xopp` a migration replaced, kept for 14 days.
    public static let legacyBackup = "doc.xopp.migrated"
    /// A `doc.kallio` set aside because a newer cloud `.xopp` was written beside it.
    public static let kallioStale = "doc.kallio.stale"
    /// A `background.pdf` that differed from the notebook's own PDF and was replaced by it.
    public static let replacedBackground = "background.pdf.replaced"
}

/// Which file holds a notebook's pages.
public enum LocalDocumentKind: Equatable, Sendable {
    case kallio
    case xopp
}

/// Unsigned notebooks live here. A signed-in account uses its user id as the folder name.
public enum LibrarySpace {
    public static let local = "local"
}

/// `Application Support/Notebooks` is the real library. UI tests use
/// `Application Support/UITest/Notebooks` and may reset only that folder.
public enum LibraryRoots {
    public static let realFolderName = "Notebooks"
    public static let uiTestFolderName = "UITest"

    public static func notebooksRoot(applicationSupport: URL, uiTest: Bool) -> URL {
        if uiTest {
            return applicationSupport
                .appendingPathComponent(uiTestFolderName, isDirectory: true)
                .appendingPathComponent(realFolderName, isDirectory: true)
        }
        return applicationSupport.appendingPathComponent(realFolderName, isDirectory: true)
    }

    /// `-xwResetLibrary` may delete only the UI-test library. The real `Notebooks` folder is never a target.
    public static func resetTarget(activeRoot: URL, realRoot: URL) -> URL? {
        let active = activeRoot.standardizedFileURL.resolvingSymlinksInPath()
        let real = realRoot.standardizedFileURL.resolvingSymlinksInPath()
        guard active.path != real.path else { return nil }
        guard active.lastPathComponent == realFolderName,
              active.deletingLastPathComponent().lastPathComponent == uiTestFolderName else {
            return nil
        }
        return active
    }

    /// Deletes the active root when it is the UI-test library. Returns false when the call is a no-op.
    @discardableResult
    public static func resetIfTestRoot(activeRoot: URL, realRoot: URL) -> Bool {
        guard let target = resetTarget(activeRoot: activeRoot, realRoot: realRoot) else { return false }
        if FileManager.default.fileExists(atPath: target.path) {
            try? FileManager.default.removeItem(at: target)
        }
        return true
    }
}

public enum ImportGuard {
    public static let maxCompressedBytes = 250 * 1024 * 1024

    /// Nil when the file may be read. `availableBytes` nil means the volume did not report free space.
    public static func message(
        byteCount: Int,
        availableBytes: Int64?,
        extraBytes: Int = 0,
        tooLarge: String = "That notebook is too large to open on this iPad."
    ) -> String? {
        if byteCount > maxCompressedBytes {
            return tooLarge
        }
        let needed = Int64(byteCount) + Int64(max(0, extraBytes))
        if let availableBytes, needed > availableBytes {
            return "This iPad does not have enough free space to open that file."
        }
        return nil
    }
}

public enum ImportCleanup {
    /// "Open in" copies land in Documents/Inbox. Picker copies and our own staging land in tmp.
    public static func isDisposable(path: String, inbox: String, temporary: String) -> Bool {
        let file = URL(fileURLWithPath: path).standardizedFileURL.path
        let inboxPath = Self.prefix(inbox)
        let tmpPath = Self.prefix(temporary)
        return file.hasPrefix(inboxPath) || file.hasPrefix(tmpPath)
    }

    private static func prefix(_ path: String) -> String {
        let standard = URL(fileURLWithPath: path).standardizedFileURL.path
        if standard.hasSuffix("/") { return standard }
        return standard + "/"
    }
}

public enum ShareFileName {
    public static func sanitized(_ title: String) -> String {
        var out = ""
        out.reserveCapacity(title.count)
        for scalar in title.unicodeScalars {
            if scalar.value < 32 || scalar == "/" || scalar == ":" || scalar == "\\" {
                out.append("-")
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        let trimmed = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Notebook" }
        if trimmed.count <= 80 { return trimmed }
        return String(trimmed.prefix(80))
    }

    public static func xopp(_ title: String) -> String {
        sanitized(title) + ".xopp"
    }

    /// Basename the notebook's first PDF page refers to, or `background.pdf`.
    public static func pdf(_ filename: String?) -> String {
        let raw = filename?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let base = raw.split { $0 == "/" || $0 == "\\" }.last.map(String.init) ?? raw
        let safe = sanitized(base.isEmpty ? "background.pdf" : base)
        if safe.lowercased().hasSuffix(".pdf") { return safe }
        return safe + ".pdf"
    }
}

/// A copy of the notebook under `tmp/Share`, never the live store file.
public enum ShareStaging {
    public static func folder(tmp: URL) throws -> URL {
        let folder = tmp
            .appendingPathComponent("Share", isDirectory: true)
            .appendingPathComponent(UUID().uuidString.lowercased(), isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    public static func stage(
        title: String,
        document: URL,
        pdfSource: URL?,
        pdfFileName: String?,
        in folder: URL
    ) throws -> [URL] {
        let xopp = folder.appendingPathComponent(ShareFileName.xopp(title))
        if FileManager.default.fileExists(atPath: xopp.path) {
            try FileManager.default.removeItem(at: xopp)
        }
        try FileManager.default.copyItem(at: document, to: xopp)
        var urls = [xopp]
        if let pdfSource, FileManager.default.fileExists(atPath: pdfSource.path) {
            let dest = folder.appendingPathComponent(ShareFileName.pdf(pdfFileName))
            if dest.standardizedFileURL != pdfSource.standardizedFileURL {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.copyItem(at: pdfSource, to: dest)
            }
            urls.append(dest)
        }
        return urls
    }

    public static func removeShareTree(tmp: URL) {
        let folder = tmp.appendingPathComponent("Share", isDirectory: true)
        if FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.removeItem(at: folder)
        }
    }
}

public struct LocalNotebookMeta: Codable, Equatable, Sendable, Identifiable {
    public static let currentSchema = 1

    public var schemaVersion: Int
    public var id: String
    public var title: String
    public var pageCount: Int
    public var createdAt: String
    public var updatedAt: String
    public var hasBackground: Bool
    public var missingPdf: String?
    /// User id. Nil means the notebook lives in the Local space.
    public var owner: String?
    public var cloudId: String?
    public var baseVersion: Int?
    /// True from the first local write after the last upload. Must be on disk: `generation` restarts at launch.
    public var unsent: Bool?
    public var folderId: String?
    public var starred: Bool?
    public var trashedAt: String?
    public var lastOpenedAt: String?
    public var byteSize: Int?
    public var coverUpdatedAt: String?
    /// Object path of the background PDF already stored in the cloud. Nil until that upload lands.
    public var cloudPdfPath: String?
    /// SHA-256 hex digest of the background PDF bytes, used to detect re-opening the same PDF.
    public var pdfHash: String?

    public init(
        id: String,
        title: String,
        pageCount: Int,
        createdAt: String,
        updatedAt: String,
        hasBackground: Bool,
        missingPdf: String?,
        schemaVersion: Int = LocalNotebookMeta.currentSchema,
        owner: String? = nil,
        cloudId: String? = nil,
        baseVersion: Int? = nil,
        unsent: Bool? = nil,
        folderId: String? = nil,
        starred: Bool? = nil,
        trashedAt: String? = nil,
        lastOpenedAt: String? = nil,
        byteSize: Int? = nil,
        coverUpdatedAt: String? = nil,
        cloudPdfPath: String? = nil,
        pdfHash: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.title = title
        self.pageCount = pageCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.hasBackground = hasBackground
        self.missingPdf = missingPdf
        self.owner = owner
        self.cloudId = cloudId
        self.baseVersion = baseVersion
        self.unsent = unsent
        self.folderId = folderId
        self.starred = starred
        self.trashedAt = trashedAt
        self.lastOpenedAt = lastOpenedAt
        self.byteSize = byteSize
        self.coverUpdatedAt = coverUpdatedAt
        self.cloudPdfPath = cloudPdfPath
        self.pdfHash = pdfHash
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, id, title, pageCount, createdAt, updatedAt, hasBackground, missingPdf
        case owner, cloudId, baseVersion, unsent, folderId, starred, trashedAt, lastOpenedAt, byteSize, coverUpdatedAt, cloudPdfPath, pdfHash
    }

    /// Everything after `id` is optional, so a later field never makes an older library disappear.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchema
        id = try container.decode(String.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "Notebook"
        pageCount = try container.decodeIfPresent(Int.self, forKey: .pageCount) ?? 0
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt) ?? ""
        hasBackground = try container.decodeIfPresent(Bool.self, forKey: .hasBackground) ?? false
        missingPdf = try container.decodeIfPresent(String.self, forKey: .missingPdf)
        owner = try container.decodeIfPresent(String.self, forKey: .owner)
        cloudId = try container.decodeIfPresent(String.self, forKey: .cloudId)
        baseVersion = try container.decodeIfPresent(Int.self, forKey: .baseVersion)
        unsent = try container.decodeIfPresent(Bool.self, forKey: .unsent)
        folderId = try container.decodeIfPresent(String.self, forKey: .folderId)
        starred = try container.decodeIfPresent(Bool.self, forKey: .starred)
        trashedAt = try container.decodeIfPresent(String.self, forKey: .trashedAt)
        lastOpenedAt = try container.decodeIfPresent(String.self, forKey: .lastOpenedAt)
        byteSize = try container.decodeIfPresent(Int.self, forKey: .byteSize)
        coverUpdatedAt = try container.decodeIfPresent(String.self, forKey: .coverUpdatedAt)
        cloudPdfPath = try container.decodeIfPresent(String.self, forKey: .cloudPdfPath)
        pdfHash = try container.decodeIfPresent(String.self, forKey: .pdfHash)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(pageCount, forKey: .pageCount)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encode(hasBackground, forKey: .hasBackground)
        try container.encodeIfPresent(missingPdf, forKey: .missingPdf)
        try container.encodeIfPresent(owner, forKey: .owner)
        try container.encodeIfPresent(cloudId, forKey: .cloudId)
        try container.encodeIfPresent(baseVersion, forKey: .baseVersion)
        try container.encodeIfPresent(unsent, forKey: .unsent)
        try container.encodeIfPresent(folderId, forKey: .folderId)
        try container.encodeIfPresent(starred, forKey: .starred)
        try container.encodeIfPresent(trashedAt, forKey: .trashedAt)
        try container.encodeIfPresent(lastOpenedAt, forKey: .lastOpenedAt)
        try container.encodeIfPresent(byteSize, forKey: .byteSize)
        try container.encodeIfPresent(coverUpdatedAt, forKey: .coverUpdatedAt)
        try container.encodeIfPresent(cloudPdfPath, forKey: .cloudPdfPath)
        try container.encodeIfPresent(pdfHash, forKey: .pdfHash)
    }
}

public enum LocalLayoutError: Error, Equatable {
    case badId
    case empty
    case badMeta
    case exists
}

/// Path and metadata rules for `Application Support/Notebooks/<space>/<id>/`.
/// No file access except `LocalDirectory`, which tests drive with a temp root.
public enum LocalLayout {
    /// One path component. `.`, `..`, slashes and control characters are refused
    /// so a notebook id cannot climb out of the library root.
    public static func isSafeId(_ id: String) -> Bool {
        if id.isEmpty || id == "." || id == ".." { return false }
        if id.count > 128 { return false }
        for scalar in id.unicodeScalars {
            if scalar.value < 32 || scalar == "/" || scalar == "\\" { return false }
        }
        return true
    }

    public static func isSafeFileName(_ name: String) -> Bool {
        if name.isEmpty || name == "." || name == ".." { return false }
        if name.contains("/") || name.contains("\\") { return false }
        return true
    }

    /// Lower case, so the same notebook is one folder on a case-sensitive volume and in Postgres.
    public static func newNotebookId() -> String {
        UUID().uuidString.lowercased()
    }

    public static func notebookDirectory(root: URL, id: String) -> URL? {
        guard isSafeId(id) else { return nil }
        return root.appendingPathComponent(id, isDirectory: true)
    }

    public static func file(_ name: String, root: URL, id: String) -> URL? {
        guard isSafeFileName(name), let directory = notebookDirectory(root: root, id: id) else { return nil }
        return directory.appendingPathComponent(name, isDirectory: false)
    }

    /// The migrated `current/` notebook keeps a stable id, with a suffix when that id is taken.
    public static func migrationId(taken: Set<String>, preferred: String = "migrated-current") -> String {
        if !taken.contains(preferred), isSafeId(preferred) { return preferred }
        var n = 2
        while true {
            let id = "\(preferred)-\(n)"
            if !taken.contains(id) { return id }
            n += 1
        }
    }

    public static func timestamp(_ date: Date = Date()) -> String {
        timestampFormatter.string(from: date)
    }

    /// Whole-second `Z` and Postgres microseconds with `+00:00`.
    public static func parseTimestamp(_ string: String) -> Date? {
        if let date = timestampFormatter.date(from: string) { return date }
        if let date = fractionalFormatter.date(from: string) { return date }
        if let date = postgresFormatter.date(from: string) { return date }
        return nil
    }

    /// True when `lhs` is strictly newer. Unparseable values fall back to the string.
    public static func isNewer(_ lhs: String, than rhs: String) -> Bool {
        switch (parseTimestamp(lhs), parseTimestamp(rhs)) {
        case let (left?, right?):
            return left > right
        default:
            return lhs > rhs
        }
    }

    public static func encodeMeta(_ meta: LocalNotebookMeta) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(meta)
    }

    public static func decodeMeta(_ data: Data) throws -> LocalNotebookMeta {
        do {
            return try JSONDecoder().decode(LocalNotebookMeta.self, from: data)
        } catch {
            throw LocalLayoutError.badMeta
        }
    }
}

/// A finished gzip may land only when it is still the newest reserved save and the bytes are real.
public enum SaveCommit {
    public static func mayWrite(sequence: Int, landed: Int, newest: Int, bytes: Data) -> Bool {
        sequence > landed && sequence == newest && !bytes.isEmpty
    }

    /// Dirty clears only when nothing was edited after this save's snapshot.
    public static func clearsDirty(writtenGeneration: Int, currentGeneration: Int) -> Bool {
        writtenGeneration == currentGeneration
    }
}

/// Puts the written bytes on the ticket. A capture starts empty; uploading that empty value would replace the file.
public enum SaveHandoff {
    public static func filed(_ ticket: SaveTicket, bytes: Data) -> SaveTicket {
        var copy = ticket
        copy.bytes = bytes
        return copy
    }
}

/// Notebook folders under one root. Reads are plain `Data` loads, never mapped.
/// Layout: `<root>/<space>/<id>/`. `space` is `local` or an account id.
public final class LocalDirectory: @unchecked Sendable {
    public let root: URL
    /// One writer for this library. A pinned directory shares its parent's queue.
    public let writer: DispatchQueue
    private let lock = NSLock()
    private var storedSpaceId: String
    /// A session pins the space it was opened from. `useSpace` on that copy does nothing.
    private let ignoresSpaceChanges: Bool

    /// The space reads and writes use. Locked: the writer queue and the main thread both read it.
    public var spaceId: String {
        lock.lock()
        defer { lock.unlock() }
        return storedSpaceId
    }

    public init(root: URL, spaceId: String = LibrarySpace.local) {
        self.root = root
        self.writer = DispatchQueue(label: "xournal.local-save")
        self.storedSpaceId = Self.normalizedSpace(spaceId)
        self.ignoresSpaceChanges = false
    }

    /// Fixed view of one space. Shares `writer` so a download and an open session cannot pass each other.
    private init(root: URL, spaceId: String, writer: DispatchQueue) {
        self.root = root
        self.writer = writer
        self.storedSpaceId = Self.normalizedSpace(spaceId)
        self.ignoresSpaceChanges = true
    }

    /// The space this directory is using right now. A pinned copy keeps this value forever.
    public func pinned() -> LocalDirectory {
        LocalDirectory(root: root, spaceId: spaceId, writer: writer)
    }

    public func useSpace(_ ownerId: String?) {
        guard !ignoresSpaceChanges else { return }
        let next = Self.normalizedSpace(ownerId ?? LibrarySpace.local)
        lock.lock()
        storedSpaceId = next
        lock.unlock()
    }

    private static func normalizedSpace(_ spaceId: String) -> String {
        LocalLayout.isSafeId(spaceId) ? spaceId : LibrarySpace.local
    }

    public func list() throws -> [LocalNotebookMeta] {
        let fm = FileManager.default
        guard let space = spaceDirectory() else { return [] }
        guard fm.fileExists(atPath: space.path) else { return [] }
        let urls = try fm.contentsOfDirectory(at: space, includingPropertiesForKeys: nil)
        var metas: [LocalNotebookMeta] = []
        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
            let id = url.lastPathComponent
            guard LocalLayout.isSafeId(id) else { continue }
            guard let document = Self.document(in: url) else { continue }
            if let meta = try? readMeta(id: id), meta.id == id {
                metas.append(meta)
                continue
            }
            let rebuilt = rebuiltMeta(id: id, document: document)
            try? writeMeta(rebuilt)
            metas.append(rebuilt)
        }
        metas.sort { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt { return LocalLayout.isNewer(lhs.updatedAt, than: rhs.updatedAt) }
            return lhs.id < rhs.id
        }
        return metas
    }

    /// The file that holds the pages in a notebook folder: `doc.kallio` when there is one, else
    /// `doc.xopp`, else nil (not a notebook).
    static func document(in folder: URL) -> URL? {
        for name in [LocalNotebookName.kallio, LocalNotebookName.document] {
            let url = folder.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    public func documentKind(id: String) -> LocalDocumentKind? {
        guard let folder = notebookDirectory(id), let url = Self.document(in: folder) else { return nil }
        return url.lastPathComponent == LocalNotebookName.kallio ? .kallio : .xopp
    }

    /// The file `documentKind` names.
    public func documentFile(id: String) -> URL? {
        notebookDirectory(id).flatMap(Self.document(in:))
    }

    public func makeNotebook(_ meta: LocalNotebookMeta, xopp: Data) throws {
        guard LocalLayout.isSafeId(meta.id) else { throw LocalLayoutError.badId }
        if FileManager.default.fileExists(atPath: notebookDirectory(meta.id)?.path ?? "") {
            throw LocalLayoutError.exists
        }
        try storeNotebook(meta, xopp: xopp)
    }

    /// Writes `doc.xopp` and `meta.json`. The folder may already hold `background.pdf`.
    public func storeNotebook(_ meta: LocalNotebookMeta, xopp: Data) throws {
        guard LocalLayout.isSafeId(meta.id) else { throw LocalLayoutError.badId }
        try writeDocument(id: meta.id, data: xopp)
        try writeMeta(meta)
    }

    /// Plain read. `.mappedIfSafe` is refused: a mapped buffer aliases the file,
    /// and a later overwrite would mutate a document that is still open.
    public func readDocument(id: String) throws -> Data {
        guard let url = fileURL(id: id, name: LocalNotebookName.document) else {
            throw LocalLayoutError.badId
        }
        return try Data(contentsOf: url)
    }

    /// Writes `data` to a temp file in the notebook directory, fsyncs it, then `replaceItemAt`.
    /// Empty bytes are refused, so a failed gzip cannot replace a good notebook.
    public func writeDocument(id: String, data: Data) throws {
        guard !data.isEmpty else { throw LocalLayoutError.empty }
        guard let directory = notebookDirectory(id),
              let dest = fileURL(id: id, name: LocalNotebookName.document),
              let temp = fileURL(id: id, name: LocalNotebookName.writing) else {
            throw LocalLayoutError.badId
        }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        if fm.fileExists(atPath: temp.path) {
            try fm.removeItem(at: temp)
        }
        fm.createFile(atPath: temp.path, contents: nil)
        let handle = try FileHandle(forWritingTo: temp)
        do {
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            if fm.fileExists(atPath: temp.path) {
                try? fm.removeItem(at: temp)
            }
            throw error
        }
        do {
            if fm.fileExists(atPath: dest.path) {
                _ = try fm.replaceItemAt(dest, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: dest)
            }
        } catch {
            if fm.fileExists(atPath: temp.path) {
                try? fm.removeItem(at: temp)
            }
            throw error
        }
    }

    public func readMeta(id: String) throws -> LocalNotebookMeta {
        guard let url = fileURL(id: id, name: LocalNotebookName.meta) else {
            throw LocalLayoutError.badId
        }
        let data = try Data(contentsOf: url)
        return try LocalLayout.decodeMeta(data)
    }

    /// Read-modify-write of one `meta.json`. Callers that share the library use `writer`.
    public func patchMeta(id: String, _ body: (inout LocalNotebookMeta) -> Void) throws {
        var meta = try readMeta(id: id)
        body(&meta)
        try writeMeta(meta)
    }

    public func writeMeta(_ meta: LocalNotebookMeta) throws {
        guard let directory = notebookDirectory(meta.id),
              let url = fileURL(id: meta.id, name: LocalNotebookName.meta) else {
            throw LocalLayoutError.badId
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try LocalLayout.encodeMeta(meta)
        try data.write(to: url, options: .atomic)
    }

    public func updateListing(
        id: String,
        title: String,
        pageCount: Int,
        updatedAt: String,
        hasBackground: Bool,
        missingPdf: String?
    ) throws {
        var meta: LocalNotebookMeta
        if let existing = try? readMeta(id: id) {
            meta = existing
        } else {
            meta = LocalNotebookMeta(
                id: id,
                title: title,
                pageCount: pageCount,
                createdAt: updatedAt,
                updatedAt: updatedAt,
                hasBackground: hasBackground,
                missingPdf: missingPdf
            )
        }
        meta.title = title
        meta.pageCount = pageCount
        meta.updatedAt = updatedAt
        meta.hasBackground = hasBackground
        meta.missingPdf = missingPdf
        try writeMeta(meta)
    }

    public func hasBackground(id: String) -> Bool {
        guard let url = fileURL(id: id, name: LocalNotebookName.background) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    public func writePending(id: String, record: PendingSaveRecord) throws {
        guard let directory = notebookDirectory(id),
              let url = fileURL(id: id, name: LocalNotebookName.pending) else {
            throw LocalLayoutError.badId
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(record)
        try data.write(to: url, options: .atomic)
    }

    public func readPending(id: String) throws -> PendingSaveRecord? {
        guard let url = fileURL(id: id, name: LocalNotebookName.pending) else {
            throw LocalLayoutError.badId
        }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(PendingSaveRecord.self, from: data)
    }

    public func clearPending(id: String) {
        guard let url = fileURL(id: id, name: LocalNotebookName.pending) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// The folder is excluded once the cloud has this notebook and nothing is unsent.
    /// `thumb.png` is always excluded: an atomic replace would otherwise drop a flag set on the file.
    public func setExcludedFromBackup(id: String, excluded: Bool) {
        guard var folder = notebookDirectory(id) else { return }
        var values = URLResourceValues()
        values.isExcludedFromBackup = excluded
        try? folder.setResourceValues(values)
        if var thumb = fileURL(id: id, name: LocalNotebookName.thumbnail) {
            var thumbValues = URLResourceValues()
            thumbValues.isExcludedFromBackup = true
            try? thumb.setResourceValues(thumbValues)
        }
    }

    public func writeThumbnail(id: String, data: Data) throws {
        guard !data.isEmpty else { throw LocalLayoutError.empty }
        guard let url = fileURL(id: id, name: LocalNotebookName.thumbnail) else {
            throw LocalLayoutError.badId
        }
        try data.write(to: url, options: .atomic)
    }

    public func fileURL(id: String, name: String) -> URL? {
        guard let space = spaceDirectory() else { return nil }
        return LocalLayout.file(name, root: space, id: id)
    }

    public func removeNotebook(_ id: String) {
        guard let folder = notebookDirectory(id) else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    /// Moves notebooks that were stored as `<root>/<id>/` into `<root>/local/<id>/`.
    public func migrateFlatNotebooks() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else { return }
        guard let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        for url in children {
            let id = url.lastPathComponent
            guard LocalLayout.isSafeId(id), id != spaceId else { continue }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
            guard Self.document(in: url) != nil else { continue }
            guard let dest = notebookDirectory(id) else { continue }
            if fm.fileExists(atPath: dest.path) { continue }
            if let parent = notebookDirectory(id)?.deletingLastPathComponent() {
                try? fm.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            try? fm.moveItem(at: url, to: dest)
        }
    }

    /// Renames `UUID` folders to lower case and rewrites `meta.id` to match.
    public func migrateIdCase() {
        let fm = FileManager.default
        guard let space = spaceDirectory(), fm.fileExists(atPath: space.path) else { return }
        guard let children = try? fm.contentsOfDirectory(
            at: space.resolvingSymlinksInPath(),
            includingPropertiesForKeys: nil
        ) else { return }
        for url in children {
            let name = url.lastPathComponent
            let lower = name.lowercased()
            guard name != lower, UUID(uuidString: name) != nil, LocalLayout.isSafeId(lower) else { continue }
            let dest = url.deletingLastPathComponent().appendingPathComponent(lower, isDirectory: true)
            let same = url.resolvingSymlinksInPath().path.compare(
                dest.resolvingSymlinksInPath().path,
                options: [.caseInsensitive]
            ) == .orderedSame
            if fm.fileExists(atPath: dest.path), !same { continue }
            let temp = url.deletingLastPathComponent().appendingPathComponent(lower + "-renaming", isDirectory: true)
            if fm.fileExists(atPath: temp.path) { continue }
            guard (try? fm.moveItem(at: url, to: temp)) != nil else { continue }
            do {
                try fm.moveItem(at: temp, to: dest)
            } catch {
                try? fm.moveItem(at: temp, to: url.deletingLastPathComponent().appendingPathComponent(name, isDirectory: true))
                continue
            }
            if var meta = try? readMeta(id: lower) {
                meta.id = lower
                try? writeMeta(meta)
            }
        }
    }

    /// Moves `Xournal/current` into the library. Meta is written before `doc.xopp` moves,
    /// so a crash in between is finished on the next launch.
    @discardableResult
    public func migrateLegacy(at legacy: URL, now: String, id: String) throws -> LocalNotebookMeta? {
        let fm = FileManager.default
        let doc = legacy.appendingPathComponent(LocalNotebookName.document)
        guard fm.fileExists(atPath: doc.path) else { return nil }
        guard let directory = notebookDirectory(id) else { throw LocalLayoutError.badId }
        let destDoc = directory.appendingPathComponent(LocalNotebookName.document)
        if Self.document(in: directory) != nil { throw LocalLayoutError.exists }
        let legacyPDF = legacy.appendingPathComponent(LocalNotebookName.background)
        let destPDF = directory.appendingPathComponent(LocalNotebookName.background)
        let hasPDF = fm.fileExists(atPath: legacyPDF.path) || fm.fileExists(atPath: destPDF.path)
        let meta = LocalNotebookMeta(
            id: id,
            title: "Notebook",
            pageCount: 0,
            createdAt: now,
            updatedAt: now,
            hasBackground: hasPDF,
            missingPdf: nil
        )
        try writeMeta(meta)
        if !fm.fileExists(atPath: destDoc.path) {
            try fm.moveItem(at: doc, to: destDoc)
        }
        if fm.fileExists(atPath: legacyPDF.path) {
            if fm.fileExists(atPath: destPDF.path) {
                try? fm.removeItem(at: legacyPDF)
            } else {
                try fm.moveItem(at: legacyPDF, to: destPDF)
            }
        }
        try? fm.removeItem(at: legacy)
        return meta
    }

    private func rebuiltMeta(id: String, document: URL) -> LocalNotebookMeta {
        let modified = (try? document.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let stamp = LocalLayout.timestamp(modified ?? Date())
        let manifest = document.lastPathComponent == LocalNotebookName.kallio
            ? KallioManifestReader.manifest(at: document)
            : nil
        let title = manifest.map(\.title) ?? ""
        let embeddedPdf = manifest?.assets.values.contains { $0.type == "application/pdf" } ?? false
        return LocalNotebookMeta(
            id: id,
            title: title.isEmpty ? "Notebook" : title,
            pageCount: manifest?.pages.count ?? 0,
            createdAt: stamp,
            updatedAt: stamp,
            hasBackground: embeddedPdf || hasBackground(id: id),
            missingPdf: nil
        )
    }

    private func spaceDirectory() -> URL? {
        guard LocalLayout.isSafeId(spaceId) else { return nil }
        return root.appendingPathComponent(spaceId, isDirectory: true)
    }

    func notebookDirectory(_ id: String) -> URL? {
        guard let space = spaceDirectory() else { return nil }
        return LocalLayout.notebookDirectory(root: space, id: id)
    }
}

private let timestampFormatter: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter
}()

private let fractionalFormatter: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter
}()

private let postgresFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXXXX"
    return formatter
}()
