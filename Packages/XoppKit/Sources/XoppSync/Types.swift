import Foundation

public struct NotebookMeta: Equatable, Sendable, Identifiable {
    public var id: String
    public var ownerId: String
    public var title: String
    public var xoppPath: String
    public var pdfPath: String?
    public var pageCount: Int
    public var updatedAt: String
    public var createdAt: String
    public var version: Int
    public var folderId: String?
    public var starred: Bool
    public var thumbPath: String?
    public var openedAt: String?
    public var trashedAt: String?
    /// SHA-256 hex digest of the background PDF (`pdf_sha256`, behind `CloudPdfHashColumn`).
    public var pdfSha256: String?

    public init(
        id: String,
        ownerId: String,
        title: String,
        xoppPath: String,
        pdfPath: String?,
        pageCount: Int,
        updatedAt: String,
        createdAt: String,
        version: Int,
        folderId: String? = nil,
        starred: Bool = false,
        thumbPath: String? = nil,
        openedAt: String? = nil,
        trashedAt: String? = nil,
        pdfSha256: String? = nil
    ) {
        self.id = id
        self.ownerId = ownerId
        self.title = title
        self.xoppPath = xoppPath
        self.pdfPath = pdfPath
        self.pageCount = pageCount
        self.updatedAt = updatedAt
        self.createdAt = createdAt
        self.version = version
        self.folderId = folderId
        self.starred = starred
        self.thumbPath = thumbPath
        self.openedAt = openedAt
        self.trashedAt = trashedAt
        self.pdfSha256 = pdfSha256
    }
}

public struct FolderMeta: Equatable, Sendable, Identifiable {
    public var id: String
    public var ownerId: String
    public var parentId: String?
    public var name: String
    public var color: String?
    public var createdAt: String
    public var updatedAt: String

