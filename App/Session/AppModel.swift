import SwiftUI
import UIKit
import UniformTypeIdentifiers
import XoppCore
import XoppRender
import XoppSync

/// Library, the open notebook, and file import. The canvas reads `session` when it is the editor.
@Observable
final class AppModel {
    static let shared = AppModel()

    enum Route {
        case library
        case editor(fromLibrary: Bool)
        case legacy
    }

    enum AlertKind {
        case message
        case saveFailed
    }

    struct PendingSamePdf {
        var existingId: String
        var existingTitle: String
        var stagedURL: URL
        var displayName: String
        var hash: String
    }

    private enum PendingLeave {
        case close
        case newBlank(BlankPaperStyle, PageOrientation)
        case newPDF
        case newPhotos
        case importFile
        case open(String)
    }

    var route: Route = .library
    var notebooks: [LocalNotebookMeta] = []
    var session: DocumentSession?
    var openingText: String?
    var pendingSamePdf: PendingSamePdf?
    var onAttachDroppedPdf: ((URL) -> Void)?
    var alertTitle = "Couldn’t open the notebook"
    var alertMessage: String?
    var alertKind: AlertKind = .message
    /// Bumped after the account folder changes so the library reloads even when the counts match.
    var libraryEpoch = 0
    var pendingLink: String?
    var linkSettled = false
    private var restoredPDF: PdfDocumentHandle?
    private var restoredBanner: String?
    private var openToken = 0
    private var pendingLeave: PendingLeave?
    private var accountSwitch = 0
    private var accountBusy = false
    private let importer = ImportController()
    private let photoImporter = PhotoNotebookController()

