import Foundation
import UIKit
import XoppCore
import XoppKallio
import XoppRender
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
    /// Web library status line: "Could not load the library." and the duplicate failure.
    var status: String?
    private let viewKey = "xournal-library-view"
    private var reloadGeneration = 0
    private var savingCopy = false

    private init() {
        let args = LaunchArgs.current
        if args.contains("-xwUITest"), args.contains("-xwResetLibrary") {
            // A reset UI-test library starts in the default grid, whatever layout an earlier test
            // left behind (#66: a list layout has no covers).
            UserDefaults.standard.removeObject(forKey: viewKey)
        }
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

    func resetForAccount() {
        section = .browse
        folderId = nil
        query = ""
        selecting = false
        selection.removeAll()
        notebooks = []
        folders = []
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
        if let memory = Self.cloudDirectory() as? InMemoryStore {
            memory.folders[folder.id] = folder
        } else if let store = Self.cloudDirectory() {
            let parent = folder.parentId
            let color = folder.color
            let now = folder.createdAt
            SyncEngine.shared.queue.async {
                _ = try? store.createFolder(name: trimmed, parentId: parent, color: color, now: now)
            }
        }
        Self.writeFolders(folders)
        return folder
    }

    func renameFolder(_ id: String, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].name = trimmed
        folders[index].updatedAt = LocalLayout.timestamp()
        let now = folders[index].updatedAt
        persistFolder(id, FolderPatch(name: .set(trimmed), updatedAt: .set(now)))
    }

    func recolorFolder(_ id: String, color: String) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].color = color
        folders[index].updatedAt = LocalLayout.timestamp()
        persistFolder(id, FolderPatch(color: .set(color), updatedAt: .set(folders[index].updatedAt)))
    }

    func deleteFolder(_ id: String) {
        let plan = planFolderDelete(folders, notebooks, folderId: id)
        if !plan.notebookIds.isEmpty { moveNotebooks(plan.notebookIds, to: plan.parentId) }
        for child in plan.folderIds {
            guard let index = folders.firstIndex(where: { $0.id == child }) else { continue }
            folders[index].parentId = plan.parentId
            persistFolder(child, FolderPatch(parentId: .set(plan.parentId), updatedAt: .set(LocalLayout.timestamp())))
        }
        folders.removeAll { $0.id == id }
        if let memory = Self.cloudDirectory() as? InMemoryStore {
            memory.folders[id] = nil
        } else if let store = Self.cloudDirectory() {
            SyncEngine.shared.queue.async { try? store.deleteFolder(id: id) }
        }
        Self.writeFolders(folders)
    }

    func moveNotebooks(_ ids: [String], to folderId: String?) {
        let now = LocalLayout.timestamp()
        for id in ids {
            patchRow(id) { $0.folderId = folderId; $0.updatedAt = now }
            persistNotebook(id, NotebookLibraryPatch(folderId: .set(folderId), updatedAt: .set(now))) { meta in
                meta.folderId = folderId
                meta.updatedAt = now
            }
        }
    }

    func setStarred(_ ids: [String], _ starred: Bool) {
        for id in ids {
            patchRow(id) { $0.starred = starred }
            persistNotebook(id, NotebookLibraryPatch(starred: .set(starred))) { $0.starred = starred }
        }
    }

    func trash(_ ids: [String]) {
        let now = LocalLayout.timestamp()
        for id in ids {
            patchRow(id) { $0.trashedAt = now }
            persistNotebook(id, NotebookLibraryPatch(trashedAt: .set(now))) { $0.trashedAt = now }
        }
        selection.subtract(ids)
        AppModel.shared.noteNotebooksRemoved(ids, permanent: false)
    }

    func restore(_ ids: [String]) {
        for id in ids {
            patchRow(id) { $0.trashedAt = nil }
            persistNotebook(id, NotebookLibraryPatch(trashedAt: .set(nil))) { $0.trashedAt = nil }
        }
    }

    func rename(_ id: String, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let now = LocalLayout.timestamp()
        let directory = LocalStore.directory.pinned()
        // An open `.kallio` notebook takes the title in its next save.
        let held = AppModel.shared.holdsKallio(id)
        directory.writer.async {
            if directory.documentKind(id: id) == .kallio {
                if !held, let url = directory.fileURL(id: id, name: LocalNotebookName.kallio) {
                    do {
                        try KallioLibrary.retitle(url, title: trimmed)
                    } catch {
                        NSLog("kallio-rename-failed %@ %@", id, String(describing: error))
                    }
                }
            } else if let data = try? directory.readDocument(id: id),
               let document = try? read(data: data) {
                replaceDocumentTitle(document, title: trimmed)
                if let xml = try? encodeXopp(document.saver.xml(document)) {
                    try? directory.writeDocument(id: id, data: xml)
                }
            }
            try? directory.patchMeta(id: id) { meta in
                meta.title = trimmed
                meta.updatedAt = now
            }
        }
        patchRow(id) { $0.title = trimmed; $0.updatedAt = now }
        persistNotebook(id, NotebookLibraryPatch(title: .set(trimmed), updatedAt: .set(now)), local: nil)
        AppModel.shared.noteNotebookRenamed(id, title: trimmed)
    }

    func duplicate(_ id: String) {
        guard let note = notebooks.first(where: { $0.id == id }) else { return }
        let title = duplicateTitle(note.title, taken: Set(notebooks.map(\.title)))
        let newId = LocalLayout.newNotebookId()
        let directory = LocalStore.directory.pinned()
        let cloud = Self.cloudDirectory()
        let sourcePath = note.xoppPath
        directory.writer.async {
            let now = LocalLayout.timestamp()
            var meta = LocalNotebookMeta(
                id: newId, title: title, pageCount: note.pageCount,
                createdAt: now, updatedAt: now, hasBackground: false, missingPdf: nil
            )
            do {
                if directory.documentKind(id: id) == .kallio {
                    try Self.copyKallio(from: id, meta: &meta, in: directory)
                } else if let data = try? directory.readDocument(id: id), !data.isEmpty {
                    try Self.store(xopp: data, meta: meta, in: directory)
                } else if let cloud, !sourcePath.isEmpty, let data = try? cloud.download(path: sourcePath) {
                    try Self.store(xopp: data, meta: meta, in: directory)
                } else {
                    throw LocalStoreError.unreadable
                }
            } catch {
                directory.removeNotebook(newId)
                Task { @MainActor in
                    LibraryStore.shared.status = "Could not duplicate that notebook."
                }
                return
            }
            let row = notebookMeta(fromLocal: meta, linked: false)
            Task { @MainActor in
                if LibraryStore.shared.status == "Could not duplicate that notebook." {
                    LibraryStore.shared.status = nil
                }
                LibraryStore.shared.notebooks.append(row)
            }
        }
    }

    /// A duplicate of a `.kallio` notebook is a copy of the file (the PDF is inside it, and so is
    /// anything this version does not understand). It keeps the manifest id: the library goes by the
    /// folder. On the writer queue.
    nonisolated private static func copyKallio(
        from id: String,
        meta: inout LocalNotebookMeta,
        in directory: LocalDirectory
    ) throws {
        guard let source = directory.fileURL(id: id, name: LocalNotebookName.kallio),
              let copy = directory.fileURL(id: meta.id, name: LocalNotebookName.kallio) else {
            throw LocalStoreError.badId
        }
        let fm = FileManager.default
        try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: source, to: copy)
        try? KallioLibrary.retitle(copy, title: meta.title)
        if let notebook = try? KallioNotebook.open(copy), notebook.pdfAsset != nil,
           let background = directory.fileURL(id: meta.id, name: LocalNotebookName.background),
           (try? notebook.extractPdf(to: background)) != nil {
            meta.hasBackground = true
            meta.pdfHash = notebook.pdfAsset?.sha
        }
        try directory.writeMeta(meta)
    }

    /// A new `.kallio` notebook from `.xopp` bytes; the bytes themselves if they will not convert
    /// (the next open tries again). On the writer queue.
    nonisolated private static func store(xopp: Data, meta: LocalNotebookMeta, in directory: LocalDirectory) throws {
        do {
            let document = try read(data: xopp)
            _ = try KallioLibrary.create(id: meta.id, in: directory, document: document, title: meta.title)
            try directory.writeMeta(meta)
        } catch {
            NSLog("kallio-duplicate-kept-xopp %@ %@", meta.id, String(describing: error))
            directory.removeNotebook(meta.id)
            try directory.storeNotebook(meta, xopp: xopp)
        }
    }

    /// Save a copy from the library card menu (`docs/SHARING.md`, Keeping work safe §3).
    /// Downloads the latest cloud copy when available (or uses the cached copy on this device),
    /// builds `<name> (YYYY-MM-DD).zip` or `.xopp`, and opens the system share sheet.
    func saveCopy(_ id: String) {
        guard !savingCopy, let note = notebooks.first(where: { $0.id == id }) else { return }
        savingCopy = true
        let title = note.title
        status = "Saving a copy of “\(title)”…"
        let directory = LocalStore.directory.pinned()
        let cloud = Self.cloudDirectory()
        let xoppPath = note.xoppPath
        let pdfPath = note.pdfPath
        // Cloud downloads must not hold the shared local-save queue; read local files on it, download elsewhere.
        DispatchQueue.global(qos: .userInitiated).async {
            let (localMeta, localPdf) = directory.writer.sync { () -> (LocalNotebookMeta?, Data?) in
                let localPdfURL = directory.fileURL(id: id, name: LocalNotebookName.background)
                return (
                    try? directory.readMeta(id: id),
                    localPdfURL.flatMap { try? Data(contentsOf: $0) }
                )
            }

            var xoppBytes: Data?
            var pdfBytes: Data?
            if let cloud, !xoppPath.isEmpty, localMeta?.unsent != true {
                if let downloaded = try? cloud.download(path: xoppPath), !downloaded.isEmpty {
                    xoppBytes = downloaded
                    if let pdfPath, !pdfPath.isEmpty {
                        pdfBytes = (try? cloud.download(path: pdfPath)) ?? localPdf
                    } else {
                        pdfBytes = localPdf
                    }
                }
            }
            if xoppBytes == nil,
               let localXopp = directory.writer.sync(execute: { try? KallioLibrary.xoppBytes(id: id, in: directory) }),
               !localXopp.isEmpty {
                xoppBytes = localXopp
                pdfBytes = localPdf
                // A `.kallio` copy may not have extracted its PDF yet.
                if pdfBytes == nil, let scratch = try? ShareStaging.folder(tmp: FileManager.default.temporaryDirectory) {
                    pdfBytes = KallioLibrary.pdfFile(id: id, in: directory, orExtractInto: scratch)
                        .flatMap { try? Data(contentsOf: $0) }
                    try? FileManager.default.removeItem(at: scratch)
                }
            }

            guard let xopp = xoppBytes, !xopp.isEmpty else {
                Task { @MainActor in
                    LibraryStore.shared.savingCopy = false
                    LibraryStore.shared.status = "This notebook is not on this device. Connect to the internet and try again."
                }
                return
            }

            do {
                let exported = try XournalExport.buildNotebookCopy(
                    title: title,
                    xopp: xopp,
                    pdf: pdfBytes
                )
                let folder = try ShareStaging.folder(tmp: FileManager.default.temporaryDirectory)
                let fileURL = folder.appendingPathComponent(exported.name)
                try exported.data.write(to: fileURL, options: [.atomic])
                Task { @MainActor in
                    LibraryStore.shared.savingCopy = false
                    guard let controller = AppModel.shared.topController() else {
                        try? FileManager.default.removeItem(at: folder)
                        LibraryStore.shared.status = "Could not save a copy. Please try again."
                        return
                    }
                    ShareController.present(
                        urls: [fileURL],
                        from: controller,
                        source: controller.view,
                        folder: folder
                    ) { completed in
                        Task { @MainActor in
                            if completed {
                                LibraryStore.shared.status = "Saved a copy of “\(title)”."
                            } else {
                                LibraryStore.shared.status = nil
                            }
                        }
                    }
                }
            } catch let exportError as XournalExportError {
                let message = exportError.localizedDescription
                Task { @MainActor in
                    LibraryStore.shared.savingCopy = false
                    LibraryStore.shared.status = message
                }
            } catch {
                Task { @MainActor in
                    LibraryStore.shared.savingCopy = false
                    LibraryStore.shared.status = "Could not save a copy. Please try again."
                }
            }
        }
    }

    func deleteForever(_ ids: [String]) {
        let doomed = notebooks.filter { ids.contains($0.id) }
        notebooks.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
        AppModel.shared.noteNotebooksRemoved(ids, permanent: true)
        let directory = LocalStore.directory.pinned()
        let store = Self.cloudDirectory()
        for note in doomed {
            directory.removeNotebook(note.id)
            FindInkSession.deleteIndex(notebookID: note.id, space: directory.spaceId)
        }
        guard let store else { return }
        SyncEngine.shared.queue.async {
            for note in doomed where note.version >= 1 {
                try? store.remove(meta: note)
            }
        }
    }

    func reload() {
        let local = LocalStore.list()
        let space = LocalStore.directory.spaceId
        guard let store = Self.cloudDirectory(), space != LibrarySpace.local || PreviewLibrary.isOn else {
            notebooks = local.map { notebookMeta(fromLocal: $0, linked: false) }
            folders = Self.readFolders()
            status = nil
            return
        }
        if let memory = store as? InMemoryStore {
            applyCloud(
                rows: (try? memory.list()) ?? [],
                folderRows: Array(memory.folders.values),
                local: local,
                space: space
            )
            status = nil
            return
        }
        reloadGeneration += 1
        let generation = reloadGeneration
        SyncEngine.shared.queue.async {
            var rows: [NotebookMeta]
            var folderRows: [FolderMeta]
            var loadFailed: Bool
            do {
                rows = try store.list()
                folderRows = try store.listFolders()
                loadFailed = false
            } catch {
                rows = []
                folderRows = []
                loadFailed = true
            }
            let expired = expiredTrashIds(
                rows.map { ($0.id, $0.trashedAt) },
                nowMs: Date().timeIntervalSince1970 * 1000
            )
            var visible = rows
            if !expired.isEmpty {
                for id in expired {
                    if let meta = rows.first(where: { $0.id == id }) {
                        try? store.remove(meta: meta)
                    }
                }
                visible = (try? store.list()) ?? rows.filter { !expired.contains($0.id) }
            }
            let signed = (try? store.createSignedUrls(
                paths: visible.compactMap(\.thumbPath),
                expiresIn: 3600
            )) ?? []
            Task { @MainActor in
                guard generation == self.reloadGeneration else { return }
                self.status = loadFailed ? "Could not load the library." : nil
                self.applyCloud(rows: visible, folderRows: folderRows, local: local, space: space)
                self.cacheSignedCovers(signed, rows: visible)
            }
        }
    }

    private func applyCloud(rows: [NotebookMeta], folderRows: [FolderMeta], local: [LocalNotebookMeta], space: String) {
        let owner = PreviewLibrary.isOn && space == LibrarySpace.local ? PreviewLibrary.ownerId : nil
        let cloud = libraryRowsForSpace(rows, spaceId: space, previewOwnerId: owner)
        notebooks = mergeLibraryRows(cloud: cloud, local: local)
        if folderRows.isEmpty && !PreviewLibrary.isOn && space == LibrarySpace.local {
            folders = Self.readFolders()
        } else if PreviewLibrary.isOn && space == LibrarySpace.local {
            folders = folderRows
        } else if space == LibrarySpace.local {
            folders = Self.readFolders()
        } else {
            folders = folderRows.filter { $0.ownerId == space }
        }
        if folders.isEmpty, space == LibrarySpace.local, !PreviewLibrary.isOn {
            folders = Self.readFolders()
        }
    }

    private func cacheSignedCovers(_ signed: [(path: String, signedUrl: String?)], rows: [NotebookMeta]) {
        let byPath = Dictionary(uniqueKeysWithValues: signed.compactMap { item -> (String, String)? in
            guard let url = item.signedUrl else { return nil }
            return (item.path, url)
        })
        for note in rows {
            guard let path = note.thumbPath, let urlString = byPath[path], let url = URL(string: urlString),
                  url.scheme == "https" || url.scheme == "http" else { continue }
            let id = note.id
            let stamp = note.updatedAt
            Task.detached {
                guard let data = try? Data(contentsOf: url), !data.isEmpty else { return }
                CoverMemory.storeDownloaded(data, id: id, updatedAt: stamp)
            }
        }
    }

    private func patchRow(_ id: String, _ body: (inout NotebookMeta) -> Void) {
        guard let index = notebooks.firstIndex(where: { $0.id == id }) else { return }
        body(&notebooks[index])
    }

    private func persistNotebook(
        _ id: String,
        _ patch: NotebookLibraryPatch,
        local: ((inout LocalNotebookMeta) -> Void)?
    ) {
        let directory = LocalStore.directory.pinned()
        let online = CloudSession.shared.online
        let version = notebooks.first { $0.id == id }?.version ?? 0
        if let local {
            directory.writer.async {
                guard (try? directory.readMeta(id: id)) != nil else { return }
                try? directory.patchMeta(id: id) { meta in
                    local(&meta)
                    if !online && (meta.baseVersion ?? 0) >= 1 { meta.unsent = true }
                }
            }
        }
        guard version >= 1, online, let store = Self.cloudDirectory() else { return }
        SyncEngine.shared.queue.async {
            _ = try? store.patchMeta(id: id, patch: patch)
        }
    }

    private func persistFolder(_ id: String, _ patch: FolderPatch) {
        if let memory = Self.cloudDirectory() as? InMemoryStore {
            _ = try? memory.updateFolder(id: id, patch: patch)
        } else if let store = Self.cloudDirectory() {
            SyncEngine.shared.queue.async { _ = try? store.updateFolder(id: id, patch: patch) }
        }
        Self.writeFolders(folders)
    }

    static func cloudDirectory() -> NotebookDirectory? {
        if PreviewLibrary.isOn { return CloudSession.shared.previewStore }
        if LocalStore.directory.spaceId != LibrarySpace.local { return AccessStore.shared.directory }
        return nil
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
    let memory = PreviewCloud.store
    for folder in seed.folders {
        memory.folders[folder.id] = folder
    }
    for note in seed.notebooks {
        var stored = note
        let path = "\(PreviewLibrary.ownerId)/\(note.id)/1.xopp"
        stored.xoppPath = path
        memory.notebooks[note.id] = stored
        if !bytes.isEmpty { memory.files[path] = bytes }
        if note.id == PreviewLibrarySeed.remote { continue }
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
        if directory.documentKind(id: note.id) == nil, !bytes.isEmpty {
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
    /// In the preview directory only. Opening it downloads onto this iPad.
    static let remote = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb9"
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
            note(PreviewLibrarySeed.remote, "Remote lecture", pages: 1, folder: nil, updated: at(0, 8, 0), created: at(-1, 8, 0)),
        ]
        return (folders, notebooks)
    }
}
