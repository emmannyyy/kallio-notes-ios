import Foundation
import UIKit
import XoppCore
import XoppKallio
import XoppRender
import XoppSync

/// One open notebook: the model, its history, and whether the file on disk matches it.
/// A `.kallio` notebook appends what changed; planning runs on the main thread and the write on the
/// store's writer queue. A notebook that could not be converted is still written as a whole `.xopp`:
/// serialising on the main thread, gzip and the file write on the writer queue.
final class DocumentSession {
    let notebookId: String
    var document: XoppDocument
    let history: History
    var title: String
    var missingPdf: String?
    private(set) var dirty = false
    private(set) var savedGeneration: Int
    /// Set when a file failed to parse. Saves are refused so the bytes on disk stay as they were.
    private(set) var loadFailed = false
    private var unreadable = false
    private var writingStopped = false
    private(set) var fileMatchesModel = false
    private(set) var isSaving = false
    private(set) var lastError: String?
    var onChange: (() -> Void)?
    var onCloudChange: (() -> Void)?
    var onTabChange: (() -> Void)?
    /// Fired on the main thread after a save, with the notebook as `.xopp` bytes (for the cloud).
    /// A `.kallio` session builds those bytes only while this is set.
    var onLanded: ((Data, Int) -> Void)?

    /// The open `doc.kallio`. Nil for a notebook still stored as `.xopp`.
    private(set) var notebook: KallioNotebook?
    /// Page id → label, saved inside a `.kallio` notebook.
    private(set) var bookmarkLabels: [String: String]
    /// A newer app made this file: it is shown, never written.
    var isReadOnly: Bool { notebook?.readOnly == true }
    /// Changes the file holds that do not move `document.generation`: bookmarks, hidden layers,
    /// the title, the PDF.
    private var metadataEdits = 0
    private var savedMetadataEdits = 0
    private var compactWork: DispatchWorkItem?
    private static let compactIdleSeconds = 30.0

    private let sequencer = SaveSequencer()
    private var scheduler: AutosaveScheduler?
    private var running = false
    private var pending = false
    private var newestReserved = 0
    private var waiters: [() -> Void] = []
    /// Captured at open. A later account switch cannot move this notebook's writes.
    private let store: LocalDirectory
    private var failureCount = 0
    private var retryWork: DispatchWorkItem?
    private let coverQueue = DispatchQueue(label: "xournal.cover", qos: .utility)
    private let coverCache = ImageCache()
    private var coveredRevision: Int?
    private var lastCoverAt: Date?
    private var coverPending = false
    /// Opened on `coverQueue` only. Reused while the notebook's PDF file stays the same.
    private var coverPdf: (url: URL, stamp: Date?, handle: PdfDocumentHandle)?

    init(
        notebookId: String,
        document: XoppDocument,
        history: History,
        title: String,
        missingPdf: String? = nil,
        saved: Bool,
        store: LocalDirectory? = nil,
        notebook: KallioNotebook? = nil
    ) {
        self.notebook = notebook
        self.bookmarkLabels = notebook?.bookmarks ?? [:]
        self.notebookId = notebookId
        self.document = document
        self.history = history
        self.title = title
        self.missingPdf = missingPdf
        self.store = store ?? LocalStore.directory.pinned()
        self.savedGeneration = saved ? document.generation : document.generation - 1
        self.dirty = !saved
        if notebook?.readOnly == true { markUnreadable() }
    }

    private var needsWrite: Bool {
        document.generation != savedGeneration || metadataEdits != savedMetadataEdits
    }

    func replace(document: XoppDocument, title: String? = nil, missingPdf: String? = nil) {
        self.document = document
        // The open file belongs to the old document: the next save writes a `.xopp` that supersedes it.
        notebook = nil
        history.clear()
        if let title { self.title = title }
        if let missingPdf { self.missingPdf = missingPdf }
        savedGeneration = document.generation - 1
        dirty = true
        loadFailed = false
        fileMatchesModel = false
    }

    /// A parse failure. The session must not write, even if something still calls save.
    func markUnreadable() {
        unreadable = true
        loadFailed = true
        scheduler?.cancel()
        retryWork?.cancel()
        compactWork?.cancel()
    }

    /// Drop unsaved edits. A retry must not write them after the user discards.
    func stopWriting() {
        dispatchPrecondition(condition: .onQueue(.main))
        loadFailed = true
        writingStopped = true
        scheduler?.cancel()
        retryWork?.cancel()
        compactWork?.cancel()
    }

