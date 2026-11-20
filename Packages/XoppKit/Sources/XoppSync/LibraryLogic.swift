import Foundation

public enum LibrarySection: Equatable, Sendable {
    case browse
    case recents
    case favourites
    case trash
}

public enum LibrarySort: Equatable, Sendable {
    case modified
    case name
    case created
}

public enum LibraryViewMode: Equatable, Sendable {
    case grid
    case list
}

public let trashRetentionMs: Double = 30 * 24 * 60 * 60 * 1000
public let thumbMinIntervalMs: Double = 60_000

public struct FolderNode: Equatable {
    public var folder: FolderMeta
    public var children: [FolderNode]

    public init(folder: FolderMeta, children: [FolderNode]) {
        self.folder = folder
        self.children = children
    }
}

public struct Crumb: Equatable, Sendable {
    public var id: String?
    public var name: String

    public init(id: String?, name: String) {
        self.id = id
        self.name = name
    }
}

public struct LibraryViewQuery: Equatable, Sendable {
    public var section: LibrarySection
    public var folderId: String?
    public var query: String
    public var sort: LibrarySort

    public init(section: LibrarySection, folderId: String?, query: String, sort: LibrarySort) {
        self.section = section
        self.folderId = folderId
        self.query = query
        self.sort = sort
    }
}

public struct FolderDeletePlan: Equatable {
    public var parentId: String?
    public var notebookIds: [String]
    public var folderIds: [String]

    public init(parentId: String?, notebookIds: [String], folderIds: [String]) {
        self.parentId = parentId
        self.notebookIds = notebookIds
        self.folderIds = folderIds
    }
}

