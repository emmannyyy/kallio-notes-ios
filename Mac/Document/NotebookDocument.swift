import AppKit
import KallioKit
import XoppCore
import XoppKallio
import XoppRender

/// One open notebook. The model is XoppCore's `XoppDocument`; the file is `.kallio`.
///
/// `.xopp` and PDF files are import only: they open as untitled notebooks and are never
/// written. An open `.kallio` is a `KallioNotebook` session whose pages load on first use.
/// Saving to the session's own file appends what changed; saving anywhere else writes a whole
/// new file (card 010 rules 4 and 5).
final class NotebookDocument: NSDocument {
    static let kallioType = "com.studyszn.kallio"
    static let xoppType = "com.studyszn.xopp"
    static let pdfType = "com.adobe.pdf"

    /// How long a notebook is left alone before it is compacted.
    static let compactionIdleSeconds: TimeInterval = 30
    /// Where embedded PDFs are extracted to. Tests point it at a temporary folder.
    static var pdfCacheRoot: URL = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("com.studyszn.xournal", isDirectory: true)
        .appendingPathComponent("pdf", isDirectory: true)

    private(set) var model: XoppDocument
    let history: History
    /// The PDF an import draws on. An opened `.kallio` carries its PDF inside instead.
    private(set) var pdfSourceURL: URL?
    /// The open file; nil until an untitled notebook is first saved.
    private(set) var kallioNotebook: KallioNotebook?
    /// The file needs a newer app (spec §7 rule 3): nothing may change or write it.
    private(set) var isReadOnly = false
    /// Page id → label, as the file holds them plus this session's edits (card 015 M6). A save
    /// writes this, so a bookmark made after opening is not lost to the copy last read.
    private(set) var manifestBookmarks: [String: String] = [:]
    /// The embedded PDF, once it has been copied out of the file.
    private(set) var extractedPDFURL: URL?
    /// What to tell the user once the window is up.
    private(set) var openNotices: [String] = []
    let saver = KallioSaver()

    private var compactionTimer: Timer?
    private var skipCompactionOnClose = false

    override init() {
        model = blankLinedDocument()
        history = History(limit: 100)
        super.init()
        fileType = Self.kallioType
        hasUndoManager = false
    }

    /// A notebook built in memory (the benchmark and tests).
    init(model: XoppDocument) {
        self.model = model
        history = History(limit: 100)
        super.init()
        fileType = Self.kallioType
        hasUndoManager = false
    }

    init(whiteboard: Void) {
        model = whiteboardDocument()
        history = History(limit: 100)
        super.init()
        fileType = Self.kallioType
        hasUndoManager = false
    }

    init(importingPDF url: URL) throws {
        let handle: PdfDocumentHandle
        do {
            handle = try PdfDocumentHandle(url: url)
        } catch {
            throw CocoaError(.fileReadCorruptFile)
        }
        model = documentFromPdf(
            filename: url.lastPathComponent,
            pages: handle.pageSizes.map { (width: $0.width, height: $0.height) }
        )
        history = History(limit: 100)
        pdfSourceURL = url
        super.init()
        becomeImport(of: url)
    }

    /// Reads a `.xopp` into a new untitled notebook. The file is only read.
    init(importingXopp url: URL) throws {
        let data = try Data(contentsOf: url)
        do {
            model = try XoppCore.read(data: data)
        } catch {
            throw CocoaError(.fileReadCorruptFile)
        }
        history = History(limit: 100)
        pdfSourceURL = Self.pdf(beside: url, of: model)
        super.init()
        becomeImport(of: url)
    }

    private func becomeImport(of url: URL) {
        fileType = Self.kallioType
        hasUndoManager = false
        displayName = url.deletingPathExtension().lastPathComponent
        // Saving asks where to put the notebook, which is what an import wants.
        updateChangeCount(.changeDone)
    }

    private static func pdf(beside url: URL, of model: XoppDocument) -> URL? {
        for page in model.pages {
            guard case .pdf(_, let filename, let domain) = page.background,
                  let filename, !filename.isEmpty else { continue }
            // The sandbox may not let us read a neighbour of the chosen file. The notebook then
            // keeps the PDF's name as missing instead of failing every save.
            return PdfLookup.fileURL(beside: url, filename: filename, domain: domain)
                .flatMap { FileManager.default.isReadableFile(atPath: $0.path) ? $0 : nil }
        }
        return nil
    }

    override class var autosavesInPlace: Bool { true }

