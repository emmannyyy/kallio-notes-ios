import Foundation

/// Snake_case notebook row, the same columns `supabaseStore.ts` selects.
public struct NotebookRow: Codable, Equatable, Sendable {
    public var id: String
    public var owner_id: String
    public var title: String?
    public var xopp_path: String?
    public var pdf_path: String?
    public var page_count: Int?
    public var updated_at: String
    public var created_at: String
    public var version: Int
    public var folder_id: String?
    public var starred: Bool?
    public var thumb_path: String?
    public var opened_at: String?
    public var trashed_at: String?
    public var pdf_sha256: String?

    public init(
        id: String,
        owner_id: String,
        title: String?,
        xopp_path: String?,
        pdf_path: String?,
        page_count: Int?,
        updated_at: String,
        created_at: String,
        version: Int,
        folder_id: String? = nil,
        starred: Bool? = nil,
        thumb_path: String? = nil,
        opened_at: String? = nil,
        trashed_at: String? = nil,
        pdf_sha256: String? = nil
    ) {
        self.id = id
        self.owner_id = owner_id
        self.title = title
        self.xopp_path = xopp_path
        self.pdf_path = pdf_path
        self.page_count = page_count
        self.updated_at = updated_at
        self.created_at = created_at
        self.version = version
        self.folder_id = folder_id
        self.starred = starred
        self.thumb_path = thumb_path
        self.opened_at = opened_at
        self.trashed_at = trashed_at
        self.pdf_sha256 = pdf_sha256
    }
}

public struct FolderRow: Codable, Equatable, Sendable {
    public var id: String
    public var owner_id: String
    public var parent_id: String?
    public var name: String?
    public var color: String?
    public var created_at: String
    public var updated_at: String

    public init(
        id: String,
        owner_id: String,
        parent_id: String?,
        name: String?,
        color: String?,
        created_at: String,
        updated_at: String
    ) {
        self.id = id
        self.owner_id = owner_id
        self.parent_id = parent_id
        self.name = name
        self.color = color
        self.created_at = created_at
        self.updated_at = updated_at
    }
}

public enum RowField: Equatable, Sendable {
    case string(String)
    case int(Int)
    case bool(Bool)
    case null
}

/// Off-by-default flag mirroring web `VITE_XW_PDF_HASH_COLUMN`. Enable only after
/// migration `20261124120000_xournal_pdf_hash.sql` adds `xournal_notebooks.pdf_sha256`.
public enum CloudPdfHashColumn {
    public static let infoPlistKey = "PdfHashColumnEnabled"

    public static func isEnabled(info: [String: Any]? = Bundle.main.infoDictionary) -> Bool {
        if let flag = info?[infoPlistKey] as? Bool { return flag }
        if let raw = info?[infoPlistKey] as? String {
            return raw == "1" || raw.lowercased() == "true"
        }
        return false
    }
}

public let notebookSelectColumns =
    "id, owner_id, title, xopp_path, pdf_path, page_count, updated_at, created_at, version, folder_id, starred, thumb_path, opened_at, trashed_at"

public func notebookSelectColumns(includePdfHash: Bool) -> String {
    includePdfHash ? "\(notebookSelectColumns), pdf_sha256" : notebookSelectColumns
}

public let folderSelectColumns = "id, owner_id, parent_id, name, color, created_at, updated_at"

/// `fromRow` in `supabaseStore.ts`. Nulls and blank titles become the same defaults.
public func notebookMeta(from row: NotebookRow) -> NotebookMeta {
    NotebookMeta(
        id: row.id,
        ownerId: row.owner_id,
        title: libraryTitle(row.title),
        xoppPath: row.xopp_path ?? "",
        pdfPath: row.pdf_path,
        pageCount: row.page_count ?? 0,
        updatedAt: row.updated_at,
        createdAt: row.created_at,
        version: row.version,
        folderId: row.folder_id,
        starred: row.starred ?? false,
        thumbPath: row.thumb_path,
        openedAt: row.opened_at,
        trashedAt: row.trashed_at,
        pdfSha256: row.pdf_sha256
    )
}

public func folderMeta(from row: FolderRow) -> FolderMeta {
    FolderMeta(
        id: row.id,
        ownerId: row.owner_id,
        parentId: row.parent_id,
        name: libraryTitle(row.name),
        color: row.color,
        createdAt: row.created_at,
        updatedAt: row.updated_at
    )
}

/// Insert body for `xournal_notebooks`. Null library fields are sent as null, not omitted.
public func notebookInsertFields(_ row: NotebookMeta, includePdfHash: Bool = false) -> [String: RowField] {
    var out: [String: RowField] = [
        "id": .string(row.id),
        "owner_id": .string(row.ownerId),
        "title": .string(row.title),
        "xopp_path": .string(row.xoppPath),
        "pdf_path": field(row.pdfPath),
        "page_count": .int(row.pageCount),
        "updated_at": .string(row.updatedAt),
        "created_at": .string(row.createdAt),
        "version": .int(row.version),
        "folder_id": field(row.folderId),
        "starred": .bool(row.starred),
        "thumb_path": field(row.thumbPath),
        "opened_at": field(row.openedAt),
        "trashed_at": field(row.trashedAt),
    ]
    if includePdfHash {
        out["pdf_sha256"] = field(row.pdfSha256)
    }
    return out
}

/// Content save only. Library columns stay out, matching `updateIfVersion`.
public func notebookContentFields(_ patch: NotebookPatch) -> [String: RowField] {
    [
        "title": .string(patch.title),
        "xopp_path": .string(patch.xoppPath),
        "pdf_path": field(patch.pdfPath),
        "page_count": .int(patch.pageCount),
        "version": .int(patch.version),
        "updated_at": .string(patch.updatedAt),
    ]
}

public func folderInsertFields(name: String, parentId: String?, color: String?, now: String) -> [String: RowField] {
    [
        "parent_id": field(parentId),
        "name": .string(name),
        "color": field(color),
        "created_at": .string(now),
        "updated_at": .string(now),
    ]
}

/// Host and anon key are usable. Empty, unresolved `$(…)` settings, and placeholders are not.
/// The key is never logged.
public func usableSupabaseSettings(host: String, anonKey: String) -> Bool {
    let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
    let key = anonKey.trimmingCharacters(in: .whitespacesAndNewlines)
    if host.isEmpty || key.isEmpty { return false }
    if host.contains("$") || key.contains("$") { return false }
    if host.contains("<") || key.contains("<") { return false }
    if host.contains("/") || host.contains(" ") || host.contains(":") { return false }
    if key.contains(" ") || key.contains("/") { return false }
    guard let url = URL(string: "https://\(host)"), url.host == host else { return false }
    return true
}

/// JSON text from `rpc("xournal_access_role")`. Null and non-strings are nil.
public func accessRole(fromJSON data: Data) -> String? {
    try? JSONDecoder().decode(String.self, from: data)
}

private func libraryTitle(_ raw: String?) -> String {
    let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? "Untitled" : trimmed
}

private func field(_ value: String?) -> RowField {
    if let value { return .string(value) }
    return .null
}
