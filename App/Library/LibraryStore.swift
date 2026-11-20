import Foundation
import XoppCore
import XoppSync

/// The library the screen shows. Preview mode (`-xwLibraryPreview`) is an in-memory directory
/// with the same notebooks as the web's `?library=preview`, written onto the UI-test disk so they open.
@MainActor
@Observable
final class LibraryStore {
    static let shared = LibraryStore()

    var folders: [FolderMeta] = []
    var notebooks: [NotebookMeta] = []
    var section: LibrarySection = .browse
    var folderId: String?
    var query = ""
    var sort: LibrarySort = .modified
    var viewMode: LibraryViewMode
    var selecting = false
    var selection: Set<String> = []
    private let viewKey = "xournal-library-view"

    private init() {
        let stored = UserDefaults.standard.string(forKey: viewKey)
        viewMode = stored == "list" ? .list : .grid
    }

    var crumbs: [Crumb] {
        if section != .browse || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if !query.isEmpty { return [Crumb(id: nil, name: "Search")] }
            switch section {
            case .recents: return [Crumb(id: nil, name: "Recents")]
            case .favourites: return [Crumb(id: nil, name: "Favourites")]
            case .trash: return [Crumb(id: nil, name: "Trash")]
            case .browse: break
            }
        }
        return breadcrumb(folders, folderId: folderId)
    }

    var shownFolders: [FolderMeta] {
        foldersForView(folders, LibraryViewQuery(section: section, folderId: folderId, query: query, sort: sort))
    }

    var shownNotebooks: [NotebookMeta] {
        notebooksForView(notebooks, LibraryViewQuery(section: section, folderId: folderId, query: query, sort: sort))
    }

    func setView(_ mode: LibraryViewMode) {
        viewMode = mode
        UserDefaults.standard.set(mode == .list ? "list" : "grid", forKey: viewKey)
    }

    func openSection(_ next: LibrarySection) {
        section = next
        folderId = nil
        selecting = false
        selection.removeAll()
    }

    func openFolder(_ id: String) {
        section = .browse
        folderId = id
        query = ""
    }

    func openCrumb(_ id: String?) {
        section = .browse
        folderId = id
        query = ""
    }

    @discardableResult
    func createFolder(name: String, parentId: String? = nil) -> FolderMeta? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let now = LocalLayout.timestamp()
        let folder = FolderMeta(
            id: LocalLayout.newNotebookId(),
            ownerId: PreviewLibrary.isOn ? PreviewLibrary.ownerId : (LocalStore.directory.spaceId),
            parentId: parentId ?? folderId,
            name: trimmed,
            color: "#4c8dff",
            createdAt: now,
            updatedAt: now
        )
        folders.append(folder)
        Self.writeFolders(folders)
        return folder
    }

    func moveNotebooks(_ ids: [String], to folderId: String?) {
        for id in ids {
            update(id) { meta in
                meta.folderId = folderId
                meta.updatedAt = LocalLayout.timestamp()
            }
        }
        reload()
    }

    func setStarred(_ ids: [String], _ starred: Bool) {
        for id in ids {
            update(id) { $0.starred = starred }
        }
        reload()
    }

    func trash(_ ids: [String]) {
        let now = LocalLayout.timestamp()
        for id in ids {
            update(id) { $0.trashedAt = now }
        }
        selection.subtract(ids)
        reload()
    }

    func restore(_ ids: [String]) {
        for id in ids {
            update(id) { $0.trashedAt = nil }
        }
        reload()
    }

    func rename(_ id: String, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let directory = LocalStore.directory
        if let data = try? directory.readDocument(id: id),
           let document = try? read(data: data) {
            replaceDocumentTitle(document, title: trimmed)
            if let xml = try? encodeXopp(document.saver.xml(document)) {
                try? directory.writeDocument(id: id, data: xml)
            }
        }
        update(id) {
            $0.title = trimmed
            $0.updatedAt = LocalLayout.timestamp()
        }
        reload()
    }

    func deleteForever(_ ids: [String]) {
        for id in ids {
            LocalStore.directory.removeNotebook(id)
        }
        reload()
    }

    func reload() {
        notebooks = Self.readNotebooks()
        folders = Self.readFolders()
        if PreviewLibrary.isOn {
            for note in notebooks where note.version >= 1 {
                CloudSession.shared.previewStore.notebooks[note.id] = note
            }
        }
    }

    private func update(_ id: String, _ body: (inout LocalNotebookMeta) -> Void) {
        guard var meta = try? LocalStore.directory.readMeta(id: id) else { return }
        body(&meta)
        try? LocalStore.directory.writeMeta(meta)
    }

    private static func readNotebooks() -> [NotebookMeta] {
        LocalStore.list().map(cloudMeta)
    }

    private static func readFolders() -> [FolderMeta] {
        guard let url = folderFile() else { return [] }
        guard let data = try? Data(contentsOf: url) else { return [] }
        let stored = (try? JSONDecoder().decode([StoredFolder].self, from: data)) ?? []
        return stored.map { $0.meta }
    }

    private static func writeFolders(_ folders: [FolderMeta]) {
        guard let url = folderFile() else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let stored = folders.map(StoredFolder.init)
        if let data = try? JSONEncoder().encode(stored) {
            try? data.write(to: url, options: [.atomic])
        }
    }

    private static func folderFile() -> URL? {
        LocalStore.root
            .appendingPathComponent(LocalStore.directory.spaceId, isDirectory: true)
            .appendingPathComponent("folders.json")
    }

    private static func cloudMeta(_ local: LocalNotebookMeta) -> NotebookMeta {
        NotebookMeta(
            id: local.id,
            ownerId: local.owner ?? "",
            title: local.title,
            xoppPath: "",
            pdfPath: local.hasBackground ? LocalNotebookName.background : nil,
            pageCount: local.pageCount,
            updatedAt: local.updatedAt,
            createdAt: local.createdAt,
            version: local.baseVersion ?? 0,
            folderId: local.folderId,
            starred: local.starred ?? false,
            thumbPath: nil,
            openedAt: local.lastOpenedAt,
            trashedAt: local.trashedAt
        )
    }

    private static func localMeta(_ note: NotebookMeta) -> LocalNotebookMeta {
        LocalNotebookMeta(
            id: note.id,
            title: note.title,
            pageCount: note.pageCount,
            createdAt: note.createdAt,
            updatedAt: note.updatedAt,
            hasBackground: false,
            missingPdf: nil,
            owner: note.ownerId,
            cloudId: note.version > 0 ? note.id : nil,
            baseVersion: note.version > 0 ? note.version : nil,
            unsent: false,
            folderId: note.folderId,
            starred: note.starred,
            trashedAt: note.trashedAt,
            lastOpenedAt: note.openedAt,
            byteSize: nil
        )
    }
}