    public init(
        id: String,
        ownerId: String,
        parentId: String?,
        name: String,
        color: String?,
        createdAt: String,
        updatedAt: String
    ) {
        self.id = id
        self.ownerId = ownerId
        self.parentId = parentId
        self.name = name
        self.color = color
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// `nil` means the caller did not set the field. `.some(nil)` sets the column to null.
public enum PatchField<Value: Equatable & Sendable>: Equatable, Sendable {
    case set(Value)
}

public struct NotebookLibraryPatch: Equatable, Sendable {
    public var title: PatchField<String>?
    public var folderId: PatchField<String?>?
    public var starred: PatchField<Bool>?
    public var thumbPath: PatchField<String?>?
    public var openedAt: PatchField<String?>?
    public var trashedAt: PatchField<String?>?
    public var updatedAt: PatchField<String>?

    public init(
        title: PatchField<String>? = nil,
        folderId: PatchField<String?>? = nil,
        starred: PatchField<Bool>? = nil,
        thumbPath: PatchField<String?>? = nil,
        openedAt: PatchField<String?>? = nil,
        trashedAt: PatchField<String?>? = nil,
        updatedAt: PatchField<String>? = nil
    ) {
        self.title = title
        self.folderId = folderId
        self.starred = starred
        self.thumbPath = thumbPath
        self.openedAt = openedAt
        self.trashedAt = trashedAt
        self.updatedAt = updatedAt
    }
}

public struct FolderPatch: Equatable, Sendable {
    public var name: PatchField<String>?
    public var parentId: PatchField<String?>?
    public var color: PatchField<String?>?
    public var updatedAt: PatchField<String>?

    public init(
        name: PatchField<String>? = nil,
        parentId: PatchField<String?>? = nil,
        color: PatchField<String?>? = nil,
        updatedAt: PatchField<String>? = nil
    ) {
        self.name = name
        self.parentId = parentId
        self.color = color
        self.updatedAt = updatedAt
    }
}

public enum ColumnValue: Equatable, Sendable {
    case string(String)
    case bool(Bool)
    case null
}

public struct SaveRequest: Equatable, Sendable {
    public var notebookId: String?
    public var baseVersion: Int
    public var title: String
    public var pageCount: Int
    /// The exact bytes written to disk. Never re-encoded for upload.
    public var xopp: Data
    public var pdf: Data?
    public var pdfName: String?
    public var ownerId: String
    public var folderId: String?
    public var now: String?
    /// Document generation captured with `xopp`. Not sent to the server.
    public var generation: Int
    /// Save sequence captured with `xopp`. A later landing drops an older one.
    public var sequence: Int

    public init(
        notebookId: String?,
        baseVersion: Int,
        title: String,
        pageCount: Int,
        xopp: Data,
        pdf: Data?,
        pdfName: String?,
        ownerId: String,
        folderId: String? = nil,
        now: String? = nil,
        generation: Int = 0,
        sequence: Int = 0
    ) {
        self.notebookId = notebookId
        self.baseVersion = baseVersion
        self.title = title
        self.pageCount = pageCount
        self.xopp = xopp
        self.pdf = pdf
        self.pdfName = pdfName
        self.ownerId = ownerId
        self.folderId = folderId
        self.now = now
        self.generation = generation
        self.sequence = sequence
    }
}

public struct NotebookPatch: Equatable, Sendable {
    public var title: String
    public var xoppPath: String
    public var pdfPath: String?
    public var pageCount: Int
    public var version: Int
    public var updatedAt: String

    public init(
        title: String,
        xoppPath: String,
        pdfPath: String?,
        pageCount: Int,
        version: Int,
        updatedAt: String
    ) {
        self.title = title
        self.xoppPath = xoppPath
        self.pdfPath = pdfPath
        self.pageCount = pageCount
        self.version = version
        self.updatedAt = updatedAt
    }
}

public protocol CloudStore: AnyObject {
    func getNotebook(id: String) throws -> NotebookMeta?
    func insertNotebook(_ row: NotebookMeta) throws -> NotebookMeta
    func updateIfVersion(id: String, expectedVersion: Int, patch: NotebookPatch) throws -> NotebookMeta?
    func upload(path: String, body: Data, contentType: String) throws
}

/// Sendable so the app can hand a directory to its sync queue. Each implementation keeps its own
/// state safe (the app's stores are only used from `SyncEngine.queue`).
public protocol NotebookDirectory: CloudStore, Sendable {
    /// The row's current version, or nil when the row is gone.
    func getVersion(id: String) throws -> Int?
    func list() throws -> [NotebookMeta]
    func listFolders() throws -> [FolderMeta]
    func createFolder(name: String, parentId: String?, color: String?, now: String) throws -> FolderMeta
    func updateFolder(id: String, patch: FolderPatch) throws -> FolderMeta?
    func deleteFolder(id: String) throws
    func patchMeta(id: String, patch: NotebookLibraryPatch) throws -> NotebookMeta?
    func rename(id: String, title: String, now: String) throws -> NotebookMeta?
    func download(path: String) throws -> Data
    func remove(meta: NotebookMeta) throws
    func removeObjects(paths: [String]) throws
    func createSignedUrls(paths: [String], expiresIn: Int) throws -> [(path: String, signedUrl: String?)]
}

public enum SaveStatus: Equatable, Sendable {
    case saved
    case conflictCopy
}

public struct SaveOutcome: Equatable, Sendable {
    public var status: SaveStatus
    public var notebook: NotebookMeta
    public var previousId: String?
    public var message: String?

    public init(status: SaveStatus, notebook: NotebookMeta, previousId: String? = nil, message: String? = nil) {
        self.status = status
        self.notebook = notebook
        self.previousId = previousId
        self.message = message
    }
}

public struct CloudFailure: Error, Equatable {
    public var message: String
    public var transport: Bool

    public init(message: String, transport: Bool = false) {
        self.message = message
        self.transport = transport
    }
}

public let xoppContentType = "application/gzip"
public let pdfContentType = "application/pdf"
public let notebookBucket = "xournal-notebooks"
public let maxUploadBytes = 100 * 1024 * 1024
