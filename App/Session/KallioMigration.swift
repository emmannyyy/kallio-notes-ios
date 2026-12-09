import Foundation
import XoppCore
import XoppKallio
import XoppRender
import XoppSync

private struct KallioCheckFailure: Error, CustomStringConvertible {
    var description: String
}

/// The app's side of `.kallio` notebooks: create, open, convert from `.xopp`, and the places that
/// still need `.xopp` bytes. The renames themselves are `LocalDirectory`'s.
///
/// Everything here runs off the main thread on notebooks no session holds yet.
enum KallioLibrary {
    static let recoveredNotice = "This notebook was recovered from an interrupted save. Your last few seconds of changes may be missing."
    static let readOnlyNotice = "Made with a newer version of Kallio Notes. Update the app to edit it."
    static let tooNewMessage = "This notebook was made with a newer version of Kallio Notes. Update the app to open it."
    static let damagedMessage = "This notebook is damaged and can't be opened."
    static let notKallioMessage = "This file isn't a Kallio notebook."

    /// A banner that only informs (no "Choose PDF").
    static func isNotice(_ banner: String) -> Bool {
        banner == recoveredNotice || banner == readOnlyNotice
    }

    static var generator: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "Kallio Notes iPad \(version) (\(build))"
    }

    static func saveInput(title: String, bookmarks: [String: String], pdf: URL?) -> KallioSaveInput {
        KallioSaveInput(title: title, bookmarks: bookmarks, pdf: pdf, generator: generator)
    }

    /// The manifest id must be a UUID. Older folders such as `migrated-current` get a fresh one:
    /// the library goes by the folder name, not by this id.
    private static func manifestId(_ folderId: String) -> String? {
        UUID(uuidString: folderId) == nil ? nil : folderId.lowercased()
    }

    // MARK: - New notebooks

    /// Writes `doc.kallio` for `document`, which becomes the notebook's own. The writer puts the file
    /// under its name only once it is complete. `background.pdf`, if the folder has one, is embedded
    /// under `pdfName`.
    static func create(
        id: String,
        in store: LocalDirectory,
        document: XoppDocument,
        title: String,
        pdfName: String? = nil,
        bookmarks: [String: String] = [:]
    ) throws -> KallioNotebook {
        guard let url = store.fileURL(id: id, name: LocalNotebookName.kallio) else {
            throw LocalStoreError.badId
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let background = backgroundPdf(id: id, in: store)
        let notebook = try withPdf(background, named: pdfName) { pdf in
            try KallioNotebook.create(
                at: url,
                from: document,
                notebookId: manifestId(id),
                input: saveInput(title: title, bookmarks: bookmarks, pdf: pdf)
            )
        }
        if let background { _ = try? notebook.warmPdfKey(background) }
        return notebook
    }

    private static func backgroundPdf(id: String, in store: LocalDirectory) -> URL? {
        store.hasBackground(id: id) ? store.fileURL(id: id, name: LocalNotebookName.background) : nil
    }

    /// The PDF is stored under the file name it is passed with. A hard link keeps the original name
    /// without copying `background.pdf`; if linking fails the PDF is stored as `background.pdf`.
    private static func withPdf<Result>(
        _ pdf: URL?,
        named name: String?,
        _ body: (URL?) throws -> Result
    ) rethrows -> Result {
        guard let pdf, let name, !name.isEmpty, ShareFileName.pdf(name) != pdf.lastPathComponent else {
            return try body(pdf)
        }
        let folder = pdf.deletingLastPathComponent()
            .appendingPathComponent("pdf-name-\(UUID().uuidString.lowercased())", isDirectory: true)
        let link = folder.appendingPathComponent(ShareFileName.pdf(name))
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.linkItem(at: pdf, to: link)
        } catch {
            return try body(pdf)
        }
        return try body(link)
    }

    static func pdfName(_ document: XoppDocument) -> String? {
        for page in document.pages {
            if case .pdf(_, let filename, _) = page.background, let filename, !filename.isEmpty {
                return PdfLookup.basename(filename)
            }
        }
        return nil
    }

    // MARK: - Opening

    struct Opened {
        var document: XoppDocument
        /// Nil when the notebook is still a `.xopp` (its conversion failed).
        var notebook: KallioNotebook?
        var banner: String?
    }

    /// Reads a stored notebook, converting a `.xopp` one first. Not on the main thread and not on
    /// `store.writer`.
    static func open(id: String, in store: LocalDirectory) throws -> Opened {
        if store.documentKind(id: id) == .xopp {
            migrate(id: id, in: store)
        }
        guard store.documentKind(id: id) == .kallio else {
            let data = try store.readDocument(id: id)
            let document = try read(data: data)
            _ = document.saver.xml(document)
            return Opened(document: document, notebook: nil, banner: nil)
        }
        guard let url = store.fileURL(id: id, name: LocalNotebookName.kallio) else {
            throw LocalStoreError.badId
        }
        let notebook: KallioNotebook
        do {
            notebook = try KallioNotebook.open(url)
        } catch KallioOpenError.tooNew {
            throw LocalStoreError.refused(tooNewMessage)
        } catch {
            NSLog("kallio-open-failed %@ %@", id, String(describing: error))
            throw LocalStoreError.refused(damagedMessage)
        }
        preparePdf(notebook, id: id, in: store)
        var banner: String?
        if notebook.readOnly {
            banner = readOnlyNotice
        } else if notebook.recovered {
            banner = recoveredNotice
        }
        return Opened(document: notebook.document, notebook: notebook, banner: banner)
    }

    /// Makes `background.pdf` the working copy of the notebook's PDF, so the rest of the app can open
    /// it by URL. A different file already there is kept as `background.pdf.replaced`.
    static func preparePdf(_ notebook: KallioNotebook, id: String, in store: LocalDirectory) {
        guard let background = store.fileURL(id: id, name: LocalNotebookName.background) else { return }
        let fm = FileManager.default
        if let asset = notebook.pdfAsset {
            let exists = fm.fileExists(atPath: background.path)
            if !exists || (try? store.readMeta(id: id))?.pdfHash != asset.sha {
                do {
                    if !exists || (try? PdfHash.sha256Hex(url: background)) != asset.sha {
                        try extract(notebook, id: id, in: store, over: background)
                    }
                    store.writer.sync {
                        try? store.patchMeta(id: id) { meta in
                            meta.pdfHash = asset.sha
                            meta.hasBackground = true
                        }
                    }
                } catch {
                    NSLog("kallio-pdf-extract-failed %@ %@", id, String(describing: error))
                }
            }
        }
        if fm.fileExists(atPath: background.path) {
            _ = try? notebook.warmPdfKey(background)
        }
    }

    private static func extract(
        _ notebook: KallioNotebook,
        id: String,
        in store: LocalDirectory,
        over background: URL
    ) throws {
        guard let incoming = store.fileURL(id: id, name: LocalNotebookName.incoming),
              let replaced = store.fileURL(id: id, name: LocalNotebookName.replacedBackground) else {
            throw LocalStoreError.badId
        }
        try notebook.extractPdf(to: incoming)
        let fm = FileManager.default
        if fm.fileExists(atPath: background.path) {
            NSLog("kallio-pdf-replaced %@", id)
            try? fm.removeItem(at: replaced)
            try fm.moveItem(at: background, to: replaced)
        }
        try fm.moveItem(at: incoming, to: background)
    }

    // MARK: - Conversion

    /// Converts `doc.xopp` before any session exists for it. A failure leaves `doc.xopp` in place and
    /// is tried again at the next open.
    @discardableResult
    static func migrate(id: String, in store: LocalDirectory) -> KallioMigrationResult {
        let started = ProcessInfo.processInfo.systemUptime
        let title = (try? store.readMeta(id: id))?.title ?? "Notebook"
        let background = backgroundPdf(id: id, in: store)
        let folder = store.fileURL(id: id, name: LocalNotebookName.document)?.deletingLastPathComponent()
        let capacity = try? folder?.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        var usesPdf = false
        let result = store.migrateToKallio(
            id: id,
            availableBytes: capacity?.volumeAvailableCapacityForImportantUsage,
            create: { xopp, writing in
                let document = try read(data: xopp)
                usesPdf = document.pages.contains { page in
                    if case .pdf = page.background { return true }
                    return false
                }
                let bookmarks = storedBookmarks(id: id, pages: document.pages)
                _ = try withPdf(background, named: pdfName(document)) { pdf in
                    try KallioNotebook.create(
                        at: writing,
                        from: document,
                        notebookId: manifestId(id),
                        input: saveInput(title: title, bookmarks: bookmarks, pdf: pdf)
                    )
                }
            },
            verify: { xopp, written in
                let notebook = try KallioNotebook.open(written)
                if notebook.recovered || notebook.readOnly {
                    throw KallioCheckFailure(description: "the new file does not open cleanly")
                }
                if usesPdf, background != nil, notebook.pdfAsset == nil {
                    throw KallioCheckFailure(description: "the PDF is not in the new file")
                }
                if let detail = KallioVerify.mismatch(original: try read(data: xopp), reopened: notebook.document) {
                    throw KallioCheckFailure(description: detail)
                }
            }
        )
        let milliseconds = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
        switch result {
        case .migrated:
            NSLog("kallio-migrated %@ %d ms", id, milliseconds)
        case .failed(let reason):
            NSLog("kallio-migration-failed %@ %@", id, reason)
        case .notNeeded:
            break
        }
        return result
    }

    // MARK: - Bookmarks outside the file

    /// `BookmarkStore`'s UserDefaults entry for a notebook: `[[page index, label]]`.
    private static func bookmarkKey(_ id: String) -> String {
        BookmarkStore.prefix + BookmarkStore.key(notebookId: id, filename: "", count: 0)
    }

    private static func storedBookmarks(id: String, pages: [Page]) -> [String: String] {
        guard let list = UserDefaults.standard.array(forKey: bookmarkKey(id)) as? [[Any]] else { return [:] }
        var labels: [String: String] = [:]
        for entry in list {
            guard entry.count == 2, let index = (entry[0] as? NSNumber)?.intValue,
                  pages.indices.contains(index), labels[pages[index].id] == nil else { continue }
            labels[pages[index].id] = entry[1] as? String ?? ""
        }
        return labels
    }

    /// Before a `doc.kallio` is set aside or removed for a cloud copy (which has no bookmarks): keep
    /// its bookmarks where the next conversion looks for them.
    static func keepBookmarks(id: String, in store: LocalDirectory) {
        guard let marks = store.kallioBookmarks(id: id) else { return }
        if marks.isEmpty {
            UserDefaults.standard.removeObject(forKey: bookmarkKey(id))
        } else {
            UserDefaults.standard.set(marks.map { [$0.index, $0.label] as [Any] }, forKey: bookmarkKey(id))
        }
    }

    // MARK: - `.xopp` for the cloud and sharing

    /// The stored notebook as `.xopp` bytes, whichever file holds it. Run it on `store.writer`
    /// (or `writer.sync`), so no save lands half way through.
    static func xoppBytes(id: String, in store: LocalDirectory) throws -> Data {
        if store.documentKind(id: id) == .kallio, let url = store.fileURL(id: id, name: LocalNotebookName.kallio) {
            return try KallioXopp.bytes(fromKallioAt: url)
        }
        return try store.readDocument(id: id)
    }

    /// The notebook's PDF: `background.pdf`, else extracted into `folder` from `doc.kallio`.
    static func pdfFile(id: String, in store: LocalDirectory, orExtractInto folder: URL) -> URL? {
        if let url = backgroundPdf(id: id, in: store) { return url }
        guard store.documentKind(id: id) == .kallio,
              let kallio = store.fileURL(id: id, name: LocalNotebookName.kallio),
              let notebook = try? KallioNotebook.open(kallio), notebook.pdfAsset != nil else { return nil }
        let destination = folder.appendingPathComponent(LocalNotebookName.background)
        return (try? notebook.extractPdf(to: destination)) == nil ? nil : destination
    }

    // MARK: - A closed notebook

    /// Writes a new title into a `doc.kallio` no session holds. Only the manifest is appended.
    static func retitle(_ url: URL, title: String) throws {
        let notebook = try KallioNotebook.open(url)
        guard !notebook.readOnly else { return }
        // No `pdf`: every page keeps the background it has.
        let input = saveInput(title: title, bookmarks: notebook.bookmarks, pdf: nil)
        _ = try notebook.planSave(input)?.write()
    }
}