private struct StoredFolder: Codable {
    var id: String
    var ownerId: String
    var parentId: String?
    var name: String
    var color: String?
    var createdAt: String
    var updatedAt: String

    init(_ folder: FolderMeta) {
        id = folder.id
        ownerId = folder.ownerId
        parentId = folder.parentId
        name = folder.name
        color = folder.color
        createdAt = folder.createdAt
        updatedAt = folder.updatedAt
    }

    var meta: FolderMeta {
        FolderMeta(
            id: id,
            ownerId: ownerId,
            parentId: parentId,
            name: name,
            color: color,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

/// Disk seed for `-xwLibraryPreview`. Not isolated to the main actor: `AppModel` calls it at launch.
func installPreviewLibrary() {
    guard PreviewLibrary.isOn else { return }
    let directory = LocalStore.directory
    let seed = PreviewLibrary.seed(now: Date())
    let document = blankLinedDocument()
    let bytes = (try? encodeXopp(document.saver.xml(document))) ?? Data()
    let space = LocalStore.root
        .appendingPathComponent(directory.spaceId, isDirectory: true)
    try? FileManager.default.createDirectory(at: space, withIntermediateDirectories: true)
    let folderURL = space.appendingPathComponent("folders.json")
    if let data = try? JSONEncoder().encode(seed.folders.map(StoredFolder.init)) {
        try? data.write(to: folderURL, options: [.atomic])
    }
    for note in seed.notebooks {
        let meta = LocalNotebookMeta(
            id: note.id,
            title: note.title,
            pageCount: note.pageCount,
            createdAt: note.createdAt,
            updatedAt: note.updatedAt,
            hasBackground: false,
            missingPdf: nil,
            owner: note.ownerId,
            cloudId: note.id,
            baseVersion: note.version,
            unsent: false,
            folderId: note.folderId,
            starred: note.starred,
            trashedAt: note.trashedAt,
            lastOpenedAt: note.openedAt
        )
        if (try? directory.readDocument(id: note.id)) == nil, !bytes.isEmpty {
            try? directory.makeNotebook(meta, xopp: bytes)
        } else {
            try? directory.writeMeta(meta)
        }
    }
}

enum PreviewLibrarySeed {
    static let physics = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1"
    static let chemistry = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2"
    static let kinematics = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1"
    static let marking = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2"
    static let organic = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb3"
    static let forces = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb4"
    static let quiz = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5"
    static let graph = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb6"
    static let draft = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7"
    static let practical = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb8"
}

extension PreviewLibrary {
    static func seed(now: Date) -> (folders: [FolderMeta], notebooks: [NotebookMeta]) {
        func at(_ day: Int, _ hour: Int, _ minute: Int) -> String {
            let date = Calendar(identifier: .gregorian).date(byAdding: .day, value: day, to: now) ?? now
            var parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
            parts.hour = hour
            parts.minute = minute
            let stamp = Calendar(identifier: .gregorian).date(from: parts) ?? date
            return LocalLayout.timestamp(stamp)
        }
        let folders = [
            FolderMeta(id: PreviewLibrarySeed.physics, ownerId: ownerId, parentId: nil, name: "Physics", color: "#4c8dff", createdAt: at(-40, 9, 0), updatedAt: at(-2, 11, 0)),
            FolderMeta(id: PreviewLibrarySeed.chemistry, ownerId: ownerId, parentId: nil, name: "Chemistry", color: "#34c759", createdAt: at(-30, 9, 0), updatedAt: at(-4, 11, 0)),
        ]
        func note(_ id: String, _ title: String, pages: Int, folder: String?, updated: String, created: String, starred: Bool = false, opened: String? = nil, trashed: String? = nil) -> NotebookMeta {
            NotebookMeta(
                id: id, ownerId: ownerId, title: title, xoppPath: "", pdfPath: nil, pageCount: pages,
                updatedAt: updated, createdAt: created, version: 1, folderId: folder, starred: starred,
                openedAt: opened, trashedAt: trashed
            )
        }
        let notebooks = [
            note(PreviewLibrarySeed.kinematics, "Kinematics worksheet", pages: 8, folder: nil, updated: at(-1, 16, 10), created: at(-20, 9, 0), opened: at(-1, 16, 40)),
            note(PreviewLibrarySeed.marking, "Marking notes", pages: 4, folder: nil, updated: at(0, 14, 2), created: at(-3, 9, 0), starred: true, opened: at(0, 14, 5)),
            note(PreviewLibrarySeed.quiz, "Weekly quiz", pages: 2, folder: nil, updated: at(0, 9, 15), created: at(-1, 9, 0)),
            note(PreviewLibrarySeed.graph, "Graph paper", pages: 6, folder: nil, updated: at(-10, 9, 0), created: at(-10, 9, 0)),
            note(PreviewLibrarySeed.forces, "Forces and motion", pages: 11, folder: PreviewLibrarySeed.physics, updated: at(-2, 18, 20), created: at(-15, 9, 0)),
            note(PreviewLibrarySeed.practical, "Practical planning", pages: 3, folder: PreviewLibrarySeed.physics, updated: at(-6, 12, 0), created: at(-12, 9, 0)),
            note(PreviewLibrarySeed.organic, "Organic mechanisms", pages: 9, folder: PreviewLibrarySeed.chemistry, updated: at(-4, 15, 0), created: at(-18, 9, 0)),
            note(PreviewLibrarySeed.draft, "Old draft", pages: 1, folder: nil, updated: at(-2, 8, 0), created: at(-2, 8, 0), trashed: at(-1, 8, 0)),
        ]
        return (folders, notebooks)
    }
}
