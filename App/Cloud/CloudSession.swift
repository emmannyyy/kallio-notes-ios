import Foundation
import XoppSync

/// The open notebook's cloud link. Edits autosave on the web's 25 s / 2 min clock.
/// A local notebook stays local until "Save to cloud".
@MainActor
@Observable
final class CloudSession {
    static let shared = CloudSession()

    private(set) var phase: CloudPhase = .idle
    private(set) var unsaved = false
    private(set) var linked = false
    private(set) var online = true
    private(set) var label = "Save to cloud"
    private(set) var title = "Not in cloud – Save to cloud"
    private(set) var notice: String?
    private(set) var noticeIsError = false
    /// In-memory cloud used by `-xwLibraryPreview`. Tests never touch Supabase.
    let previewStore = InMemoryStore()
    private var controller: CloudSyncController?
    private var seenGeneration = -1
    private var ownerId: String?
    private var usingPreview = false
    private var lastThumbMs: Double?
    private var openId: String?
    private var session: DocumentSession?
    private var pdfName: String?
    private var unsentMarked = false
    private var appliedPhase: CloudPhase = .idle
    private var appliedUnsaved = false

    private init() {
        SyncEngine.shared.start()
    }

    var tappable: Bool {
        controller != nil && (!linked || unsaved)
    }

    func prepare(ownerId: String?, preview: Bool) {
        self.ownerId = ownerId
        usingPreview = preview
    }

    func attach(_ session: DocumentSession, pdfName: String?) {
        let folder = session.notebookId
        _ = CloudClaims.claim(folder)
        openId = folder
        self.session = session
        self.pdfName = pdfName
        unsentMarked = false
        let directory = LocalStore.directory.pinned()
        let meta = try? directory.readMeta(id: folder)
        let cloud = activeStore()
        let owner = ownerId ?? (usingPreview ? PreviewLibrary.ownerId : nil)
        let cloudId = meta?.cloudId ?? folder
        let version = meta?.baseVersion ?? 0
        let isLinked = meta?.cloudId != nil && version >= 1
        if let cloud, let owner, isLinked {
            let made = CloudControllers.make(
                store: cloud,
                ownerId: owner,
                online: online,
                folderId: folder,
                directory: directory
            )
            controller = made
            let pages = session.document.pages.count
            let title = session.title
            let generation = session.document.generation
            let name = pdfName
            let unsent = meta?.unsent == true
            let pdfPath = meta?.cloudPdfPath
            SyncEngine.shared.queue.async {
                made.attachCloud(id: cloudId, version: version, title: title, pdfPath: pdfPath)
                made.pageCount = pages
                if made.link?.pdfPath == nil, directory.hasBackground(id: folder),
                   let url = directory.fileURL(id: folder, name: LocalNotebookName.background),
                   let data = try? Data(contentsOf: url), !data.isEmpty {
                    made.pdf = data
                    made.pdfName = name ?? "background.pdf"
                }
                if unsent, let bytes = try? directory.readDocument(id: folder), !bytes.isEmpty {
                    made.noteEdit(generation: generation)
                    made.noteLanded(bytes: bytes, generation: generation)
                }
                let snapshot = Self.snapshot(made)
                Task { @MainActor in
                    self.apply(snapshot)
                }
            }
        } else if let cloud, let owner {
            let made = CloudControllers.make(
                store: cloud,
                ownerId: owner,
                online: online,
                folderId: folder,
                directory: directory
            )
            controller = made
            let title = session.title
            SyncEngine.shared.queue.async {
                made.attachLocal(id: folder, title: title)
                let snapshot = Self.snapshot(made)
                Task { @MainActor in
                    self.apply(snapshot)
                }
            }
        } else {
            controller = nil
        }
        seenGeneration = session.document.generation
        let previous = session.onChange
        session.onChange = { [weak session] in
            previous?()
            guard let session else { return }
            let generation = session.document.generation
            Task { @MainActor in
                CloudSession.shared.edited(generation: generation)
            }
        }
        session.onLanded = { bytes, generation in
            Task { @MainActor in
                CloudSession.shared.landed(bytes: bytes, generation: generation)
            }
        }
        if session.dirty {
            edited(generation: session.document.generation)
        }
        publishFromController()
    }

    func saveToCloud() {
        guard controller != nil else {
            notice = "Sign in to save to the cloud."
            noticeIsError = false
            return
        }
        mutate { $0.saveToCloud() }
    }