    /// #79: undo `stopWriting` when what it was for (a cloud reload) did not replace this session,
    /// so edits made since are saved after all. A file that failed to parse stays read-only.
    func resumeWriting() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard writingStopped, !unreadable else { return }
        writingStopped = false
        loadFailed = false
        noteEdit()
    }

    func startAutosave(busy: @escaping () -> Bool) {
        let timings = Self.autosaveMilliseconds()
        scheduler = AutosaveScheduler(
            idleMs: timings.idle,
            maxMs: timings.max,
            save: { [weak self] in self?.save() },
            busy: busy
        )
    }

    /// An edit, including the one a pen-up commits. Local saves debounce 2 s from this call.
    func noteEdit() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !loadFailed else { return }
        compactWork?.cancel()
        dirty = needsWrite
        if dirty { scheduler?.poke() }
        notifyChange()
    }

    /// A change that only a `.kallio` file records. A `.xopp` session ignores it.
    func noteMetadataEdit() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard notebook != nil, !loadFailed else { return }
        metadataEdits += 1
        noteEdit()
    }

    func setBookmarks(_ labels: [String: String]) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard notebook != nil, labels != bookmarkLabels else { return }
        bookmarkLabels = labels
        noteMetadataEdit()
    }

    private func notifyChange() {
        onChange?()
        onCloudChange?()
        onTabChange?()
    }

    func saveForBackground(end: @escaping () -> Void) {
        scheduler?.flush()
        guard needsWrite || running || pending else {
            compactIfIdle(completion: end)
            return
        }
        save {
            self.compactIfIdle(completion: end)
        }
    }

    /// Drops the bytes earlier saves left behind, when there are enough of them. Does nothing while a
    /// save runs or edits wait.
    func compactIfIdle(completion: (() -> Void)? = nil) {
        dispatchPrecondition(condition: .onQueue(.main))
        compactWork?.cancel()
        guard let notebook, !loadFailed, !running, !needsWrite,
              let plan = notebook.planCompact(force: false) else {
            completion?()
            return
        }
        // Saves asked for now wait, as for a running save.
        running = true
        let id = notebookId
        let base = notebook.archive
        let url = notebook.url
        store.writer.async { [weak self] in
            // Compaction rewrites the file from what this session last saw: skip it if that is old.
            let result = KallioManifestReader.hasMovedOn(url, from: base) ? nil : Result { try plan.run() }
            DispatchQueue.main.async {
                switch result {
                case .success(let archive):
                    notebook.didCompact(archive)
                case .failure(let error):
                    NSLog("kallio-compact-failed %@ %@", id, String(describing: error))
                case nil:
                    NSLog("kallio-compact-skipped %@", id)
                }
                if let self {
                    self.running = false
                    self.kickNext()
                }
                completion?()
            }
        }
    }

    @MainActor
    func compact() async {
        await withCheckedContinuation { continuation in
            compactIfIdle { continuation.resume() }
        }
    }

    private func scheduleIdleCompaction() {
        compactWork?.cancel()
        guard notebook != nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.compactIfIdle() }
        compactWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.compactIdleSeconds, execute: work)
    }

    /// Waits until the newest snapshot is on disk, the save fails, or 30 s passes.
    /// Does not spin the main run loop, so a second tap cannot re-enter the caller.
    /// Isolated to the main actor: a nonisolated async method starts on the cooperative
    /// pool even when the caller is already on the main actor, and the save state is main-thread only.
    @MainActor
    func saveAndWait() async -> Bool {
        dispatchPrecondition(condition: .onQueue(.main))
        return await withCheckedContinuation { continuation in
            let gate = ResumeGate()
            let finish: (Bool) -> Void = { ok in
                guard gate.claim() else { return }
                continuation.resume(returning: ok)
            }
            save {
                finish(self.loadFailed || !self.needsWrite)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
                finish(false)
            }
        }
    }

    func refreshListing() {
        dispatchPrecondition(condition: .onQueue(.main))
        try? store.updateListing(
            id: notebookId,
            title: title,
            pageCount: document.pages.count,
            updatedAt: LocalLayout.timestamp(),
            hasBackground: store.hasBackground(id: notebookId),
            missingPdf: missingPdf
        )
    }

    /// Page 1 as a cover. Off the save path: at most once a minute, and again when leaving.
    func scheduleCover(force: Bool, done: (() -> Void)? = nil) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let page = document.pages.first else {
            done?()
            return
        }
        if page.revision == coveredRevision {
            done?()
            return
        }
        if coverPending && !force {
            done?()
            return
        }
        if !force, let lastCoverAt, Date().timeIntervalSince(lastCoverAt) < 60 {
            done?()
            return
        }
        // A whiteboard's cover is its saved, content-sized page, not the grown open page.
        let coverPage = Whiteboard.pagesForExport(document, measure: measureTextBox).first ?? page
        let snapshot = PageSnapshot(page: coverPage)
        let revision = page.revision
        let width = Self.coverPixelWidth()
        let id = notebookId
        let writing = store
        let cache = coverCache
        let pdfURL = Self.coverPdfURL(page: page, store: writing, id: id)
        coverPending = true
        coverQueue.async { [weak self] in
            let png = Thumbnailer.png(
                snapshot: snapshot,
                width: width,
                cache: cache,
                assets: PdfAssetBag(),
                pdfDocument: pdfURL.flatMap { self?.coverPdfHandle($0) }
            )
            if let png {
                try? writing.writeThumbnail(id: id, data: png)
            }
            DispatchQueue.main.async {
                guard let self else {
                    done?()
                    return
                }
                self.coveredRevision = revision
                self.lastCoverAt = Date()
                self.coverPending = false
                NotificationCenter.default.post(name: .xournalCoverUpdated, object: id)
                done?()
            }
        }
    }

    /// The PDF was attached or replaced: the next cover must repaint even if the ink did not change,
    /// and a `.kallio` notebook must take the new file in.
    func pdfChanged() {
        dispatchPrecondition(condition: .onQueue(.main))
        coveredRevision = nil
        scheduleCover(force: true)
        guard let notebook, let url = backgroundPdfURL else { return }
        // Hashed here so that `planSave` does not read a large PDF on the main thread.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            _ = try? notebook.warmPdfKey(url)
            DispatchQueue.main.async { self?.noteMetadataEdit() }
        }
    }

    private var backgroundPdfURL: URL? {
        store.hasBackground(id: notebookId) ? store.fileURL(id: notebookId, name: LocalNotebookName.background) : nil
    }

    private static func coverPdfURL(page: Page, store: LocalDirectory, id: String) -> URL? {
        guard case .pdf = page.background, store.hasBackground(id: id) else { return nil }
        return store.fileURL(id: id, name: LocalNotebookName.background)
    }

    /// Runs on `coverQueue`. Re-opens the PDF when the file was replaced (Choose PDF).
    private func coverPdfHandle(_ url: URL) -> PdfDocumentHandle? {
        let stamp = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        if let coverPdf, coverPdf.url == url, coverPdf.stamp == stamp {
            return coverPdf.handle
        }
        guard let handle = try? PdfDocumentHandle(url: url) else {
            coverPdf = nil
            return nil
        }
        coverPdf = (url, stamp, handle)
        return handle
    }

    /// Writes the cover, then returns. Used before the cloud cover upload.
    @MainActor
    func writeCover(force: Bool) async {
        await withCheckedContinuation { continuation in
            let gate = ResumeGate()
            DispatchQueue.main.async {
                self.scheduleCover(force: force) {
                    guard gate.claim() else { return }
                    continuation.resume()
                }
            }
        }
    }

    func save(completion: (() -> Void)? = nil) {
        dispatchPrecondition(condition: .onQueue(.main))
        if let completion { waiters.append(completion) }
        guard !loadFailed else {
            flushWaiters()
            return
        }
        if running {
            pending = true
            return
        }
        guard needsWrite else {
            flushWaiters()
            return
        }
        compactWork?.cancel()
        if let notebook {
            saveKallio(notebook)
        } else {
            saveXopp()
        }
    }

    private func saveKallio(_ notebook: KallioNotebook) {
        let generation = document.generation
        let metadata = metadataEdits
        let ticket = sequencer.capture(bytes: Data(), generation: generation)
        newestReserved = max(newestReserved, ticket.sequence)
        // A whiteboard's page node carries its content size, as a `.xopp` save would leave it.
        document.saver.prepareWhiteboard(document)
        let xml = onLanded == nil ? nil : cloudXML()
        let plan: KallioSavePlan?
        do {
            plan = try notebook.planSave(KallioLibrary.saveInput(
                title: title,
                bookmarks: bookmarkLabels,
                pdf: backgroundPdfURL
            ))
        } catch {
            fail(error)
            return
        }
        let pageCount = document.pages.count
        let title = self.title
        let missing = missingPdf
        let id = notebookId
        running = true
        isSaving = true
        let writing = store
        let base = notebook.archive
        let url = notebook.url
        // After a failed attempt the file may hold part of our own save, which is ours to overwrite.
        let checkFile = failureCount == 0
        writing.writer.async { [weak self] in
            do {
                #if DEBUG || XW_TEST_HOOKS
                if LaunchArgs.current.contains("-xwFailSaves") {
                    throw POSIXError(.ENOSPC)
                }
                #endif
                if plan != nil, checkFile, KallioManifestReader.hasMovedOn(url, from: base) {
                    throw SaveFailure(message: "This notebook was changed somewhere else. Close it and open it again.")
                }
                let result = try plan?.write()
                try? writing.updateListing(
                    id: id,
                    title: title,
                    pageCount: pageCount,
                    updatedAt: LocalLayout.timestamp(),
                    hasBackground: writing.hasBackground(id: id),
                    missingPdf: missing
                )
                let bytes = xml.flatMap { try? encodeXopp($0) }
                DispatchQueue.main.async {
                    if let result, let plan { notebook.didSave(result, plan: plan) }
                    self?.didWriteKallio(bytes: bytes, ticket: ticket, generation: generation, metadata: metadata)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.fail(error)
                }
            }
        }
    }

    /// The `.xopp` the cloud keeps receiving. It loads every page. Nil when a page cannot be read:
    /// uploading it would replace the cloud's copy of that page with an empty one.
    private func cloudXML() -> Data? {
        let xml = document.saver.xml(document)
        if document.pages.contains(where: { $0.damage != nil }) {
            NSLog("kallio-cloud-skipped-damaged-page %@", notebookId)
            return nil
        }
        return xml
    }

    private func didWriteKallio(bytes: Data?, ticket: SaveTicket, generation: Int, metadata: Int) {
        if sequencer.land(ticket) {
            savedMetadataEdits = metadata
            if SaveCommit.clearsDirty(writtenGeneration: generation, currentGeneration: document.generation) {
                savedGeneration = generation
            }
        }
        dirty = needsWrite
        lastError = nil
        failureCount = 0
        retryWork?.cancel()
        running = false
        if let bytes { onLanded?(bytes, generation) }
        notifyChange()
        scheduleCover(force: false)
        kickNext()
        if !running { scheduleIdleCompaction() }
    }

    private func saveXopp() {
        let xml = document.saver.xml(document)
        let generation = document.generation
        let ticket = sequencer.capture(bytes: Data(), generation: generation)
        newestReserved = max(newestReserved, ticket.sequence)
        let pageCount = document.pages.count
        let title = self.title
        let missing = missingPdf
        let id = notebookId
        running = true
        isSaving = true
        let writing = store
        writing.writer.async {
            do {
                let data = try encodeXopp(xml)
                DispatchQueue.main.async { [weak self] in
                    self?.finishGzip(
                        data: data,
                        ticket: ticket,
                        generation: generation,
                        pageCount: pageCount,
                        title: title,
                        missing: missing,
                        id: id
                    )
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    self?.fail(error)
                }
            }
        }
    }

    #if DEBUG || XW_TEST_HOOKS
    /// UI tests (SHP-13..16): the notebook as saved on disk, read back with `XoppCore`.
    func readSaved(completion: @escaping (XoppDocument?) -> Void) {
        let id = notebookId
        let kallio = notebook?.url
        store.writer.async { [store] in
            let opened: XoppDocument?
            if let kallio {
                opened = (try? KallioNotebook.open(kallio))?.document
            } else {
                opened = (try? store.readDocument(id: id)).flatMap { try? read(data: $0) }
            }
            DispatchQueue.main.async { completion(opened) }
        }
    }
    #endif

    /// Reads the file back and records whether it matches the open model. A `.kallio` file rounds
    /// coordinates, so its pages are compared by number and id.
    func verifyRoundTrip(completion: @escaping (Bool) -> Void) {
        if let url = notebook?.url {
            let ids = document.pages.map(\.id)
            store.writer.async {
                let match = (try? KallioNotebook.open(url))?.document.pages.map(\.id) == ids
                DispatchQueue.main.async { [weak self] in
                    self?.fileMatchesModel = match
                    self?.notifyChange()
                    completion(match)
                }
            }
            return
        }
        // A whiteboard's file holds its content size, not the size the view grew it to.
        let live = modelSignature(document.isWhiteboard
            ? XoppDocument(
                creator: document.creator,
                fileversion: document.fileversion,
                title: document.title,
                pages: Whiteboard.pagesForExport(document, measure: measureTextBox),
                xml: document.xml
            )
            : document)
        let id = notebookId
        store.writer.async { [store] in
            let match: Bool
            if let data = try? store.readDocument(id: id),
               let opened = try? read(data: data) {
                match = modelSignature(opened) == live
            } else {
                match = false
            }
            DispatchQueue.main.async { [weak self] in
                self?.fileMatchesModel = match
                self?.notifyChange()
                completion(match)
            }
        }
    }

    private func finishGzip(
        data: Data,
        ticket: SaveTicket,
        generation: Int,
        pageCount: Int,
        title: String,
        missing: String?,
        id: String
    ) {
        guard SaveCommit.mayWrite(
            sequence: ticket.sequence,
            landed: sequencer.landedSequence,
            newest: newestReserved,
            bytes: data
        ) else {
            if data.isEmpty {
                fail(SaveFailure(message: "The save was empty."))
                return
            }
            running = false
            kickNext()
            return
        }
        let writing = store
        writing.writer.async { [weak self] in
            do {
                #if DEBUG || XW_TEST_HOOKS
                if LaunchArgs.current.contains("-xwFailSaves") {
                    throw POSIXError(.ENOSPC)
                }
                #endif
                // A `doc.kallio` beside it would hide this save.
                try writing.writeSupersedingDocument(id: id, data: data)
                try? writing.updateListing(
                    id: id,
                    title: title,
                    pageCount: pageCount,
                    updatedAt: LocalLayout.timestamp(),
                    hasBackground: writing.hasBackground(id: id),
                    missingPdf: missing
                )
                DispatchQueue.main.async {
                    self?.didWrite(data: data, ticket: ticket, generation: generation)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.fail(error)
                }
            }
        }
    }

    private func didWrite(data: Data, ticket: SaveTicket, generation: Int) {
        let filed = SaveHandoff.filed(ticket, bytes: data)
        let landed = sequencer.land(filed)
        if landed, SaveCommit.clearsDirty(writtenGeneration: generation, currentGeneration: document.generation) {
            savedGeneration = generation
            dirty = false
        } else {
            dirty = needsWrite
        }
        lastError = nil
        failureCount = 0
        retryWork?.cancel()
        running = false
        onLanded?(filed.bytes, generation)
        notifyChange()
        scheduleCover(force: false)
        kickNext()
    }

    private func fail(_ error: Error) {
        running = false
        dirty = needsWrite
        lastError = Self.message(for: error)
        notifyChange()
        pending = false
        isSaving = false
        flushWaiters()
        guard !loadFailed else { return }
        failureCount += 1
        let seconds = backoffDelay(attempt: failureCount - 1) / 1000
        retryWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.lastError != nil, !self.loadFailed else { return }
            self.scheduler?.poke()
        }
        retryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func kickNext() {
        if !loadFailed, (pending || needsWrite), lastError == nil {
            pending = false
            save()
            return
        }
        pending = false
        isSaving = false
        flushWaiters()
    }

    private func flushWaiters() {
        let waiting = waiters
        waiters.removeAll()
        isSaving = running || pending
        waiting.forEach { $0() }
    }

    static func message(for error: Error) -> String {
        if let save = error as? SaveFailure { return save.message }
        if let posix = error as? POSIXError, posix.code == .ENOSPC {
            return "This iPad is out of storage."
        }
        let ns = error as NSError
        if ns.domain == NSPOSIXErrorDomain && ns.code == Int(POSIXErrorCode.ENOSPC.rawValue) {
            return "This iPad is out of storage."
        }
        if ns.domain == NSCocoaErrorDomain && ns.code == NSFileWriteOutOfSpaceError {
            return "This iPad is out of storage."
        }
        return (error as? LocalizedError)?.errorDescription ?? "Could not save the file."
    }

    static func coverPixelWidth() -> Int {
        let scale = UIScreen.main.scale
        return max(1, Int((240.0 * scale).rounded()))
    }

    static func autosaveMilliseconds() -> (idle: Double, max: Double) {
        #if DEBUG || XW_TEST_HOOKS
        let args = LaunchArgs.current
        if let index = args.firstIndex(of: "-xwAutosaveMs"),
           args.index(after: index) < args.endIndex,
           let ms = Double(args[args.index(after: index)]),
           ms >= 100 {
            return (ms, ms)
        }
        #endif
        // Local disk. The 25 s / 2 min pair stays on `AutosaveScheduler` for the cloud upload.
        return (SaveCadence.localIdleMs, SaveCadence.localIdleMs)
    }
}

private struct SaveFailure: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

extension Notification.Name {
    static let xournalCoverUpdated = Notification.Name("xournal-cover-updated")
}

private final class ResumeGate {
    private var done = false
    func claim() -> Bool {
        if done { return false }
        done = true
        return true
    }
}
