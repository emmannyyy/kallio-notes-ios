import Foundation
import UIKit
import XoppCore
import XoppRender
import XoppSync

enum LocalStoreError: Error, Equatable {
    case unreadable
    case locked
    case badId
}

/// `Application Support/Notebooks/<id>/{doc.xopp, background.pdf, meta.json, thumb.png}`.
/// A notebook left in `Application Support/Xournal/current/` is moved in on launch.
enum LocalStore {
    static let lastOpenedKey = "xournal-last-notebook"

    static let root: URL = {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Notebooks", isDirectory: true)
    }()

    static let directory = LocalDirectory(root: root)

    static var legacyURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Xournal/current", isDirectory: true)
    }

    static var lastOpenedId: String? {
        get { UserDefaults.standard.string(forKey: lastOpenedKey) }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue, forKey: lastOpenedKey)
            } else {
                UserDefaults.standard.removeObject(forKey: lastOpenedKey)
            }
        }
    }

    static func list() -> [LocalNotebookMeta] {
        (try? directory.list()) ?? []
    }

    static func rememberOpen(_ id: String) {
        lastOpenedId = id
    }

    /// Deletes the library and the legacy `current/` folder. UI tests pass `-xwResetLibrary`.
    static func reset() {
        let fm = FileManager.default
        if fm.fileExists(atPath: root.path) {
            try? fm.removeItem(at: root)
        }
        if fm.fileExists(atPath: legacyURL.path) {
            try? fm.removeItem(at: legacyURL)
        }
        lastOpenedId = nil
    }

    @discardableResult
    static func migrateIfNeeded() -> String? {
        let taken = Set(list().map(\.id))
        let id = LocalLayout.migrationId(taken: taken)
        guard let meta = try? directory.migrateLegacy(at: legacyURL, now: LocalLayout.timestamp(), id: id) else {
            return nil
        }
        if lastOpenedId == nil { lastOpenedId = meta.id }
        return meta.id
    }

    static func documentURL(id: String) -> URL? {
        directory.fileURL(id: id, name: LocalNotebookName.document)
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
        guard let folder = LocalLayout.notebookDirectory(root: root, id: id),
              let staged = directory.fileURL(id: id, name: LocalNotebookName.incoming) else {
            throw LocalStoreError.badId
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: staged.path) {
            try FileManager.default.removeItem(at: staged)
        }
        if source.standardizedFileURL == staged.standardizedFileURL {
            let count = try validatePDF(staged)
            return (staged, count)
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
        if FileManager.default.fileExists(atPath: pdf.path) {
            _ = try FileManager.default.replaceItemAt(pdf, withItemAt: staged)
        } else {
            try FileManager.default.moveItem(at: staged, to: pdf)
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
        guard let folder = LocalLayout.notebookDirectory(root: root, id: id) else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    struct OpenedPDF {
        var id: String
        var document: XoppDocument
        var handle: PdfDocumentHandle
        var title: String
    }

    /// New notebook from a PDF. Runs off the main thread. The page cache is warmed
    /// before the document is returned, so the first autosave rewrites one page.
    static func createFromPDF(
        source: URL,
        displayName: String,
        onPage: ((Int, Int) -> Void)? = nil
    ) throws -> OpenedPDF {
        let id = UUID().uuidString
        do {
            _ = try stagePDF(source, notebook: id)
            let stored = try commitStagedPDF(id)
            let handle = try PdfDocumentHandle(url: stored, onPage: onPage)
            let sizes = handle.pageSizes.map { (width: $0.width, height: $0.height) }
            let document = documentFromPdf(filename: displayName, pages: sizes)
            let xml = document.saver.xml(document)
            let data = try encodeXopp(xml)
            let now = LocalLayout.timestamp()
            let title = titleFromFilename(displayName)
            let meta = LocalNotebookMeta(
                id: id,
                title: title,
                pageCount: document.pages.count,
                createdAt: now,
                updatedAt: now,
                hasBackground: true,
                missingPdf: nil
            )
            try directory.storeNotebook(meta, xopp: data)
            rememberOpen(id)
            return OpenedPDF(id: id, document: document, handle: handle, title: title)
        } catch {
            discardStagedPDF(id)
            removeNotebook(id)
            throw error
        }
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