    /// Flushes the open notebook. Returns after the upload, or after 10 seconds if it is still going.
    func leave() async {
        let folder = openId
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let gate = LeaveGate()
            let finish = {
                guard gate.claim() else { return }
                continuation.resume()
            }
            guard let controller else {
                finish()
                return
            }
            SyncEngine.shared.queue.async {
                controller.leave()
                let snapshot = Self.snapshot(controller)
                Task { @MainActor in
                    self.apply(snapshot)
                    finish()
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                finish()
            }
        }
        controller = nil
        session = nil
        openId = nil
        if let folder { CloudClaims.release(folder) }
    }

    func background(done: @escaping () -> Void = {}) {
        guard let controller else {
            done()
            return
        }
        SyncEngine.shared.queue.async {
            controller.background()
            let snapshot = Self.snapshot(controller)
            Task { @MainActor in
                self.apply(snapshot)
                done()
            }
        }
    }

    func setOnline(_ online: Bool) {
        let changed = self.online != online
        self.online = online
        mutate { $0.setOnline(online) }
        if online && changed { drainUnsent() }
    }

    /// Uploads notebooks that were edited offline and then killed, except the one open now.
    func drainUnsent() {
        guard let owner = ownerId ?? (usingPreview ? PreviewLibrary.ownerId : nil),
              let store = activeStore() else { return }
        let directory = LocalStore.directory.pinned()
        let open = openId
        let onlineNow = online
        SyncEngine.shared.queue.async {
            let metas = PendingSaveStore.loadUnsent(directory: directory)
            for meta in metas {
                if meta.id == open { continue }
                guard CloudClaims.claim(meta.id) else { continue }
                guard let cloudId = meta.cloudId, let version = meta.baseVersion, version >= 1,
                      let bytes = try? directory.readDocument(id: meta.id), !bytes.isEmpty else {
                    CloudClaims.release(meta.id)
                    continue
                }
                let made = CloudControllers.make(
                    store: store,
                    ownerId: owner,
                    online: onlineNow,
                    folderId: meta.id,
                    directory: directory
                )
                made.attachCloud(id: cloudId, version: version, title: meta.title, pdfPath: meta.cloudPdfPath)
                made.pageCount = max(meta.pageCount, 1)
                if made.link?.pdfPath == nil, directory.hasBackground(id: meta.id),
                   let url = directory.fileURL(id: meta.id, name: LocalNotebookName.background),
                   let data = try? Data(contentsOf: url), !data.isEmpty {
                    made.pdf = data
                    made.pdfName = "background.pdf"
                }
                made.noteEdit(generation: 1)
                made.noteLanded(bytes: bytes, generation: 1)
                if onlineNow { made.leave() }
                CloudClaims.release(meta.id)
            }
        }
    }

    func dismissNotice() {
        notice = nil
        noticeIsError = false
        controller.map { made in
            SyncEngine.shared.queue.async { made.dismissNotice() }
        }
    }

    func uploadCover(notebookId: String, reason: String) {
        guard coverMayUpload(linked: linked) else { return }
        let owner = ownerId ?? (usingPreview ? PreviewLibrary.ownerId : nil)
        let store = activeStore()
        guard let owner, let store else { return }
        let nowMs = Date().timeIntervalSince1970 * 1000
        let known = lastThumbMs != nil
        let last = lastThumbMs
        let directory = LocalStore.directory.pinned()
        SyncEngine.shared.queue.async { [weak self] in
            let path = CoverUploader.uploadIfDue(
                notebookId: notebookId,
                ownerId: owner,
                store: store,
                directory: directory,
                knownCover: known,
                lastCaptureMs: last,
                nowMs: nowMs,
                reason: reason
            )
            guard path != nil else { return }
            Task { @MainActor in self?.lastThumbMs = nowMs }
        }
    }

    private func activeStore() -> NotebookDirectory? {
        if usingPreview { return previewStore }
        if ownerId != nil { return AccessStore.shared.directory }
        return nil
    }

    private func edited(generation: Int) {
        guard generation != seenGeneration else { return }
        seenGeneration = generation
        let folder = openId
        mutate { controller in
            controller.noteEdit(generation: generation)
            if controller.link?.linked == true, let folder {
                Task { @MainActor in
                    self.markUnsentOnce(folder)
                }
            }
        }
    }

    private func markUnsentOnce(_ folder: String) {
        guard !unsentMarked else { return }
        unsentMarked = true
        let directory = LocalStore.directory.pinned()
        directory.writer.async {
            guard var meta = try? directory.readMeta(id: folder), meta.unsent != true else { return }
            meta.unsent = true
            try? directory.writeMeta(meta)
        }
    }

    private func landed(bytes: Data, generation: Int) {
        let pages = session?.document.pages.count ?? 1
        mutate { controller in
            controller.pageCount = pages
            controller.noteLanded(bytes: bytes, generation: generation)
        }
    }

