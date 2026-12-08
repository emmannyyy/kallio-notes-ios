import Foundation
import UIKit
import XoppCore
import XoppKallio
import XoppRender
import XoppSync

enum LocalStoreError: Error, Equatable {
    case unreadable
    case locked
    case badId
    case refused(String)
}

/// `Application Support/Notebooks/<space>/<id>/`. UI tests use `Application Support/UITest/Notebooks`.
/// A notebook left in `Application Support/Xournal/current/` is moved in on launch.
enum LocalStore {
    static let lastOpenedKey = "xournal-last-notebook"
    static let uiTestLastOpenedKey = "xournal-last-notebook-uitest"
    static let savedTabsBaseKey = "xournal-open-tabs"
    static let uiTestSavedTabsBaseKey = "xournal-open-tabs-uitest"

    static var isUITest: Bool {
        LaunchArgs.current.contains("-xwUITest")
    }

    private static var applicationSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    /// The owner's library. Reset never deletes this.
    static let realRoot: URL = LibraryRoots.notebooksRoot(applicationSupport: applicationSupport, uiTest: false)

    static let root: URL = LibraryRoots.notebooksRoot(applicationSupport: applicationSupport, uiTest: isUITest)

    static let directory = LocalDirectory(root: root)

    static var legacyURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Xournal/current", isDirectory: true)
    }

    static var openedKey: String {
        let base = isUITest ? uiTestLastOpenedKey : lastOpenedKey
        return "\(base)-\(directory.spaceId)"
    }

    static var savedTabsKey: String {
        let base = isUITest ? uiTestSavedTabsBaseKey : savedTabsBaseKey
        return "\(base)-\(directory.spaceId)"
    }

    static var lastOpenedId: String? {
        get { UserDefaults.standard.string(forKey: openedKey) }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue, forKey: openedKey)
            } else {
                UserDefaults.standard.removeObject(forKey: openedKey)
            }
        }
    }

    static func loadSavedTabs() -> PersistedTabs? {
        guard let data = UserDefaults.standard.data(forKey: savedTabsKey) else { return nil }
        return TabStoreState.decodePersisted(data)
    }

    static func saveTabs(_ persisted: PersistedTabs) {
        if persisted.tabs.isEmpty {
            UserDefaults.standard.removeObject(forKey: savedTabsKey)
            return
        }
        if let data = TabStoreState.encodePersisted(persisted) {
            UserDefaults.standard.set(data, forKey: savedTabsKey)
        }
    }

    static func clearSavedTabs() {
        UserDefaults.standard.removeObject(forKey: savedTabsKey)
    }

    /// Signed-in notebooks live under their user id. Nil keeps the Local space.
    static func useAccount(_ ownerId: String?) {
        directory.useSpace(ownerId)
    }

    /// Drops the remembered tabs and last notebook of a deleted account.
    static func forgetAccount(_ ownerId: String) {
        let tabs = isUITest ? uiTestSavedTabsBaseKey : savedTabsBaseKey
        let opened = isUITest ? uiTestLastOpenedKey : lastOpenedKey
        UserDefaults.standard.removeObject(forKey: "\(tabs)-\(ownerId)")
        UserDefaults.standard.removeObject(forKey: "\(opened)-\(ownerId)")
    }

    static func list() -> [LocalNotebookMeta] {
        (try? directory.list()) ?? []
    }

    static func rememberOpen(_ id: String) {
        lastOpenedId = id
    }

    /// Deletes the UI-test library only. A no-op unless that root is the one in use.
    static func reset() {
        #if DEBUG
        guard LibraryRoots.resetIfTestRoot(activeRoot: root, realRoot: realRoot) else { return }
        FindInkSession.location.removeTestSpaces()
        lastOpenedId = nil
        clearSavedTabs()
        #endif
    }

    @discardableResult
    static func migrateIfNeeded() -> String? {
        if isUITest { return nil }
        directory.migrateFlatNotebooks()
        directory.migrateIdCase()
        // Converted notebooks keep their old `.xopp` for 14 days. Opening each one to check it
        // stays off the main thread and in turn with saves.
        directory.writer.async {
            directory.removeExpiredLegacyBackups { url in
                (try? KallioNotebook.open(url))?.recovered == false
            }
        }
        var id = LocalLayout.newNotebookId()
        let taken = Set(list().map(\.id))
        if taken.contains(id) {
            id = LocalLayout.migrationId(taken: taken, preferred: id)
        }
        guard let meta = try? directory.migrateLegacy(at: legacyURL, now: LocalLayout.timestamp(), id: id) else {
            return nil
        }
        if lastOpenedId == nil { lastOpenedId = meta.id }
        return meta.id
    }

    static func pdfURL(id: String) -> URL? {
        guard directory.hasBackground(id: id) else { return nil }
        return directory.fileURL(id: id, name: LocalNotebookName.background)
    }

    static func thumbnailURL(id: String) -> URL? {
        let url = directory.fileURL(id: id, name: LocalNotebookName.thumbnail)
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    static func create(meta: LocalNotebookMeta, xopp: Data) throws {
        try directory.makeNotebook(meta, xopp: xopp)
        rememberOpen(meta.id)
    }

    /// Copies `source` to `incoming.pdf` and checks it opens. Does not touch `background.pdf`.
    static func stagePDF(_ source: URL, notebook id: String) throws -> (url: URL, pageCount: Int) {
        guard let staged = directory.fileURL(id: id, name: LocalNotebookName.incoming) else {
            throw LocalStoreError.badId
        }
        let folder = staged.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if source.standardizedFileURL == staged.standardizedFileURL {
            let count = try validatePDF(staged)
            return (staged, count)
        }
        if FileManager.default.fileExists(atPath: staged.path) {
            try FileManager.default.removeItem(at: staged)
        }
        try FileManager.default.copyItem(at: source, to: staged)
        do {
            let count = try validatePDF(staged)
            return (staged, count)
        } catch {
            discardStagedPDF(id)
            throw error
        }
    }

    /// Replaces `background.pdf` with the staged file. Call only after `stagePDF` succeeded.
    static func commitStagedPDF(_ id: String) throws -> URL {
        guard let staged = directory.fileURL(id: id, name: LocalNotebookName.incoming),
              let pdf = directory.fileURL(id: id, name: LocalNotebookName.background) else {
            throw LocalStoreError.badId
        }
        if staged.standardizedFileURL == pdf.standardizedFileURL { return pdf }
        // In turn with saves: a `.kallio` save reads this file on the writer queue.
        try directory.writer.sync {
            if FileManager.default.fileExists(atPath: pdf.path) {
                _ = try FileManager.default.replaceItemAt(pdf, withItemAt: staged)
            } else {
                try FileManager.default.moveItem(at: staged, to: pdf)
            }
        }
        return pdf
    }

    static func discardStagedPDF(_ id: String) {
        guard let staged = directory.fileURL(id: id, name: LocalNotebookName.incoming) else { return }
        if FileManager.default.fileExists(atPath: staged.path) {
            try? FileManager.default.removeItem(at: staged)
        }
    }

    static func removeNotebook(_ id: String) {
        let space = directory.spaceId
        directory.removeNotebook(id)
        FindInkSession.deleteIndex(notebookID: id, space: space)
        if lastOpenedId == id { lastOpenedId = nil }
    }

    struct OpenedPDF {
        var id: String
        var document: XoppDocument
        var handle: PdfDocumentHandle
        var title: String
        var notebook: KallioNotebook
    }

    /// New notebook from a PDF, embedded in its `doc.kallio`. Runs off the main thread.
    static func createFromPDF(
        source: URL,
        displayName: String,
        pdfHash: String? = nil,
        title explicitTitle: String? = nil,
        onPage: ((Int, Int) -> Void)? = nil
    ) throws -> OpenedPDF {
        let id = LocalLayout.newNotebookId()
        do {
            _ = try stagePDF(source, notebook: id)
            let stored = try commitStagedPDF(id)
            let hash = pdfHash ?? (try? PdfHash.sha256Hex(url: stored))
            let handle = try PdfDocumentHandle(url: stored, onPage: onPage)
            let sizes = handle.pageSizes.map { (width: $0.width, height: $0.height) }
            let document = documentFromPdf(filename: displayName, pages: sizes)
            let now = LocalLayout.timestamp()
            let title = explicitTitle ?? titleFromFilename(displayName)
            let meta = LocalNotebookMeta(
                id: id,
                title: title,
                pageCount: document.pages.count,
                createdAt: now,
                updatedAt: now,
                hasBackground: true,
                missingPdf: nil,
                pdfHash: hash
            )
            let notebook = try KallioLibrary.create(
                id: id,
                in: directory,
                document: document,
                title: title,
                pdfName: displayName
            )
            try directory.writeMeta(meta)
            rememberOpen(id)
            return OpenedPDF(id: id, document: document, handle: handle, title: title, notebook: notebook)
        } catch {
            discardStagedPDF(id)
            removeNotebook(id)
            throw error
        }
    }

    static func recordPdfHash(_ hash: String, for notebookId: String) {
        let dir = directory.pinned()
        dir.writer.async {
            guard var meta = try? dir.readMeta(id: notebookId) else { return }
            meta.pdfHash = hash
            try? dir.writeMeta(meta)
        }
    }

    static func prepareToRead(
        _ url: URL,
        extraBytes: Int = 0,
        tooLarge: String = "That notebook is too large to open on this iPad."
    ) throws {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .volumeAvailableCapacityForImportantUsageKey]
        let values = try url.resourceValues(forKeys: keys)
        let size = values.fileSize ?? 0
        if let message = ImportGuard.message(
            byteCount: size,
            availableBytes: values.volumeAvailableCapacityForImportantUsage,
            extraBytes: extraBytes,
            tooLarge: tooLarge
        ) {
            throw LocalStoreError.refused(message)
        }
    }

    /// Removes an "Open in" Inbox copy or a file we staged under tmp, after a successful import.
    static func deleteImportedCopy(_ url: URL) {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let inbox = docs.appendingPathComponent("Inbox", isDirectory: true).path
        let temporary = FileManager.default.temporaryDirectory.path
        guard ImportCleanup.isDisposable(path: url.path, inbox: inbox, temporary: temporary) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private static func validatePDF(_ url: URL) throws -> Int {
        guard let document = CGPDFDocument(url as CFURL) else { throw LocalStoreError.unreadable }
        if document.isEncrypted, !document.isUnlocked, !document.unlockWithPassword("") {
            throw LocalStoreError.locked
        }
        guard document.numberOfPages > 0 else { throw LocalStoreError.unreadable }
        return document.numberOfPages
    }
}
