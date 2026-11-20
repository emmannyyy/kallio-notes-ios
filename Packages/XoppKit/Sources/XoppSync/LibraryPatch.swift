import Foundation

public func notebookMetaUpdate(_ patch: NotebookLibraryPatch) -> [String: ColumnValue] {
    var row: [String: ColumnValue] = [:]
    if case .set(let title) = patch.title { row["title"] = .string(title) }
    if case .set(let folderId) = patch.folderId { row["folder_id"] = column(folderId) }
    if case .set(let starred) = patch.starred { row["starred"] = .bool(starred) }
    if case .set(let thumbPath) = patch.thumbPath { row["thumb_path"] = column(thumbPath) }
    if case .set(let openedAt) = patch.openedAt { row["opened_at"] = column(openedAt) }
    if case .set(let trashedAt) = patch.trashedAt { row["trashed_at"] = column(trashedAt) }
    if case .set(let updatedAt) = patch.updatedAt { row["updated_at"] = .string(updatedAt) }
    return row
}

public func folderMetaUpdate(_ patch: FolderPatch) -> [String: ColumnValue] {
    var row: [String: ColumnValue] = [:]
    if case .set(let name) = patch.name { row["name"] = .string(name) }
    if case .set(let parentId) = patch.parentId { row["parent_id"] = column(parentId) }
    if case .set(let color) = patch.color { row["color"] = column(color) }
    if case .set(let updatedAt) = patch.updatedAt { row["updated_at"] = .string(updatedAt) }
    return row
}

private func column(_ value: String?) -> ColumnValue {
    if let value { return .string(value) }
    return .null
}
