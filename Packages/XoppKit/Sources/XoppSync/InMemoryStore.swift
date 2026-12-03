import Foundation

/// `@unchecked Sendable`: not locked. The app's preview cloud and the tests use it from one queue
/// (`SyncEngine.queue` in the app).
public final class InMemoryStore: NotebookDirectory, @unchecked Sendable {
    public var notebooks: [String: NotebookMeta]
    public var folders: [String: FolderMeta] = [:]
    public var files: [String: Data]
    /// Throws this many uploads, then stores the bytes. Tests use it for the retry.
    public var failUploads = 0

    public init(notebooks: [NotebookMeta] = []) {
        self.notebooks = Dictionary(uniqueKeysWithValues: notebooks.map { ($0.id, $0) })
        self.files = [:]
    }

    public func getNotebook(id: String) throws -> NotebookMeta? {
        notebooks[id]
    }

    public func getVersion(id: String) throws -> Int? {
        notebooks[id]?.version
    }

    public func insertNotebook(_ row: NotebookMeta) throws -> NotebookMeta {
        if notebooks[row.id] != nil {
            throw CloudFailure(message: "duplicate \(row.id)")
        }
        notebooks[row.id] = row
        return row
    }

    public func updateIfVersion(id: String, expectedVersion: Int, patch: NotebookPatch) throws -> NotebookMeta? {
        guard var row = notebooks[id], row.version == expectedVersion else { return nil }
        row.title = patch.title
        row.xoppPath = patch.xoppPath
        row.pdfPath = patch.pdfPath
        row.pageCount = patch.pageCount
        row.version = patch.version
        row.updatedAt = patch.updatedAt
        notebooks[id] = row
        return row
    }

    public func upload(path: String, body: Data, contentType: String) throws {
        if failUploads > 0 {
            failUploads -= 1
            throw CloudFailure(message: "Save failed")
        }
        files[path] = body
    }

    public func list() throws -> [NotebookMeta] {
        Array(notebooks.values)
    }

    public func listFolders() throws -> [FolderMeta] {
        Array(folders.values)
    }

    public func createFolder(name: String, parentId: String?, color: String?, now: String) throws -> FolderMeta {
        let folder = FolderMeta(
            id: UUID().uuidString.lowercased(),
            ownerId: "",
            parentId: parentId,
            name: name,
            color: color,
            createdAt: now,
            updatedAt: now
        )
        folders[folder.id] = folder
        return folder
    }

    public func updateFolder(id: String, patch: FolderPatch) throws -> FolderMeta? {
        guard var folder = folders[id] else { return nil }
        if case .set(let name) = patch.name { folder.name = name }
        if case .set(let parentId) = patch.parentId { folder.parentId = parentId }
        if case .set(let color) = patch.color { folder.color = color }
        if case .set(let updatedAt) = patch.updatedAt { folder.updatedAt = updatedAt }
        folders[id] = folder
        return folder
    }

    public func deleteFolder(id: String) throws {
        folders[id] = nil
    }

    public func patchMeta(id: String, patch: NotebookLibraryPatch) throws -> NotebookMeta? {
        guard var row = notebooks[id] else { return nil }
        let version = row.version
        if case .set(let title) = patch.title { row.title = title }
        if case .set(let folderId) = patch.folderId { row.folderId = folderId }
        if case .set(let starred) = patch.starred { row.starred = starred }
        if case .set(let thumbPath) = patch.thumbPath { row.thumbPath = thumbPath }
        if case .set(let openedAt) = patch.openedAt { row.openedAt = openedAt }
        if case .set(let trashedAt) = patch.trashedAt { row.trashedAt = trashedAt }
        if case .set(let updatedAt) = patch.updatedAt { row.updatedAt = updatedAt }
        row.version = version
        notebooks[id] = row
        return row
    }

    public func rename(id: String, title: String, now: String) throws -> NotebookMeta? {
        try patchMeta(id: id, patch: NotebookLibraryPatch(title: .set(title), updatedAt: .set(now)))
    }

    public func download(path: String) throws -> Data {
        guard let data = files[path] else { throw CloudFailure(message: "missing \(path)") }
        return data
    }

    public func remove(meta: NotebookMeta) throws {
        var paths = [meta.xoppPath]
        if let pdf = meta.pdfPath { paths.append(pdf) }
        if let thumb = meta.thumbPath { paths.append(thumb) }
        try removeObjects(paths: paths)
        notebooks[meta.id] = nil
    }

    public func removeObjects(paths: [String]) throws {
        for path in paths { files[path] = nil }
    }

    public func createSignedUrls(paths: [String], expiresIn: Int) throws -> [(path: String, signedUrl: String?)] {
        paths.map { path in
            (path, files[path] == nil ? nil : "memory://\(path)?exp=\(expiresIn)")
        }
    }
}