    private init() {
        ShareController.cleanup()
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-xwResetLibrary") {
            LocalStore.reset()
        }
        LocalStore.migrateIfNeeded()
        if PreviewLibrary.isOn {
            installPreviewLibrary()
        }
        notebooks = LocalStore.list()
        importer.onPick = { [weak self] url in
            self?.importExternal(url)
        }
        importer.onPickMultiple = { [weak self] urls in
            Task { @MainActor in
                await self?.importXournalFiles(urls)
            }
        }
        importer.onPickPDF = { [weak self] url in
            self?.newNotebookFromPickedPDF(url)
        }
        photoImporter.onProgress = { [weak self] text in
            self?.openingText = text
        }
        photoImporter.onImageFiles = { [weak self] files, names, title, folder in
            Task { @MainActor in
                await self?.importPhotoFiles(files, names: names, title: title, folder: folder)
            }
        }
        photoImporter.onError = { [weak self] message in
            // A failed download must not leave "Adding photo i of n…" over the alert.
            self?.openingText = nil
            self?.alertKind = .message
            self?.alertTitle = "Couldn’t create notebook"
            self?.alertMessage = message
        }
        let uiTest = args.contains("-xwUITest")
        if args.contains("-xwOpenLast"), let id = LocalStore.lastOpenedId {
            route = .editor(fromLibrary: false)
            openExisting(id, fromLibrary: false)
        } else if uiTest && !args.contains("-xwLibrary") {
            route = .legacy
        } else {
            route = .library
        }
        let owner = LocalStore.directory.spaceId == LibrarySpace.local ? nil : LocalStore.directory.spaceId
        let preview = PreviewLibrary.isOn
        LaunchTiming.onFirstFrame {
            Task { @MainActor in
                CloudSession.shared.prepare(ownerId: owner, preview: preview)
                CloudSession.shared.drainUnsent()
            }
        }
    }

    /// Signed-in notebooks live under the user id. Nil keeps the local space.
    /// An open notebook is saved and closed first, so its queued write stays in the space it was opened from.
    func applyAccount(_ userId: String?) {
        let next = LocalLayout.isSafeId(userId ?? "") ? userId! : LibrarySpace.local
        if next == LocalStore.directory.spaceId {
            openPendingLink()
            return
        }
        accountSwitch += 1
        openToken += 1
        cancelSamePdf()
        let token = accountSwitch
        accountBusy = true
        Task { @MainActor in
            if self.session != nil {
                await self.leaveEditor()
            }
            guard token == self.accountSwitch else { return }
            LocalStore.useAccount(userId)
            let owner = LocalStore.directory.spaceId == LibrarySpace.local ? nil : LocalStore.directory.spaceId
            CloudSession.shared.prepare(ownerId: owner, preview: PreviewLibrary.isOn)
            self.notebooks = LocalStore.list()
            self.libraryEpoch += 1
            LibraryStore.shared.resetForAccount()
            self.accountBusy = false
            CloudSession.shared.drainUnsent()
            self.openPendingLink()
        }
    }

    func noteDeepLink(_ id: String) {
        pendingLink = id
    }

    func openPendingLink() {
        guard linkSettled, !accountBusy, let id = pendingLink else { return }
        pendingLink = nil
        open(id)
    }

    /// Saves and uploads the open notebook before the account changes.
    func flushBeforeSignOut() async {
        if session != nil {
            await leaveEditor()
        }
    }

    func adopt(_ session: DocumentSession) {
        self.session = session
    }

    func takePDF() -> PdfDocumentHandle? {
        let handle = restoredPDF
        restoredPDF = nil
        return handle
    }

    func takeBanner() -> String? {
        let banner = restoredBanner
        restoredBanner = nil
        return banner
    }

    func newBlank(style: BlankPaperStyle = .lined, orientation: PageOrientation = .portrait) {
        Task { @MainActor in
            await self.makeBlank(style: style, orientation: orientation)
        }
    }

    /// Library, start page and the editor's own "New from PDF". Always a new notebook, through the
    /// same-PDF check ("Continue your notes" / "Start a fresh copy"). Never attaches the PDF to the
    /// open notebook, even when that one's PDF is missing.
    func newFromPDF() {
        if ProcessInfo.processInfo.arguments.contains("-xwUITest"),
           let url = Bundle.main.url(forResource: "three-pages", withExtension: "pdf") {
            newNotebookFromPickedPDF(url)
            return
        }
        guard let controller = topController() else { return }
        importer.presentPDF(from: controller)
    }

    private func newNotebookFromPickedPDF(_ url: URL) {
        Task { @MainActor in
            await self.importPDF(url, displayName: url.lastPathComponent)
        }
    }

    func newFromPhotos() {
        guard !photoImporter.isBusy, let controller = topController() else { return }
        photoImporter.presentPhotos(from: controller)
    }

    func newFromCameraScan() {
        guard !photoImporter.isBusy, let controller = topController() else { return }
        photoImporter.presentScanner(from: controller)
    }

    func importFile() {
        if ProcessInfo.processInfo.arguments.contains("-xwUITest"),
           let url = Bundle.main.url(forResource: "doc", withExtension: "xopp") {
            Task { @MainActor in
                await self.importXopp(url)
            }
            return
        }
        guard let controller = topController() else { return }
        importer.presentNotebooks(from: controller)
    }

    func importXournalFilesPicker() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-xwUITest") {
            let mode = Self.launchValue(args, "-xwImportTestMode") ?? "blank"
            Task { @MainActor in
                let urls = Self.uiTestXournalImportFiles(mode: mode)
                await self.importXournalFiles(urls)
            }
            return
        }
        guard let controller = topController() else { return }
        importer.presentXournalImport(from: controller)
    }

    func continueExistingPdf() {
        guard let pending = pendingSamePdf else { return }
        pendingSamePdf = nil
        try? FileManager.default.removeItem(at: pending.stagedURL)
        open(pending.existingId)
    }

    func startFreshPdfCopy() {
        guard let pending = pendingSamePdf else { return }
        pendingSamePdf = nil
        Task { @MainActor in
            await self.importPDF(
                pending.stagedURL,
                displayName: pending.displayName,
                forceFresh: true,
                precomputedHash: pending.hash
            )
        }
    }

    func cancelSamePdf() {
        guard let pending = pendingSamePdf else { return }
        pendingSamePdf = nil
        try? FileManager.default.removeItem(at: pending.stagedURL)
    }

    func importExternal(_ url: URL) {
        guard url.isFileURL else { return }
        Task { @MainActor in
            if url.pathExtension.lowercased() == "pdf" {
                if case .editor = self.route, self.session?.missingPdf != nil, let attach = self.onAttachDroppedPdf {
                    attach(url)
                    return
                }
                await self.importPDF(url, displayName: url.lastPathComponent)
            } else {
                await self.importXopp(url)
            }
        }
    }

    func open(_ id: String) {
        Task { @MainActor in
            await self.openNotebook(id)
        }
    }

    func closeEditor() {
        Task { @MainActor in
            await self.leaveEditor()
        }
    }

    func retryFailedSave() {
        let retry = pendingLeave
        alertMessage = nil
        alertKind = .message
        Task { @MainActor in
            switch retry {
            case .close:
                await self.leaveEditor()
            case .newBlank(let style, let orientation):
                await self.makeBlank(style: style, orientation: orientation)
            case .newPDF:
                self.newFromPDF()
            case .newPhotos:
                self.newFromPhotos()
            case .importFile:
                self.importFile()
            case .open(let id):
                await self.openNotebook(id)
            case nil:
                let ok = await self.session?.saveAndWait() ?? true
                if !ok { self.noteSaveFailed() }
            }
        }
    }

    /// The share button failed to write. Do not hand out the live file.
    func noteSaveFailed() {
        pendingLeave = nil
        alertKind = .saveFailed
        alertTitle = "Couldn’t save this notebook"
        let detail = session?.lastError ?? "Could not save this notebook."
        alertMessage = detail + " Free up space on this iPad, then try again."
    }

    func shareRecoveryCopy() {
        guard let session else { return }
        alertMessage = nil
        alertKind = .message
        let xml = session.document.saver.xml(session.document)
        let title = session.title
        let pdfURL = LocalStore.pdfURL(id: session.notebookId)
        let pdfName = Self.pdfReference(session.document)?.filename
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let data = try encodeXopp(xml)
                let folder = try ShareStaging.folder(tmp: FileManager.default.temporaryDirectory)
                let xopp = folder.appendingPathComponent(ShareFileName.xopp(title))
                try data.write(to: xopp)
                var urls = [xopp]
                if let pdfURL, FileManager.default.fileExists(atPath: pdfURL.path) {
                    let dest = folder.appendingPathComponent(ShareFileName.pdf(pdfName))
                    if dest.standardizedFileURL != pdfURL.standardizedFileURL {
                        try FileManager.default.copyItem(at: pdfURL, to: dest)
                    }
                    urls.append(dest)
                }
                DispatchQueue.main.async {
                    guard let self, let controller = self.topController() else { return }
                    ShareController.present(urls: urls, from: controller, source: controller.view, folder: folder)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.fail(error, title: "Couldn’t share a copy")
                }
            }
        }
    }

    func discardFailedEdits() {
        alertMessage = nil
        alertKind = .message
        pendingLeave = nil
        session?.stopWriting()
        session = nil
        restoredPDF = nil
        restoredBanner = nil
        route = .library
        openingText = nil
        notebooks = LocalStore.list()
    }

    func deleteNotebook(_ id: String) {
        guard session?.notebookId != id else { return }
        LocalStore.removeNotebook(id)
        notebooks = LocalStore.list()
    }

    func shareStored(_ id: String) {
        guard let doc = LocalStore.documentURL(id: id) else { return }
        let title = notebooks.first { $0.id == id }?.title ?? "Notebook"
        let pdf = LocalStore.pdfURL(id: id)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let folder = try ShareStaging.folder(tmp: FileManager.default.temporaryDirectory)
                let urls = try ShareStaging.stage(
                    title: title,
                    document: doc,
                    pdfSource: pdf,
                    pdfFileName: pdf?.lastPathComponent,
                    in: folder
                )
                DispatchQueue.main.async {
                    guard let self, let controller = self.topController() else { return }
                    ShareController.present(urls: urls, from: controller, source: controller.view, folder: folder)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.fail(error, title: "Couldn’t share the notebook")
                }
            }
        }
    }

    /// Control Centre and the app switcher. The file is saved; the cloud upload waits for background.
    func saveLocalForInactive() {
        session?.saveForBackground { }
    }

    func saveForBackground() {
        guard let session else { return }
        let application = UIApplication.shared
        var task: UIBackgroundTaskIdentifier = .invalid
        task = application.beginBackgroundTask(withName: "Save notebook") {
            if task != .invalid {
                application.endBackgroundTask(task)
                task = .invalid
            }
        }
        session.saveForBackground {
            Task { @MainActor in
                CloudSession.shared.background {
                    if task != .invalid {
                        application.endBackgroundTask(task)
                        task = .invalid
                    }
                }
            }
        }
    }

    func receiveDrop(_ providers: [NSItemProvider]) -> Bool {
        if pendingSamePdf != nil { return false }
        var tasks: [(index: Int, provider: NSItemProvider, type: String?)] = []
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                tasks.append((tasks.count, provider, nil))
            } else if provider.hasItemConformingToTypeIdentifier("com.studyszn.xopp") {
                tasks.append((tasks.count, provider, "com.studyszn.xopp"))
            } else if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) {
                tasks.append((tasks.count, provider, UTType.pdf.identifier))
            }
        }
        guard !tasks.isEmpty else { return false }

        let group = DispatchGroup()
        let lock = NSLock()
        var collected = Array<URL?>(repeating: nil, count: tasks.count)

        for task in tasks {
            group.enter()
            let finish: (URL?) -> Void = { url in
                lock.lock()
                collected[task.index] = url
                lock.unlock()
                group.leave()
            }
            if let type = task.type {
                loadDroppedRepresentation(task.provider, type: type, completion: finish)
            } else {
                loadDroppedFileURL(task.provider, completion: finish)
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            let urls = collected.compactMap { $0 }
            guard !urls.isEmpty else { return }
            if urls.count == 1 {
                self.importExternal(urls[0])
            } else {
                Task { @MainActor in
                    await self.importXournalFiles(urls)
                }
            }
        }
        return true
    }

    @MainActor
    private func makeBlank(style: BlankPaperStyle, orientation: PageOrientation) async {
        guard await requireSave(.newBlank(style, orientation)) else { return }
        let document = blankDocument(style: style, orientation: orientation)
        let xml = document.saver.xml(document)
        let pageCount = document.pages.count
        let id = LocalLayout.newNotebookId()
        let title = "Untitled"
        let token = beginOpening("Opening…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let data = try encodeXopp(xml)
                let now = LocalLayout.timestamp()
                let meta = LocalNotebookMeta(
                    id: id,
                    title: title,
                    pageCount: pageCount,
                    createdAt: now,
                    updatedAt: now,
                    hasBackground: false,
                    missingPdf: nil
                )
                try LocalStore.directory.makeNotebook(meta, xopp: data)
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    let session = DocumentSession(
                        notebookId: id,
                        document: document,
                        history: History(),
                        title: title,
                        saved: true
                    )
                    LocalStore.rememberOpen(id)
                    Task { @MainActor in
                        await self.present(session, fromLibrary: true)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.fail(error, title: "Couldn’t open the notebook")
                }
            }
        }
    }

    @MainActor
    private func openNotebook(_ id: String) async {
        if session?.notebookId == id {
            route = .editor(fromLibrary: true)
            openingText = nil
            return
        }
        guard await requireSave(.open(id)) else { return }
        if fileIsOnDisk(id) {
            openExisting(id, fromLibrary: true)
            return
        }
        guard let cloud = libraryCloudStore() else {
            fail(LocalStoreError.unreadable, title: "Couldn’t open the notebook")
            return
        }
        let token = beginOpening("Downloading…")
        let directory = LocalStore.directory.pinned()
        let instant = cloud is InMemoryStore
        Task { @MainActor in
            if instant {
                // The preview store has no network. Hold "Downloading…" long enough to be
                // seen (and for a UI test's tap to finish waiting for idle before it looks).
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
            guard self.openToken == token else { return }
            self.downloadCloudNotebook(id, token: token, cloud: cloud, directory: directory)
        }
    }

    private func downloadCloudNotebook(
        _ id: String,
        token: Int,
        cloud: NotebookDirectory,
        directory: LocalDirectory
    ) {
        SyncEngine.shared.queue.async { [weak self] in
            do {
                guard let meta = try cloud.getNotebook(id: id) else {
                    throw LocalStoreError.unreadable
                }
                _ = try NotebookDownloader.download(
                    meta: meta,
                    store: cloud,
                    directory: directory,
                    protecting: id
                ) { sent, expected in
                    DispatchQueue.main.async {
                        guard let self, self.openToken == token else { return }
                        if expected > 0 {
                            self.openingText = "Downloading… \(sent) / \(expected)"
                        } else {
                            self.openingText = "Downloading…"
                        }
                    }
                }
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = "Opening…"
                    self.openExisting(id, fromLibrary: true)
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.route = .library
                    self.fail(error, title: "Couldn’t open the notebook")
                }
            }
        }
    }

    @MainActor
    private func leaveEditor() async {
        guard await requireSave(.close) else { return }
        openingText = "Saving to the cloud…"
        let closing = session
        await CloudSession.shared.leave()
        if let closing {
            await closing.writeCover(force: true)
            CloudSession.shared.uploadCover(notebookId: closing.notebookId, reason: "leave")
        }
        session = nil
        restoredPDF = nil
        restoredBanner = nil
        route = .library
        openingText = nil
        notebooks = LocalStore.list()
    }

    private func openExisting(_ id: String, fromLibrary: Bool) {
        let token = beginOpening("Opening…")
        let store = LocalStore.directory.pinned()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let data = try store.readDocument(id: id)
                let document = try read(data: data)
                _ = document.saver.xml(document)
                let meta = try? store.readMeta(id: id)
                let pdfFile: URL? = store.hasBackground(id: id) ? store.fileURL(id: id, name: LocalNotebookName.background) : nil
                var handle: PdfDocumentHandle?
                var banner: String?
                if let pdfFile {
                    do {
                        handle = try PdfDocumentHandle(url: pdfFile)
                        if meta?.pdfHash == nil, let hash = try? PdfHash.sha256Hex(url: pdfFile) {
                            LocalStore.recordPdfHash(hash, for: id)
                        }
                    } catch PdfOpenError.locked {
                        banner = "This PDF is password protected."
                    } catch {
                        handle = nil
                    }
                }
                let missing = handle == nil && banner == nil
                    ? PdfLookup.resolve(document, bag: PdfAssetBag()).missingName
                    : nil
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    let session = DocumentSession(
                        notebookId: id,
                        document: document,
                        history: History(),
                        title: meta?.title ?? "Notebook",
                        missingPdf: missing,
                        saved: true,
                        store: store
                    )
                    Task { @MainActor in
                        await self.present(session, fromLibrary: fromLibrary, pdf: handle, banner: banner)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.session = nil
                    self.route = .library
                    self.fail(error, title: "Couldn’t open the notebook")
                }
            }
        }
    }

    @MainActor
    private func importXournalFiles(_ urls: [URL]) async {
        let picked = PdfLookup.pickFiles(urls)
        if let notebookURL = picked.notebook {
            await importXopp(notebookURL, pickedPdfs: picked.pdfs)
            return
        }
        if let pdf = picked.pdfs.last {
            await importPDF(pdf, displayName: pdf.lastPathComponent)
            return
        }
        alertKind = .message
        alertTitle = "Couldn’t open the file"
        alertMessage = "That file can't be opened here. Choose a PDF to start a notebook."
    }

    @MainActor
    private func importXopp(_ url: URL, pickedPdfs: [URL] = []) async {
        guard await requireSave(.importFile) else { return }
        let token = beginOpening("Opening…")
        let scoped = url.startAccessingSecurityScopedResource()
        let scopedPdfs = pickedPdfs.map { ($0, $0.startAccessingSecurityScopedResource()) }
        let id = LocalLayout.newNotebookId()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
                for (pdfURL, accessed) in scopedPdfs where accessed {
                    pdfURL.stopAccessingSecurityScopedResource()
                }
            }
            do {
                try LocalStore.prepareToRead(url)
                let data = try Data(contentsOf: url)
                let document = try read(data: data)
                _ = document.saver.xml(document)
                let title = titleFromFilename(url.lastPathComponent)
                let reference = Self.pdfReference(document)
                var missing: String?
                var sidecar: URL?

                switch PdfLookup.matchPickedPdf(for: document, pickedPdfs: pickedPdfs) {
                case .noneNeeded:
                    missing = nil
                    sidecar = nil
                case .matched(let matchedURL, let expectedName):
                    sidecar = matchedURL
                    missing = expectedName
                case .missing(let expectedName):
                    missing = expectedName
                    if let reference,
                       let beside = PdfLookup.fileURL(beside: url, filename: reference.filename, domain: reference.domain) {
                        sidecar = beside
                    }
                }

                if let candidate = sidecar {
                    let extra = (try? candidate.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                    try LocalStore.prepareToRead(url, extraBytes: extra)
                }

                let now = LocalLayout.timestamp()
                let meta = LocalNotebookMeta(
                    id: id,
                    title: title,
                    pageCount: document.pages.count,
                    createdAt: now,
                    updatedAt: now,
                    hasBackground: false,
                    missingPdf: missing
                )
                try LocalStore.directory.makeNotebook(meta, xopp: data)

                var handle: PdfDocumentHandle?
                var pdfHash: String?
                if let candidate = sidecar {
                    do {
                        _ = try LocalStore.stagePDF(candidate, notebook: id)
                        let stored = try LocalStore.commitStagedPDF(id)
                        handle = try PdfDocumentHandle(url: stored)
                        pdfHash = try? PdfHash.sha256Hex(url: stored)
                        missing = nil
                    } catch {
                        LocalStore.discardStagedPDF(id)
                        handle = nil
                    }
                }
                if handle != nil {
                    if var savedMeta = try? LocalStore.directory.readMeta(id: id) {
                        savedMeta.hasBackground = true
                        savedMeta.missingPdf = nil
                        savedMeta.pdfHash = pdfHash
                        try? LocalStore.directory.writeMeta(savedMeta)
                    }
                }

                LocalStore.deleteImportedCopy(url)
                for pdfURL in pickedPdfs {
                    LocalStore.deleteImportedCopy(pdfURL)
                }
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    let session = DocumentSession(
                        notebookId: id,
                        document: document,
                        history: History(),
                        title: title,
                        missingPdf: handle == nil ? missing : nil,
                        saved: true
                    )
                    LocalStore.rememberOpen(id)
                    Task { @MainActor in
                        await self.present(session, fromLibrary: true, pdf: handle, banner: nil)
                    }
                }
            } catch {
                LocalStore.removeNotebook(id)
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.fail(error, title: "Couldn’t open the notebook")
                }
            }
        }
    }

    /// Photo files fetched one at a time by `PhotoNotebookController`. The PDF is streamed to disk
    /// photo by photo, then the files and their folder are deleted.
    @MainActor
    private func importPhotoFiles(_ files: [URL], names: [String?], title: String, folder: URL) async {
        let photos = photoImporter
        guard await requireSave(.newPhotos) else {
            try? FileManager.default.removeItem(at: folder)
            photos.endImport()
            return
        }
        let initial = files.count == 1 ? "Preparing your photo…" : "Preparing photo 1 of \(files.count)…"
        let token = beginOpening(initial)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(LocalLayout.newNotebookId())-\(title).pdf")
            defer {
                try? FileManager.default.removeItem(at: temp)
                try? FileManager.default.removeItem(at: folder)
                DispatchQueue.main.async { photos.endImport() }
            }
            do {
                try PhotosPdfBuilder.writePDF(photoCount: files.count, to: temp, imageFile: { files[$0] }) { index, count in
                    DispatchQueue.main.async {
                        guard let self, self.openToken == token else { return }
                        self.openingText = count == 1 ? "Preparing your photo…" : "Preparing photo \(index) of \(count)…"
                    }
                }
                let opened = try LocalStore.createFromPDF(source: temp, displayName: "\(title).pdf", title: title) { index, count in
                    DispatchQueue.main.async {
                        guard let self, self.openToken == token else { return }
                        self.openingText = "Preparing page \(index) of \(count)…"
                    }
                }
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    let session = DocumentSession(
                        notebookId: opened.id,
                        document: opened.document,
                        history: History(),
                        title: title,
                        saved: true
                    )
                    Task { @MainActor in
                        await self.present(session, fromLibrary: true, pdf: opened.handle, banner: nil)
                    }
                }
            } catch PhotosPdfError.unreadableImage(let index) {
                let rawName = names.indices.contains(index) ? names[index]?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
                let message = (rawName?.isEmpty == false)
                    ? "Could not read “\(rawName!)”. Choose a photo saved as JPEG or PNG."
                    : "Could not make a notebook from those photos."
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.alertKind = .message
                    self.alertTitle = "Couldn’t create notebook"
                    self.alertMessage = message
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.alertKind = .message
                    self.alertTitle = "Couldn’t create notebook"
                    self.alertMessage = "Could not make a notebook from those photos."
                }
            }
        }
    }

    @MainActor
    private func importPDF(
        _ url: URL,
        displayName: String,
        forceFresh: Bool = false,
        precomputedHash: String? = nil
    ) async {
        guard await requireSave(.newPDF) else { return }
        let token = beginOpening(forceFresh ? "Opening the PDF…" : "Checking your notebooks…")
        let scoped = url.startAccessingSecurityScopedResource()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                try LocalStore.prepareToRead(
                    url,
                    tooLarge: "That PDF is too large to open on this iPad."
                )
                let hash = precomputedHash ?? (try? PdfHash.sha256Hex(url: url))
                if !forceFresh, let hash,
                   let existing = PdfHash.findExisting(hash: hash, in: LocalStore.list()) {
                    let staged = FileManager.default.temporaryDirectory
                        .appendingPathComponent("\(LocalLayout.newNotebookId())-\(displayName)")
                    if FileManager.default.fileExists(atPath: staged.path) {
                        try? FileManager.default.removeItem(at: staged)
                    }
                    try FileManager.default.copyItem(at: url, to: staged)
                    LocalStore.deleteImportedCopy(url)
                    DispatchQueue.main.async {
                        guard let self, self.openToken == token else {
                            try? FileManager.default.removeItem(at: staged)
                            return
                        }
                        self.openingText = nil
                        self.pendingSamePdf = PendingSamePdf(
                            existingId: existing.id,
                            existingTitle: existing.title,
                            stagedURL: staged,
                            displayName: displayName,
                            hash: hash
                        )
                    }
                    return
                }
                let opened = try LocalStore.createFromPDF(source: url, displayName: displayName, pdfHash: hash) { index, count in
                    DispatchQueue.main.async {
                        guard let self, self.openToken == token else { return }
                        self.openingText = "Preparing page \(index) of \(count)…"
                    }
                }
                LocalStore.deleteImportedCopy(url)
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    let session = DocumentSession(
                        notebookId: opened.id,
                        document: opened.document,
                        history: History(),
                        title: opened.title,
                        saved: true
                    )
                    Task { @MainActor in
                        await self.present(session, fromLibrary: true, pdf: opened.handle, banner: nil)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.fail(error, title: "Couldn’t open the PDF")
                }
            }
        }
    }

    @MainActor
    private func present(
        _ session: DocumentSession,
        fromLibrary: Bool,
        pdf: PdfDocumentHandle? = nil,
        banner: String? = nil
    ) async {
        if let old = self.session, old !== session {
            let ok = await old.saveAndWait()
            guard ok else {
                openingText = nil
                showSaveFailed(.close)
                return
            }
            openingText = "Saving to the cloud…"
            await CloudSession.shared.leave()
            await old.writeCover(force: true)
            CloudSession.shared.uploadCover(notebookId: old.notebookId, reason: "leave")
        }
        restoredPDF = pdf
        restoredBanner = banner
        self.session = session
        CloudSession.shared.prepare(ownerId: LocalStore.directory.spaceId == LibrarySpace.local ? nil : LocalStore.directory.spaceId, preview: PreviewLibrary.isOn)
        CloudSession.shared.attach(session, pdfName: Self.pdfReference(session.document)?.name)
        LocalStore.rememberOpen(session.notebookId)
        let openedId = session.notebookId
        let stamp = LocalLayout.timestamp()
        let directory = LocalStore.directory.pinned()
        let cloud = libraryCloudStore()
        directory.writer.async {
            guard var meta = try? directory.readMeta(id: openedId) else { return }
            meta.lastOpenedAt = stamp
            try? directory.writeMeta(meta)
            guard let cloudId = meta.cloudId, (meta.baseVersion ?? 0) >= 1, let cloud else { return }
            SyncEngine.shared.queue.async {
                _ = try? cloud.patchMeta(id: cloudId, patch: NotebookLibraryPatch(openedAt: .set(stamp)))
            }
        }
        if let meta = try? LocalStore.directory.readMeta(id: session.notebookId),
           meta.pageCount != session.document.pages.count || meta.missingPdf != session.missingPdf {
            session.refreshListing()
        }
        if LocalStore.thumbnailURL(id: session.notebookId) == nil {
            session.scheduleCover(force: true)
        }
        route = .editor(fromLibrary: fromLibrary)
        openingText = nil
        notebooks = LocalStore.list()
    }

    @MainActor
    private func requireSave(_ retry: PendingLeave) async -> Bool {
        guard let session else { return true }
        openingText = "Saving…"
        let ok = await session.saveAndWait()
        if !ok {
            openingText = nil
            showSaveFailed(retry)
            return false
        }
        openingText = nil
        return true
    }

    private func showSaveFailed(_ retry: PendingLeave) {
        pendingLeave = retry
        alertKind = .saveFailed
        alertTitle = "Couldn’t save this notebook"
        let detail = session?.lastError ?? "Could not save this notebook."
        alertMessage = detail + " Free up space on this iPad, then try again."
    }

    private func beginOpening(_ text: String) -> Int {
        openToken += 1
        openingText = text
        return openToken
    }

    private func fail(_ error: Error, title: String) {
        alertKind = .message
        alertTitle = title
        if let format = error as? XoppFormatError {
            alertMessage = format.message
        } else if let pdf = error as? PdfOpenError, pdf == .locked {
            alertMessage = "This PDF is password protected."
        } else if let local = error as? LocalStoreError {
            switch local {
            case .locked:
                alertMessage = "This PDF is password protected."
            case .refused(let message):
                alertMessage = message
            default:
                alertMessage = Self.openFailureCopy(title)
            }
        } else {
            alertMessage = Self.openFailureCopy(title)
        }
    }

    /// The same sentences as the web banners for a file or a notebook that would not open.
    private static func openFailureCopy(_ title: String) -> String {
        let lower = title.lowercased()
        if lower.contains("open"), lower.contains("notebook") {
            return "Could not open that notebook."
        }
        return "Could not open that file."
    }

    private func copyDropPreservingFilename(from sourceURL: URL) -> URL? {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("Drop-\(LocalLayout.newNotebookId())", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dest = dir.appendingPathComponent(sourceURL.lastPathComponent)
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: sourceURL, to: dest)
            return dest
        } catch {
            return nil
        }
    }

    private func loadDroppedFileURL(_ provider: NSItemProvider, completion: @escaping (URL?) -> Void) {
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { [weak self] item, _ in
            let url: URL?
            if let item = item as? URL {
                url = item
            } else if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else {
                url = nil
            }
            guard let self, let url else {
                completion(nil)
                return
            }
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            let coordinator = NSFileCoordinator()
            var coordinationError: NSError?
            var copied: URL?
            coordinator.coordinate(readingItemAt: url, options: [.withoutChanges], error: &coordinationError) { readURL in
                copied = self.copyDropPreservingFilename(from: readURL)
            }
            completion(copied)
        }
    }

    private func loadDroppedRepresentation(
        _ provider: NSItemProvider,
        type: String,
        completion: @escaping (URL?) -> Void
    ) {
        provider.loadFileRepresentation(forTypeIdentifier: type) { [weak self] url, _ in
            guard let self, let url else {
                completion(nil)
                return
            }
            completion(self.copyDropPreservingFilename(from: url))
        }
    }

    private struct PDFReference {
        var filename: String?
        var domain: String?
        var name: String
    }

    private static func pdfReference(_ document: XoppDocument) -> PDFReference? {
        for page in document.pages {
            guard case .pdf(_, let filename, let domain) = page.background else { continue }
            let name = filename.map { PdfLookup.basename($0) } ?? "background.pdf"
            return PDFReference(filename: filename, domain: domain, name: name)
        }
        return nil
    }

    private func fileIsOnDisk(_ id: String) -> Bool {
        guard let url = LocalStore.documentURL(id: id) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    private func libraryCloudStore() -> NotebookDirectory? {
        if PreviewLibrary.isOn { return CloudSession.shared.previewStore }
        if LocalStore.directory.spaceId != LibrarySpace.local { return AccessStore.shared.directory }
        return nil
    }

    private static func launchValue(_ args: [String], _ flag: String) -> String? {
        guard let index = args.firstIndex(of: flag), args.index(after: index) < args.endIndex else {
            return nil
        }
        return args[args.index(after: index)]
    }

    /// Deterministic fixture files for UI testing "Import from Xournal++" without a system picker.
    private static func uiTestXournalImportFiles(mode: String) -> [URL] {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("xw-import-\(UUID().uuidString.lowercased())", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        if mode == "blank" {
            if let doc = Bundle.main.url(forResource: "doc", withExtension: "xopp") {
                return [doc]
            }
            return []
        }
        let pdfPages: [(width: Double, height: Double)] = mode == "missing-mismatch"
            ? [(width: 220, height: 100), (width: 220, height: 140)]
            : [(width: 220, height: 100), (width: 220, height: 140), (width: 220, height: 160)]
        let doc = documentFromPdf(filename: "three-pages.pdf", pages: pdfPages)
        let stroke = Stroke(
            tool: "pen",
            color: Rgba(r: 220, g: 30, b: 30),
            width: 2,
            points: [StrokePoint(x: 20, y: 30, z: -1), StrokePoint(x: 120, y: 30, z: -1)]
        )
        _ = try? insertStroke(doc, pageIndex: 0, stroke: stroke)
        let xoppURL = tmp.appendingPathComponent("Worksheet.xopp")
        if let bytes = try? write(doc) {
            try? bytes.write(to: xoppURL)
        }
        if mode == "paired",
           let bundled = Bundle.main.url(forResource: "three-pages", withExtension: "pdf") {
            let pdfCopy = tmp.appendingPathComponent("three-pages.pdf")
            try? FileManager.default.copyItem(at: bundled, to: pdfCopy)
            return [xoppURL, pdfCopy]
        }
        return [xoppURL]
    }

    func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard var controller = scene?.windows.first(where: \.isKeyWindow)?.rootViewController else { return nil }
        while let presented = controller.presentedViewController, !presented.isBeingDismissed {
            controller = presented
        }
        return controller
    }
}
