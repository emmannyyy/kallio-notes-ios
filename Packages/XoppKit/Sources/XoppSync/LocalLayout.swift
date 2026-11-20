import Foundation

public enum LocalNotebookName {
    public static let document = "doc.xopp"
    public static let background = "background.pdf"
    public static let incoming = "incoming.pdf"
    public static let meta = "meta.json"
    public static let thumbnail = "thumb.png"
    /// Temp file in the notebook directory. `replaceItemAt` renames it over `doc.xopp`.
    public static let writing = "doc.xopp.writing"
}

public struct LocalNotebookMeta: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var pageCount: Int
    public var createdAt: String
    public var updatedAt: String
    public var hasBackground: Bool
    public var missingPdf: String?

    public init(
        id: String,
        title: String,
        pageCount: Int,
        createdAt: String,
        updatedAt: String,
        hasBackground: Bool,
        missingPdf: String?
    ) {
        self.id = id
        self.title = title
        self.pageCount = pageCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.hasBackground = hasBackground
        self.missingPdf = missingPdf
    }
}

public enum LocalLayoutError: Error, Equatable {
    case badId
    case empty
    case badMeta
    case exists
}

/// Path and metadata rules for `Application Support/Notebooks/<id>/`.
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

/// Notebook folders under one root. Reads are plain `Data` loads, never mapped.
public final class LocalDirectory: @unchecked Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public func list() throws -> [LocalNotebookMeta] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else { return [] }
        let urls = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        var metas: [LocalNotebookMeta] = []
        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
            let id = url.lastPathComponent
            guard LocalLayout.isSafeId(id) else { continue }
            guard let meta = try? readMeta(id: id), meta.id == id else { continue }
            metas.append(meta)
        }
        metas.sort { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            return lhs.id < rhs.id
        }
        return metas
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
        guard let url = LocalLayout.file(LocalNotebookName.document, root: root, id: id) else {
            throw LocalLayoutError.badId
        }
        return try Data(contentsOf: url)
    }

    /// Writes `data` to a temp file in the notebook directory, then `replaceItemAt`.
    /// Empty bytes are refused, so a failed gzip cannot replace a good notebook.
    public func writeDocument(id: String, data: Data) throws {
        guard !data.isEmpty else { throw LocalLayoutError.empty }
        guard let directory = notebookDirectory(id),
              let dest = LocalLayout.file(LocalNotebookName.document, root: root, id: id),
              let temp = LocalLayout.file(LocalNotebookName.writing, root: root, id: id) else {
            throw LocalLayoutError.badId
        }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        if fm.fileExists(atPath: temp.path) {
            try fm.removeItem(at: temp)
        }
        try data.write(to: temp)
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
        guard let url = LocalLayout.file(LocalNotebookName.meta, root: root, id: id) else {
            throw LocalLayoutError.badId
        }
        let data = try Data(contentsOf: url)
        return try LocalLayout.decodeMeta(data)
    }

    public func writeMeta(_ meta: LocalNotebookMeta) throws {
        guard let directory = notebookDirectory(meta.id),
              let url = LocalLayout.file(LocalNotebookName.meta, root: root, id: meta.id) else {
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
        guard let url = LocalLayout.file(LocalNotebookName.background, root: root, id: id) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    public func writeThumbnail(id: String, data: Data) throws {
        guard !data.isEmpty else { throw LocalLayoutError.empty }
        guard let url = LocalLayout.file(LocalNotebookName.thumbnail, root: root, id: id) else {
            throw LocalLayoutError.badId
        }
        try data.write(to: url, options: .atomic)
    }

    public func fileURL(id: String, name: String) -> URL? {
        LocalLayout.file(name, root: root, id: id)
    }

    /// Moves `Xournal/current` into the library. The old folder is removed after the move.
    /// A notebook that fails to parse is still moved; opening it reports the error and does not save over it.
    @discardableResult
    public func migrateLegacy(at legacy: URL, now: String, id: String) throws -> LocalNotebookMeta? {
        let fm = FileManager.default
        let doc = legacy.appendingPathComponent(LocalNotebookName.document)
        guard fm.fileExists(atPath: doc.path) else { return nil }
        guard let directory = notebookDirectory(id) else { throw LocalLayoutError.badId }
        if fm.fileExists(atPath: directory.path) { throw LocalLayoutError.exists }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try fm.moveItem(at: doc, to: directory.appendingPathComponent(LocalNotebookName.document))
        let legacyPDF = legacy.appendingPathComponent(LocalNotebookName.background)
        var hasPDF = false
        if fm.fileExists(atPath: legacyPDF.path) {
            try fm.moveItem(at: legacyPDF, to: directory.appendingPathComponent(LocalNotebookName.background))
            hasPDF = true
        }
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
        try? fm.removeItem(at: legacy)
        return meta
    }

    private func notebookDirectory(_ id: String) -> URL? {
        LocalLayout.notebookDirectory(root: root, id: id)
    }
}

private let timestampFormatter: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter
}()