    /// Undo is XoppCore's `history`. AppKit's own (always empty) manager must not take ⌘Z.
    override var hasUndoManager: Bool {
        get { false }
        set { super.hasUndoManager = false }
    }

    /// Append saves make no `NSFileVersion` snapshots, so there is no Browse Versions (G4).
    override class var preservesVersions: Bool { false }

    override class var readableTypes: [String] { [kallioType, xoppType, pdfType] }

    override class var writableTypes: [String] { [kallioType] }

    override class func isNativeType(_ type: String) -> Bool {
        type == kallioType
    }

    override func makeWindowControllers() {
        addWindowController(EditorWindowController())
    }

    override func showWindows() {
        super.showWindows()
        presentOpenNotices()
    }

    private func presentOpenNotices() {
        guard !openNotices.isEmpty, let window = windowForSheet else { return }
        let message = openNotices.joined(separator: "\n\n")
        openNotices = []
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = message
            alert.beginSheetModal(for: window)
        }
    }

    /// "Revert to Saved" replaces the model under an open window.
    override func revert(toContentsOf url: URL, ofType typeName: String) throws {
        try super.revert(toContentsOf: url, ofType: typeName)
        for case let controller as EditorWindowController in windowControllers {
            controller.editorViewController.reloadNotebook()
        }
        presentOpenNotices()
    }

    /// Called by editors after every change to the model.
    func noteEdit() {
        updateChangeCount(.changeDone)
    }

    /// The bookmarks the user has now. The next save writes them into `manifest.json`.
    func updateBookmarks(_ next: [String: String]) {
        guard !isReadOnly, next != manifestBookmarks else { return }
        manifestBookmarks = next
        noteEdit()
    }

    /// Mirrors bookmarks loaded from UserDefaults on an import so the first Save as `.kallio`
    /// keeps them without marking the freshly opened document dirty.
    func seedManifestBookmarks(_ initial: [String: String]) {
        guard !isReadOnly, manifestBookmarks.isEmpty, !initial.isEmpty else { return }
        manifestBookmarks = initial
    }

    /// Every editor reports its edits here, and an edit puts off a waiting compaction.
    override func updateChangeCount(_ change: NSDocument.ChangeType) {
        super.updateChangeCount(change)
        guard compactionTimer != nil else { return }
        switch change {
        case .changeDone, .changeUndone, .changeRedone: scheduleCompaction()
        default: break
        }
    }

    override func canClose(
        withDelegate delegate: Any,
        shouldClose shouldCloseSelector: Selector?,
        contextInfo: UnsafeMutableRawPointer?
    ) {
        commitActiveText()
        super.canClose(withDelegate: delegate, shouldClose: shouldCloseSelector, contextInfo: contextInfo)
    }

    override func shouldCloseWindowController(
        _ windowController: NSWindowController,
        delegate: Any?,
        shouldClose shouldCloseSelector: Selector?,
        contextInfo: UnsafeMutableRawPointer?
    ) {
        commitActiveText()
        super.shouldCloseWindowController(
            windowController,
            delegate: delegate,
            shouldClose: shouldCloseSelector,
            contextInfo: contextInfo
        )
    }

    override func close() {
        compactionTimer?.invalidate()
        compactionTimer = nil
        if !skipCompactionOnClose {
            compact(force: false)
        }
        super.close()
    }

    /// Closes a notebook about to be moved to the Trash: skips close-time compaction and drains
    /// any writer work already on `saver.queue` before the caller trashes the file.
    func closeForTrash() {
        skipCompactionOnClose = true
        compactionTimer?.invalidate()
        compactionTimer = nil
        close()
        saver.drain()
    }

    // MARK: - Open (rule 2)

    /// Reads the ZIP directory and the manifest only; pages load when something asks for them.
    override func read(from url: URL, ofType typeName: String) throws {
        // `.xopp` and PDF are imported by the document controller, never opened in place.
        guard typeName == Self.kallioType else { throw CocoaError(.fileReadCorruptFile) }
        saver.drain()
        compactionTimer?.invalidate()
        compactionTimer = nil
        guard FileManager.default.fileExists(atPath: url.path) else { throw CocoaError(.fileReadNoSuchFile) }
        let notebook: KallioNotebook
        do {
            notebook = try KallioNotebook.open(url)
        } catch let error as KallioOpenError {
            throw KallioMessage.openError(error)
        }
        kallioNotebook = notebook
        model = notebook.document
        manifestBookmarks = notebook.bookmarks
        pdfSourceURL = nil
        extractedPDFURL = nil
        isReadOnly = notebook.readOnly
        openNotices = []
        if notebook.recovered { openNotices.append(KallioMessage.recovered) }
        if notebook.readOnly { openNotices.append(KallioMessage.readOnly) }
        history.clear()
        // AppKit may read off the main thread; the writer's gate is main-thread only.
        if Thread.isMainThread {
            prepareEmbeddedPDF(of: notebook, tellCanvas: true)
        } else {
            DispatchQueue.main.async { self.prepareEmbeddedPDF(of: notebook, tellCanvas: true) }
        }
    }

    // MARK: - Embedded PDF (rule 8)

    /// Copies the PDF out of the file on the writer queue. Saves planned later wait for it.
    private func prepareEmbeddedPDF(of notebook: KallioNotebook, tellCanvas: Bool) {
        guard notebook.pdfAsset != nil else { return }
        saver.enqueue { [self] done in
            saver.queue.async { [self] in
                let result = Result { try Self.extractedPDF(of: notebook) }
                continueAsynchronousWorkOnMainThread { [self] in
                    if kallioNotebook === notebook {
                        switch result {
                        case .success(let url):
                            extractedPDFURL = url
                            if tellCanvas { canvases.forEach { $0.pdfDidChange() } }
                        case .failure(let error):
                            NSLog("kallio-pdf-extract-failed %@", String(describing: error))
                        }
                    }
                    done()
                }
            }
        }
    }

    /// Writer queue. The cached copy, extracted now when it is missing or no longer matches.
    private static func extractedPDF(of notebook: KallioNotebook) throws -> URL {
        guard let asset = notebook.pdfAsset else { throw CocoaError(.fileReadNoSuchFile) }
        let folder = pdfCacheRoot.appendingPathComponent(notebook.notebookId, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(asset.sha).pdf")
        // A changed cache file must never be saved back into the notebook as its PDF.
        if FileManager.default.fileExists(atPath: url.path), (try? notebook.warmPdfKey(url)) == asset.sha {
            return url
        }
        try notebook.extractPdf(to: url)
        return url
    }

    /// The PDF this notebook draws on, if any is at hand now.
    var backgroundPDFURL: URL? {
        let drawsOnPDF = model.pages.contains { page in
            if case .pdf = page.background { return true }
            return false
        }
        guard drawsOnPDF else { return nil }
        return extractedPDFURL ?? pdfSourceURL
    }

    /// The same for export, print and a new file: extracts now rather than leaving the PDF out.
    /// Main thread.
    func requiredPDFURL() throws -> URL? {
        if let notebook = kallioNotebook, notebook.pdfAsset != nil, extractedPDFURL == nil {
            extractedPDFURL = try saver.queue.sync { try Self.extractedPDF(of: notebook) }
        }
        return backgroundPDFURL
    }

    private var canvases: [CanvasViewController] {
        windowControllers.compactMap { ($0 as? EditorWindowController)?.editorViewController.canvasViewController }
    }

    /// Flushes any open text box into `model` before closing, saving or exporting.
    func commitActiveText() {
        canvases.forEach { $0.textTool?.commit() }
    }

    // MARK: - Save (rules 4 and 5)

    override func save(
        to url: URL,
        ofType typeName: String,
        for saveOperation: NSDocument.SaveOperationType,
        completionHandler: @escaping (Error?) -> Void
    ) {
        if isReadOnly {
            // Never return without calling the handler (G7).
            let quiet = saveOperation == .autosaveInPlaceOperation || saveOperation == .autosaveElsewhereOperation
            completionHandler(quiet ? nil : KallioMessage.readOnlyError)
            return
        }
        if saveOperation != .autosaveInPlaceOperation && saveOperation != .autosaveElsewhereOperation {
            commitActiveText()
        }
        if typeName == Self.kallioType, let notebook = kallioNotebook,
           appends(to: url, of: notebook, for: saveOperation) {
            appendSave(to: url, for: saveOperation, completionHandler: completionHandler)
            return
        }
        // AppKit updates the file URL, Open Recent and the title; `writeSafely` writes.
        super.save(to: url, ofType: typeName, for: saveOperation, completionHandler: completionHandler)
    }

    private func isSessionFile(_ url: URL, _ notebook: KallioNotebook) -> Bool {
        url.standardizedFileURL == notebook.archive.url.standardizedFileURL
    }

    /// Rule 5 (append) or rule 4 (a whole new file).
    private func appends(
        to url: URL,
        of notebook: KallioNotebook,
        for saveOperation: NSDocument.SaveOperationType
    ) -> Bool {
        guard isSessionFile(url, notebook) else { return mustFollow(notebook, to: url, for: saveOperation) }
        // A duplicate saved over the file it was read from goes through AppKit, so that it
        // takes that file's URL.
        return saveOperation == .saveToOperation || saveOperation == .autosaveElsewhereOperation
            || url.standardizedFileURL == fileURL?.standardizedFileURL
    }

    /// After a move, a file that holds things a full rewrite from the model would drop (a newer
    /// minor version's data, a second PDF) is appended to at its new place instead.
    private func mustFollow(
        _ notebook: KallioNotebook,
        to url: URL,
        for saveOperation: NSDocument.SaveOperationType
    ) -> Bool {
        guard saveOperation == .saveOperation || saveOperation == .autosaveInPlaceOperation else { return false }
        guard notebook.manifest.minorVersion > KallioKit.formatVersion.minor || hasSeveralPDFs(notebook) else {
            return false
        }
        return FileManager.default.fileExists(atPath: url.path)
            && !FileManager.default.fileExists(atPath: notebook.archive.url.path)
    }

    private func hasSeveralPDFs(_ notebook: KallioNotebook) -> Bool {
        let keys = notebook.manifest.pages.compactMap { page in
            page.background.type == "pdf" ? page.background.asset : nil
        }
        return Set(keys).count > 1
    }

    private func appendSave(
        to url: URL,
        for saveOperation: NSDocument.SaveOperationType,
        completionHandler: @escaping (Error?) -> Void
    ) {
        withFileAccessAndWriter { [self] done in
            let finish = { (error: Error?) in
                completionHandler(error)
                done()
            }
            guard let notebook = kallioNotebook else {
                finish(CocoaError(.fileWriteUnknown))
                return
            }
            if !isSessionFile(url, notebook) {
                do {
                    // The same bytes at a new place: point the session at them.
                    notebook.didCompact(try KallioArchive.open(url))
                } catch {
                    finish(KallioMessage.saveError(error))
                    return
                }
            }
            // Edits made while the file is being written stay unsaved (G3).
            let token = changeCountToken(for: saveOperation)
            saver.append(to: notebook, input: appendInput(for: notebook), presenter: self) { [self] result in
                switch result {
                case .success(let wrote):
                    if wrote { refreshModificationDate(url) }
                    updateChangeCount(withToken: token, for: saveOperation)
                    if wrote { scheduleCompaction() }
                    finish(nil)
                case .failure(let error):
                    finish(KallioMessage.saveError(error))
                }
            }
        }
    }

    /// Takes the document's file access, then the writer's gate, in that order everywhere, and
    /// runs `job` on the main thread. `job` calls `done` there when the file is finished with.
    ///
    /// Holding file access is what keeps Revert and Save As out while a save or a compaction
    /// coordinates the file on the writer queue: they would otherwise coordinate the same file
    /// and then wait for that queue.
    private func withFileAccessAndWriter(_ job: @escaping KallioSaver.Job) {
        performAsynchronousFileAccess { [self] fileAccessDone in
            let start = { [self] in
                saver.enqueue { gateOpen in
                    job {
                        gateOpen()
                        fileAccessDone()
                    }
                }
            }
            if Thread.isMainThread {
                start()
            } else {
                continueAsynchronousWorkOnMainThread(start)
            }
        }
    }

    private func appendInput(for notebook: KallioNotebook) -> KallioSaveInput {
        KallioSaveInput(
            title: notebook.title,
            bookmarks: manifestBookmarks,
            pdf: backgroundPDFURL,
            generator: KallioSaver.generator,
            now: Date()
        )
    }

    /// So AppKit does not think another app changed the file.
    private func refreshModificationDate(_ url: URL) {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        if let date = attributes?[.modificationDate] as? Date { fileModificationDate = date }
    }

    /// Rule 4, with the final URL (G1): `KallioNotebook.create` writes a temporary file beside
    /// it, flushes it and renames it into place, so a failure leaves what was there.
    override func writeSafely(
        to url: URL,
        ofType typeName: String,
        for saveOperation: NSDocument.SaveOperationType
    ) throws {
        // An imported `.xopp` or PDF is never written, whatever asks for it.
        guard typeName == Self.kallioType, !["xopp", "xoj", "pdf"].contains(url.pathExtension.lowercased()) else {
            throw CocoaError(.fileWriteUnknown)
        }
        guard !isReadOnly else { throw KallioMessage.readOnlyError }
        saver.drain()
        let current = kallioNotebook
        if let current, hasSeveralPDFs(current) {
            throw KallioMessage.failure(NSFileWriteUnknownError, KallioMessage.severalPDFs)
        }
        // A copy leaves the live session where it is (G6).
        let isCopy = saveOperation == .saveToOperation || saveOperation == .autosaveElsewhereOperation
        // The same notebook only when it follows its moved file. A Save As, and the first save of
        // a duplicate (whose original is still there), make a new one (spec §3.1).
        let inPlace = saveOperation == .saveOperation || saveOperation == .autosaveInPlaceOperation
        let followsMove = inPlace && current.map { Self.isGone($0.archive.url, nowAt: url) } == true
        let title = saveOperation == .autosaveElsewhereOperation ? displayName ?? "" : url.lastPathComponent

        var staging: URL?
        defer { if let staging { try? FileManager.default.removeItem(at: staging) } }
        var pdf = try requiredPDFURL()
        if let source = pdf, let name = current?.pdfAsset?.name, let named = Self.named(source, as: name) {
            // The cache file is named by its hash; the notebook keeps the PDF's own name.
            staging = named.deletingLastPathComponent()
            pdf = named
        }

        let input = KallioSaveInput(
            title: DocumentTitle.notebookName(title),
            bookmarks: manifestBookmarks,
            pdf: pdf,
            generator: KallioSaver.generator,
            now: Date()
        )
        let made: KallioNotebook
        do {
            made = try KallioNotebook.create(
                at: url,
                from: model,
                notebookId: followsMove ? current?.notebookId : nil,
                input: input
            )
        } catch {
            throw KallioMessage.saveError(error)
        }
        guard !isCopy else { return }
        compactionTimer?.invalidate()
        compactionTimer = nil
        kallioNotebook = made
        canvases.forEach { $0.bookmarks.stopMirroringDefaults() }
        // The canvas already draws this PDF, so it is not told to open it again.
        prepareEmbeddedPDF(of: made, tellCanvas: false)
    }

    /// True when nothing but `url` is left of the file that was at `old`.
    private static func isGone(_ old: URL, nowAt url: URL) -> Bool {
        // A rename that only changes the case still "exists" at the old name.
        !FileManager.default.fileExists(atPath: old.path)
            || old.standardizedFileURL.path.lowercased() == url.standardizedFileURL.path.lowercased()
    }

    /// A temporary hard link (or copy) of `source` under the file name `name`.
    private static func named(_ source: URL, as name: String) -> URL? {
        let plain = (name as NSString).lastPathComponent
        guard !plain.isEmpty, plain != ".", plain != "..", plain != source.lastPathComponent else { return nil }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("kallio-pdf-\(UUID().uuidString)", isDirectory: true)
        let target = folder.appendingPathComponent(plain)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            do {
                try FileManager.default.linkItem(at: source, to: target)
            } catch {
                try FileManager.default.copyItem(at: source, to: target)
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
        return target
    }

    // MARK: - Compaction (rule 6)

    private func scheduleCompaction() {
        compactionTimer?.invalidate()
        compactionTimer = Timer.scheduledTimer(
            withTimeInterval: Self.compactionIdleSeconds,
            repeats: false
        ) { [weak self] _ in
            self?.compactionTimer = nil
            self?.compact(force: false)
        }
    }

    /// Queued behind any save; a save asked for meanwhile waits behind it. The job holds the
    /// document, so a compaction started at close keeps the session until it ends (G7).
    func compact(force: Bool, completion: ((Bool) -> Void)? = nil) {
        guard kallioNotebook != nil, !isReadOnly else {
            completion?(false)
            return
        }
        withFileAccessAndWriter { [self] done in
            let finish = { (compacted: Bool) in
                completion?(compacted)
                done()
            }
            // Only this document's own file. A duplicate reads from the original's file, and a
            // moved notebook's old place is no longer its own.
            guard let notebook = kallioNotebook, let fileURL, isSessionFile(fileURL, notebook) else {
                return finish(false)
            }
            saver.compact(notebook, force: force, presenter: self) { [self] compacted in
                if compacted { refreshModificationDate(notebook.archive.url) }
                finish(compacted)
            }
        }
    }
}