    private func mutate(_ body: @escaping (CloudSyncController) -> Void) {
        guard let controller else {
            publishFromController()
            return
        }
        SyncEngine.shared.queue.async {
            body(controller)
            let snapshot = Self.snapshot(controller)
            Task { @MainActor in
                self.apply(snapshot)
            }
        }
    }

    private struct Snapshot {
        var token: ObjectIdentifier
        var phase: CloudPhase
        var unsaved: Bool
        var linked: Bool
        var notice: String?
        var noticeIsError: Bool
        var savedAtMs: Double?
        var queued: Bool
    }

    private static func snapshot(_ controller: CloudSyncController) -> Snapshot {
        Snapshot(
            token: ObjectIdentifier(controller),
            phase: controller.phase,
            unsaved: controller.unsaved,
            linked: controller.link?.linked == true,
            notice: controller.notice,
            noticeIsError: controller.noticeIsError,
            savedAtMs: controller.savedAtMs,
            queued: !controller.queue.isEmpty
        )
    }

    private func apply(_ snapshot: Snapshot) {
        guard let controller, ObjectIdentifier(controller) == snapshot.token else { return }
        let phaseChanged = appliedPhase != snapshot.phase
        let unsavedChanged = appliedUnsaved != snapshot.unsaved
        let finishedSave = !snapshot.queued && snapshot.phase == .saved && (appliedPhase == .saving || appliedUnsaved)
        phase = snapshot.phase
        unsaved = snapshot.unsaved
        linked = snapshot.linked
        appliedPhase = snapshot.phase
        appliedUnsaved = snapshot.unsaved
        noticeIsError = snapshot.noticeIsError
        if let notice = snapshot.notice, !notice.isEmpty {
            self.notice = notice
        } else if !snapshot.noticeIsError, snapshot.phase == .saved, snapshot.notice == nil {
            if self.noticeIsError { self.notice = nil }
        }
        refreshLabels(savedAt: snapshot.savedAtMs)
        guard phaseChanged || unsavedChanged, let folder = openId else { return }
        let directory = LocalStore.directory.pinned()
        if finishedSave {
            unsentMarked = false
            directory.writer.async {
                directory.clearPending(id: folder)
                if var meta = try? directory.readMeta(id: folder) {
                    meta.unsent = false
                    try? directory.writeMeta(meta)
                }
                directory.setExcludedFromBackup(id: folder, excluded: true)
            }
            uploadCover(notebookId: folder, reason: "save")
        } else if snapshot.unsaved {
            directory.writer.async {
                directory.setExcludedFromBackup(id: folder, excluded: false)
            }
        }
    }

    private func refreshLabels(savedAt: Double?) {
        let text = cloudStatusText(
            linked: linked,
            phase: phase,
            savedAt: savedAt,
            now: Date().timeIntervalSince1970 * 1000,
            online: online,
            unsaved: unsaved
        )
        label = text.label
        title = text.title
    }

    private func publishFromController() {
        linked = controller?.link?.linked == true
        phase = controller?.phase ?? .idle
        unsaved = controller?.unsaved ?? false
        appliedPhase = phase
        appliedUnsaved = unsaved
        refreshLabels(savedAt: nil)
    }
}

/// One uploader per notebook. A drain and an open editor cannot both insert a row.
enum CloudClaims {
    private static let lock = NSLock()
    private static var ids = Set<String>()

    static func claim(_ id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if ids.contains(id) { return false }
        ids.insert(id)
        return true
    }

    static func release(_ id: String) {
        lock.lock()
        ids.remove(id)
        lock.unlock()
    }
}

private enum CloudControllers {
    static func make(
        store: CloudStore,
        ownerId: String,
        online: Bool,
        folderId: String,
        directory: LocalDirectory
    ) -> CloudSyncController {
        let queue = SyncEngine.shared.queue
        let made = CloudSyncController(
            store: store,
            ownerId: ownerId,
            online: online,
            setTimer: { function, ms in
                let work = DispatchWorkItem(block: function)
                queue.asyncAfter(deadline: .now() + ms / 1000, execute: work)
                return work
            },
            clearTimer: { token in
                (token as? DispatchWorkItem)?.cancel()
            }
        )
        made.objectSuffix = { randomObjectSuffix() }
        made.onLink = { link in
            directory.writer.async {
                guard var meta = try? directory.readMeta(id: folderId) else { return }
                applyCloudLink(&meta, link)
                try? directory.writeMeta(meta)
            }
        }
        return made
    }
}

private final class LeaveGate {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

enum PreviewLibrary {
    static let ownerId = "cccccccc-cccc-4ccc-8ccc-cccccccccccc"
    static var isOn: Bool {
        ProcessInfo.processInfo.arguments.contains("-xwLibraryPreview")
    }
}
