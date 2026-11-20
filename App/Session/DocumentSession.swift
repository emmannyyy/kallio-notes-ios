import Foundation
import UIKit
import XoppCore
import XoppRender
import XoppSync

/// One open notebook: the model, its history, and whether the file on disk matches it.
/// Serialising runs on the main thread. Gzip and the file write run on `queue`.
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
    private(set) var fileMatchesModel = false
    private(set) var isSaving = false
    private(set) var lastError: String?
    var onChange: (() -> Void)?

    private let sequencer = SaveSequencer()
    private var scheduler: AutosaveScheduler?
    private let queue = DispatchQueue(label: "xournal.local-save")
    private var running = false
    private var pending = false
    private var newestReserved = 0
    private var waiters: [() -> Void] = []
    private let store = LocalStore.directory

    init(
        notebookId: String,
        document: XoppDocument,
        history: History,
        title: String,
        missingPdf: String? = nil,
        saved: Bool
    ) {
        self.notebookId = notebookId
        self.document = document
        self.history = history
        self.title = title
        self.missingPdf = missingPdf
        self.savedGeneration = saved ? document.generation : document.generation - 1
        self.dirty = !saved
    }

    func replace(document: XoppDocument, title: String? = nil, missingPdf: String? = nil) {
        self.document = document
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
        loadFailed = true
        scheduler?.cancel()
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
        dirty = document.generation != savedGeneration
        if dirty { scheduler?.poke() }
        onChange?()
    }

    func saveForBackground(end: @escaping () -> Void) {
        scheduler?.flush()
        guard dirty || running || pending else {
            end()
            return
        }
        save {
            end()
        }
    }

    /// Snapshot, gzip, and write, then return. The main run loop keeps spinning so the
    /// background queue can hop back without deadlocking.
    func saveAndWait() {
        dispatchPrecondition(condition: .onQueue(.main))
        lastError = nil
        save()
        spinUntilIdle()
        if dirty && !loadFailed {
            lastError = nil
            save()
            spinUntilIdle()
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
        guard document.generation != savedGeneration else {
            flushWaiters()
            return
        }
        let xml = document.saver.xml(document)
        let generation = document.generation
        let ticket = sequencer.capture(bytes: Data(), generation: generation)
        newestReserved = max(newestReserved, ticket.sequence)
        let pageCount = document.pages.count
        let title = self.title
        let missing = missingPdf
        let id = notebookId
        let snapshot = document.pages.first.map { PageSnapshot(page: $0) }
        running = true
        isSaving = true
        queue.async { [weak self] in
            guard let self else { return }
            do {
                let data = try encodeXopp(xml)
                DispatchQueue.main.async {
                    self.finishGzip(
                        data: data,
                        ticket: ticket,
                        generation: generation,
                        pageCount: pageCount,
                        title: title,
                        missing: missing,
                        id: id,
                        snapshot: snapshot
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    self.fail(error)
                }
            }
        }
    }

    /// Reads the file back with `XoppCore` and records whether it matches the open model.
    func verifyRoundTrip(completion: @escaping (Bool) -> Void) {
        let live = modelSignature(document)
        let id = notebookId
        queue.async { [store] in
            let match: Bool
            if let data = try? store.readDocument(id: id),
               let opened = try? read(data: data) {
                match = modelSignature(opened) == live
            } else {
                match = false
            }
            DispatchQueue.main.async { [weak self] in
                self?.fileMatchesModel = match
                self?.onChange?()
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
        id: String,
        snapshot: PageSnapshot?
    ) {
        guard SaveCommit.mayWrite(
            sequence: ticket.sequence,
            landed: sequencer.landedSequence,
            newest: newestReserved,
            bytes: data
        ) else {
            running = false
            if data.isEmpty { lastError = "The save was empty." }
            kickNext()
            return
        }
        let writing = store
        queue.async {
            do {
                try writing.writeDocument(id: id, data: data)
                let hasBackground = writing.hasBackground(id: id)
                try writing.updateListing(
                    id: id,
                    title: title,
                    pageCount: pageCount,
                    updatedAt: LocalLayout.timestamp(),
                    hasBackground: hasBackground,
                    missingPdf: missing
                )
                if let snapshot,
                   let png = Thumbnailer.png(
                    snapshot: snapshot,
                    width: 160,
                    cache: ImageCache(),
                    assets: PdfAssetBag()
                ) {
                    try? writing.writeThumbnail(id: id, data: png)
                }
                DispatchQueue.main.async { [weak self] in
                    self?.didWrite(ticket: ticket, generation: generation)
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    self?.fail(error)
                }
            }
        }
    }

    private func spinUntilIdle() {
        let deadline = Date().addingTimeInterval(30)
        while (running || pending) && Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
    }

    private func didWrite(ticket: SaveTicket, generation: Int) {
        let landed = sequencer.land(ticket)
        if landed, SaveCommit.clearsDirty(writtenGeneration: generation, currentGeneration: document.generation) {
            savedGeneration = generation
            dirty = false
        } else {
            dirty = document.generation != savedGeneration
        }
        lastError = nil
        running = false
        onChange?()
        kickNext()
    }

    private func fail(_ error: Error) {
        running = false
        dirty = document.generation != savedGeneration
        lastError = (error as? LocalizedError)?.errorDescription ?? "The notebook could not be saved."
        onChange?()
        // Keep the document dirty. The next edit or the autosave timer tries again.
        // Do not immediately loop: a disk error would spin.
        pending = false
        isSaving = false
        flushWaiters()
        scheduler?.poke()
    }

    private func kickNext() {
        if !loadFailed, (pending || document.generation != savedGeneration), lastError == nil {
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

    static func autosaveMilliseconds() -> (idle: Double, max: Double) {
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-xwAutosaveMs"),
           args.index(after: index) < args.endIndex,
           let ms = Double(args[args.index(after: index)]),
           ms >= 100 {
            return (ms, ms)
        }
        // Local disk. The 25 s / 2 min pair stays on `AutosaveScheduler` for the cloud upload.
        return (SaveCadence.localIdleMs, SaveCadence.localIdleMs)
    }
}