private func byName(_ aName: String, _ aId: String, _ bName: String, _ bId: String) -> Bool {
    let name = aName.compare(bName, options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
    if name == .orderedSame {
        return aId.compare(bId, options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en")) == .orderedAscending
    }
    return name == .orderedAscending
}

public func compareNotebooks(_ a: NotebookMeta, _ b: NotebookMeta, sort: LibrarySort, section: LibrarySection) -> Bool {
    if section == .recents, sort == .modified {
        let opened = (b.openedAt ?? "").compare(a.openedAt ?? "")
        if opened != .orderedSame { return opened == .orderedAscending }
        return a.id.compare(b.id) == .orderedAscending
    }
    if section == .trash, sort == .modified {
        let trashed = (b.trashedAt ?? "").compare(a.trashedAt ?? "")
        if trashed != .orderedSame { return trashed == .orderedAscending }
        return a.id.compare(b.id) == .orderedAscending
    }
    if sort == .name {
        let title = a.title.compare(b.title, options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
        if title != .orderedSame { return title == .orderedAscending }
        return a.id.compare(b.id) == .orderedAscending
    }
    let left = sort == .created ? b.createdAt : b.updatedAt
    let right = sort == .created ? a.createdAt : a.updatedAt
    let dated = left.compare(right)
    if dated != .orderedSame { return dated == .orderedAscending }
    return a.id.compare(b.id) == .orderedAscending
}

public func notebooksForView(_ notebooks: [NotebookMeta], _ query: LibraryViewQuery) -> [NotebookMeta] {
    let q = query.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let rows: [NotebookMeta]
    if !q.isEmpty, query.section != .trash {
        rows = notebooks.filter { $0.trashedAt == nil && $0.title.lowercased().contains(q) }
    } else if query.section == .trash {
        rows = notebooks.filter { $0.trashedAt != nil && (q.isEmpty || $0.title.lowercased().contains(q)) }
    } else if query.section == .recents {
        rows = notebooks.filter { $0.trashedAt == nil && $0.openedAt != nil }
    } else if query.section == .favourites {
        rows = notebooks.filter { $0.trashedAt == nil && $0.starred }
    } else {
        rows = notebooks.filter { $0.trashedAt == nil && $0.folderId == query.folderId }
    }
    return rows.sorted { compareNotebooks($0, $1, sort: query.sort, section: query.section) }
}

public func foldersForView(_ folders: [FolderMeta], _ query: LibraryViewQuery) -> [FolderMeta] {
    let q = query.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if query.section == .trash || query.section == .recents || query.section == .favourites {
        if q.isEmpty || query.section == .trash { return [] }
        return folders.filter { $0.name.lowercased().contains(q) }.sorted { byName($0.name, $0.id, $1.name, $1.id) }
    }
    if !q.isEmpty {
        return folders.filter { $0.name.lowercased().contains(q) }.sorted { byName($0.name, $0.id, $1.name, $1.id) }
    }
    return folders.filter { $0.parentId == query.folderId }.sorted { byName($0.name, $0.id, $1.name, $1.id) }
}

public func folderItemCount(folderId: String, folders: [FolderMeta], notebooks: [NotebookMeta]) -> Int {
    let nested = folders.filter { $0.parentId == folderId }.count
    let docs = notebooks.filter { $0.folderId == folderId && $0.trashedAt == nil }.count
    return nested + docs
}

public func folderTree(_ folders: [FolderMeta]) -> [FolderNode] {
    var byParent: [String?: [FolderMeta]] = [:]
    for folder in folders {
        byParent[folder.parentId, default: []].append(folder)
    }
    func build(_ parentId: String?, _ seen: Set<String>) -> [FolderNode] {
        let kids = (byParent[parentId] ?? []).filter { !seen.contains($0.id) }.sorted { byName($0.name, $0.id, $1.name, $1.id) }
        return kids.map { folder in
            var next = seen
            next.insert(folder.id)
            return FolderNode(folder: folder, children: build(folder.id, next))
        }
    }
    return build(nil, [])
}

public func breadcrumb(_ folders: [FolderMeta], folderId: String?) -> [Crumb] {
    var crumbs = [Crumb(id: nil, name: "Documents")]
    guard let folderId else { return crumbs }
    let byId = Dictionary(folders.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    var chain: [FolderMeta] = []
    var seen = Set<String>()
    var current = byId[folderId]
    while let folder = current, !seen.contains(folder.id) {
        seen.insert(folder.id)
        chain.append(folder)
        current = folder.parentId.flatMap { byId[$0] }
    }
    chain.reverse()
    for folder in chain {
        crumbs.append(Crumb(id: folder.id, name: folder.name))
    }
    return crumbs
}

public func canMoveFolder(_ folders: [FolderMeta], folderId: String, parentId: String?) -> Bool {
    guard let parentId else { return true }
    if parentId == folderId { return false }
    let byId = Dictionary(folders.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    var seen = Set<String>()
    var current: String? = parentId
    while let id = current {
        if id == folderId { return false }
        if seen.contains(id) { return false }
        seen.insert(id)
        current = byId[id]?.parentId
    }
    return true
}

public func planFolderDelete(_ folders: [FolderMeta], _ notebooks: [NotebookMeta], folderId: String) -> FolderDeletePlan {
    let folder = folders.first { $0.id == folderId }
    return FolderDeletePlan(
        parentId: folder?.parentId,
        notebookIds: notebooks.filter { $0.folderId == folderId }.map(\.id),
        folderIds: folders.filter { $0.parentId == folderId }.map(\.id)
    )
}

public func expiredTrashIds(
    _ notebooks: [(id: String, trashedAt: String?)],
    nowMs: Double,
    retentionMs: Double = trashRetentionMs
) -> [String] {
    notebooks.filter { notebook in
        guard let trashedAt = notebook.trashedAt, let trashed = parseMillis(trashedAt) else { return false }
        return nowMs - trashed > retentionMs
    }.map(\.id)
}

public func thumbDue(lastCaptureMs: Double?, nowMs: Double, reason: String) -> Bool {
    if reason == "first" || reason == "leave" { return true }
    guard let lastCaptureMs else { return true }
    return nowMs - lastCaptureMs >= thumbMinIntervalMs
}

public func formatLibraryDate(_ iso: String, now: Date) -> String {
    guard let date = parseDate(iso) else { return "" }
    let diffDays = Int(((startOfLocalDay(now).timeIntervalSince1970 - startOfLocalDay(date).timeIntervalSince1970) / 86_400).rounded())
    if diffDays == 0 {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "HH:mm"
        return "Today \(formatter.string(from: date))"
    }
    if diffDays == 1 { return "Yesterday" }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_GB")
    formatter.timeZone = TimeZone.current
    formatter.dateFormat = "d MMM"
    return formatter.string(from: date)
}

public func pageLabel(_ count: Int) -> String {
    count == 1 ? "1 page" : "\(count) pages"
}

/// Cloud rows win. A notebook that exists only on this iPad is added beside them.
/// A local file whose `cloudId` is already in the cloud list is not shown twice.
public func mergeLibraryRows(cloud: [NotebookMeta], local: [LocalNotebookMeta]) -> [NotebookMeta] {
    var byId: [String: NotebookMeta] = [:]
    for note in cloud {
        byId[note.id] = note
    }
    for meta in local {
        if let cloudId = meta.cloudId, byId[cloudId] != nil { continue }
        if byId[meta.id] != nil { continue }
        let linked = meta.cloudId != nil && (meta.baseVersion ?? 0) >= 1
        byId[meta.id] = notebookMeta(fromLocal: meta, linked: linked)
    }
    return Array(byId.values)
}

public func notebookMeta(fromLocal meta: LocalNotebookMeta, linked: Bool) -> NotebookMeta {
    NotebookMeta(
        id: meta.id,
        ownerId: meta.owner ?? "",
        title: meta.title,
        xoppPath: "",
        pdfPath: linked ? meta.cloudPdfPath : (meta.hasBackground ? LocalNotebookName.background : nil),
        pageCount: meta.pageCount,
        updatedAt: meta.updatedAt,
        createdAt: meta.createdAt,
        version: linked ? (meta.baseVersion ?? 0) : 0,
        folderId: meta.folderId,
        starred: meta.starred ?? false,
        thumbPath: nil,
        openedAt: meta.lastOpenedAt,
        trashedAt: meta.trashedAt
    )
}

/// Which cloud rows belong on screen for this account. Preview on the local space shows the seeded account.
public func libraryRowsForSpace(_ rows: [NotebookMeta], spaceId: String, previewOwnerId: String?) -> [NotebookMeta] {
    if spaceId == LibrarySpace.local {
        guard let previewOwnerId else { return [] }
        return rows.filter { $0.ownerId == previewOwnerId }
    }
    return rows.filter { $0.ownerId == spaceId }
}

public func duplicateTitle(_ title: String, taken: Set<String>) -> String {
    let base = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let stem = base.isEmpty ? "Untitled" : base
    var name = "\(stem) copy"
    var n = 2
    while taken.contains(name) {
        name = "\(stem) copy \(n)"
        n += 1
    }
    return name
}

private func startOfLocalDay(_ date: Date) -> Date {
    Calendar.current.startOfDay(for: date)
}

private func parseDate(_ iso: String) -> Date? {
    let withFraction = ISO8601DateFormatter()
    withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = withFraction.date(from: iso) { return date }
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]
    return plain.date(from: iso)
}

private func parseMillis(_ iso: String) -> Double? {
    parseDate(iso).map { $0.timeIntervalSince1970 * 1000 }
}
