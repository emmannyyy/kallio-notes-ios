import Foundation
import XoppSync

/// The preview library's in-memory cloud. Not main-actor: the launch seed fills it before any UI.
enum PreviewCloud {
    static let store = InMemoryStore()
}

/// Cloud sync state for every loaded open tab. Edits autosave on the web's 25 s / 2 min clock.
/// A local notebook stays local until "Save to cloud".
/// Publishes the active tab's status for the top chip while keeping background loaded tabs syncing.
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
    /// The in-memory cloud of `-xwLibraryPreview` (UI tests and screenshots).
    nonisolated var previewStore: InMemoryStore { PreviewCloud.store }
    /// SAV-06: the open notebook another device saved while this tab had unsaved edits.
    private(set) var staleNotice: StaleNotice?
    /// An answer to the banner is running.
    private(set) var staleBusy = false
    /// UI tests: notebooks reloaded in place (clean tab, or Load theirs / Keep mine).
    private(set) var reloadsInPlace = 0
    private var staleTimer: Timer?

    struct StaleNotice: Equatable {
        var id: String
        var version: Int
        var title: String
    }

    /// Notified when any open tab's cloud-unsaved state changes, so the tab strip can show a dot.
    var onTabUnsavedChange: ((String, Bool) -> Void)?

    private final class TabEntry {
        let folderId: String
        weak var session: DocumentSession?
        var controller: CloudSyncController?
        var pdfName: String?
        var seenGeneration = -1
        var unsentMarked = false
        var lastThumbMs: Double?
        var phase: CloudPhase = .idle
        var unsaved = false
        var linked = false
        var notice: String?
        var noticeIsError = false
        var savedAtMs: Double?
        var appliedPhase: CloudPhase = .idle
        var appliedUnsaved = false
        /// A leave is flushing this link; attaching the same document again cancels the detach.
        var leaving = false
        /// The newer server version waiting for "Keep mine as a copy" / "Load theirs".
        var stale: Int?
        var title = ""

        init(folderId: String, session: DocumentSession, pdfName: String?) {
            self.folderId = folderId
            self.session = session
            self.pdfName = pdfName
        }
    }

    private var entries: [String: TabEntry] = [:]
    /// Link state of tabs that just left, read once by the cover upload that follows the leave.
    private var leftLinks: [String: (linked: Bool, lastThumbMs: Double?)] = [:]
    private var activeId: String?
    private var ownerId: String?
    private var usingPreview = false
    /// An account deletion is running: nothing may reach the cloud.
    private var suspended = false

    private init() {
        SyncEngine.shared.start()
    }

    var tappable: Bool {
        guard let entry = activeEntry else { return false }
        return entry.controller != nil && (!entry.linked || entry.unsaved)
    }

    private var activeEntry: TabEntry? {
        guard let activeId else { return nil }
        return entries[activeId]
    }

    func prepare(ownerId: String?, preview: Bool) {
        self.ownerId = ownerId
        usingPreview = preview
    }

    /// Stops new uploads and waits for the ones already queued.
    func suspendSync() async {
        suspended = true
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            SyncEngine.shared.queue.async { continuation.resume() }
        }
    }

    func endSuspension() {
        suspended = false
    }

    func resumeSync() {
        endSuspension()
        drainUnsent()
    }

    /// `makeActive == false` links a background tab (an eviction cancelled after its leave).
    func attach(_ session: DocumentSession, pdfName: String?, makeActive: Bool = true) {
        let folder = session.notebookId
        if let existing = entries[folder], existing.session === session {
            existing.leaving = false
            if makeActive {
                activeId = folder
                publishActive()
            }
            return
        }
        _ = CloudClaims.claim(folder)
        leftLinks.removeValue(forKey: folder)
        let entry = TabEntry(folderId: folder, session: session, pdfName: pdfName)
        entries[folder] = entry
        if makeActive { activeId = folder }

        let directory = LocalStore.directory.pinned()
        let meta = try? directory.readMeta(id: folder)
        // A file from a newer app is shown, never written back or uploaded.
        let cloud = session.isReadOnly ? nil : activeStore()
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
            entry.controller = made
            let pages = session.document.pages.count
            let title = session.title
            let generation = session.document.generation
            let name = pdfName
            let unsent = meta?.unsent == true
            let pdfPath = meta?.cloudPdfPath
            SyncEngine.shared.queue.async {
                // Never upload over a newer save from another device: ask first (SAV-06).
                made.holdOnStale = true
                made.attachCloud(id: cloudId, version: version, title: title, pdfPath: pdfPath)
                made.pageCount = pages
                if made.link?.pdfPath == nil, directory.hasBackground(id: folder),
                   let url = directory.fileURL(id: folder, name: LocalNotebookName.background),
                   let data = try? Data(contentsOf: url), !data.isEmpty {
                    made.pdf = data
                    made.pdfName = name ?? "background.pdf"
                }
                if unsent,
                   let bytes = Self.storedXopp(id: folder, in: directory), !bytes.isEmpty {
                    made.noteEdit(generation: generation)
                    made.noteLanded(bytes: bytes, generation: generation)
                }
                let snapshot = Self.snapshot(made, folderId: folder)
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
            entry.controller = made
            let title = session.title
            SyncEngine.shared.queue.async {
                made.attachLocal(id: folder, title: title)
                let snapshot = Self.snapshot(made, folderId: folder)
                Task { @MainActor in
                    self.apply(snapshot)
                }
            }
        } else {
            entry.controller = nil
        }

        entry.seenGeneration = session.document.generation
        session.onCloudChange = { [weak session] in
            guard let session else { return }
            let generation = session.document.generation
            let notebookId = session.notebookId
            Task { @MainActor in
                CloudSession.shared.edited(notebookId: notebookId, generation: generation)
            }
        }
        // Only with a cloud controller: a `.kallio` session builds `.xopp` bytes only for a listener.
        if entry.controller == nil {
            session.onLanded = nil
        } else {
            session.onLanded = { [weak session] bytes, generation in
                let notebookId = session?.notebookId ?? folder
                Task { @MainActor in
                    CloudSession.shared.landed(notebookId: notebookId, bytes: bytes, generation: generation)
                }
            }
        }
        if session.dirty {
            edited(notebookId: folder, generation: session.document.generation)
        }
        publishFromEntry(entry)
    }

    func setActive(notebookId: String?) {
        activeId = notebookId
        publishActive()
    }

    /// The notebook's background PDF was replaced on this iPad (Append PDF pages). While the cloud
    /// has no PDF for it yet, the next upload takes the new bytes.
    func backgroundPdfChanged(notebookId: String) {
        guard let controller = entries[notebookId]?.controller else { return }
        let directory = LocalStore.directory.pinned()
        SyncEngine.shared.queue.async {
            guard controller.link?.pdfPath == nil,
                  let url = directory.fileURL(id: notebookId, name: LocalNotebookName.background),
                  let data = try? Data(contentsOf: url), !data.isEmpty else { return }
            controller.pdf = data
            if controller.pdfName == nil { controller.pdfName = "background.pdf" }
        }
    }

    // MARK: - SAV-06: changed on another device (web `twoDevice.ts`)

    /// The stale-tab check for the active tab (scene active, every minute, `cloud-check-now`):
    /// newer and clean here reloads in place; newer with unsaved edits shows the banner.
    func checkStale(recheck: Bool = false) {
        if staleTimer == nil {
            staleTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
                Task { @MainActor in CloudSession.shared.checkStale() }
            }
        }
        guard let entry = activeEntry, let controller = entry.controller, !staleBusy else { return }
        let folder = entry.folderId
        let sessionId = entry.session.map(ObjectIdentifier.init)
        let generation = entry.session?.document.generation
        SyncEngine.shared.queue.async {
            let result = controller.checkRemote()
            let snapshot = Self.snapshot(controller, folderId: folder)
            Task { @MainActor in
                self.apply(snapshot)
                guard case .newerClean = result else { return }
                // #79: "clean" was decided on the sync queue. A stroke committed since (or one whose
                // edit notice had not reached the controller yet) must not be dropped by a reload:
                // tell the controller and check again, which now asks (Keep mine / Load theirs).
                guard let live = self.entries[folder]?.session, ObjectIdentifier(live) == sessionId else { return }
                if live.document.generation == generation, !live.dirty {
                    AppModel.shared.reloadFromCloud(folder)
                } else if !recheck {
                    self.recheckAfterEdit(notebookId: folder)
                }
            }
        }
    }

    /// #79: the tab changed while a stale check or a reload was in flight. The controller hears of
    /// the edit before the next check runs (both on the sync queue, in order), so that check sees
    /// unsaved work and shows the "Changed on another device" banner instead of reloading.
    func recheckAfterEdit(notebookId: String) {
        guard let session = entries[notebookId]?.session else { return }
        // Queued now unless the tab's own edit notice already ran (then it is queued already).
        edited(notebookId: notebookId, generation: session.document.generation)
        if activeId == notebookId {
            checkStale(recheck: true)
        }
    }

    /// "Keep mine as a copy": this tab's edits become a new notebook, then the tab loads theirs.
    func keepMineAsCopy() {
        guard let notice = staleNotice, let entry = entries[notice.id], let controller = entry.controller else { return }
        staleBusy = true
        let folder = notice.id
        let directory = LocalStore.directory.pinned()
        let pdfName = entry.pdfName
        let taken = Set(LocalStore.list().map(\.title))
        SyncEngine.shared.queue.async {
            let pdf = directory.hasBackground(id: folder)
                ? directory.fileURL(id: folder, name: LocalNotebookName.background).flatMap { try? Data(contentsOf: $0) }
                : nil
            let title = conflictCopyTitle(controller.link?.title ?? notice.title, taken: taken)
            let kept = Result(catching: { try controller.keepMineAsCopy(title: title, pdf: pdf, pdfName: pdfName) })
            let snapshot = Self.snapshot(controller, folderId: folder)
            Task { @MainActor in
                self.apply(snapshot)
                self.staleBusy = false
                switch kept {
                case .success:
                    AppModel.shared.refreshLibraryAfterCopy()
                    AppModel.shared.reloadFromCloud(folder)
                case .failure:
                    self.notice = "Couldn't save your copy. Try again."
                    self.noticeIsError = true
                }
            }
        }
    }

    /// "Load theirs": drop this tab's unsaved edits and show the newer save.
    func loadTheirs() {
        guard let notice = staleNotice, let controller = entries[notice.id]?.controller else { return }
        staleBusy = true
        let folder = notice.id
        SyncEngine.shared.queue.async {
            controller.loadTheirs()
            let snapshot = Self.snapshot(controller, folderId: folder)
            Task { @MainActor in
                self.apply(snapshot)
                self.staleBusy = false
                AppModel.shared.reloadFromCloud(folder)
            }
        }
    }

    func noteReloadedInPlace() {
        reloadsInPlace += 1
    }

    /// The tab is being replaced by the cloud's newer save: forget its link without uploading.
    var cloudStoreForReload: NotebookDirectory? { activeStore() }

    func saveToCloud() {
        guard let entry = activeEntry, entry.controller != nil else {
            notice = "Sign in to save to the cloud."
            noticeIsError = false
            return
        }
        mutate(folderId: entry.folderId) { $0.saveToCloud() }
    }

    func noteRenamed(notebookId: String, title: String) {
        guard entries[notebookId] != nil else { return }
        mutate(folderId: notebookId) { $0.updateTitle(title) }
    }

    /// Flushes one open tab without detaching it (used when visiting Library while keeping tabs open).
    func flush(notebookId: String) async {
        guard let entry = entries[notebookId], let controller = entry.controller else { return }
        await flushController(controller, folderId: notebookId)
    }

    /// Flushes and detaches one tab (closing or evicting it). Returns after the upload, or after
    /// 10 seconds if it is still going. With `session`, only that document's link is detached: a tab
    /// picked again while this ran (attached again) keeps syncing.
    func leave(notebookId: String, session: DocumentSession? = nil) async {
        guard let entry = entries[notebookId] else { return }
        if let session, entry.session !== session { return }
        entry.leaving = true
        if let controller = entry.controller {
            await flushController(controller, folderId: notebookId)
        }
        guard entries[notebookId] === entry, entry.leaving else { return }
        // The cover upload after a leave still needs to know whether this notebook was linked.
        leftLinks[notebookId] = (entry.linked, entry.lastThumbMs)
        entries.removeValue(forKey: notebookId)
        CloudClaims.release(notebookId)
        onTabUnsavedChange?(notebookId, false)
        if activeId == notebookId {
            activeId = nil
            publishActive()
        }
    }

    /// Flushes and detaches every open tab (used before sign-out or account switch).
    func leaveAll() async {
        let ids = Array(entries.keys)
        // In parallel: each flush has its own 10 s cap, so this waits at most about 10 s in all.
        await withTaskGroup(of: Void.self) { group in
            for id in ids {
                group.addTask { @MainActor in
                    await self.leave(notebookId: id)
                }
            }
        }
        activeId = nil
    }

    /// Drops a tab's cloud link without uploading (its notebook was deleted for good).
    func detach(notebookId: String, session: DocumentSession) {
        guard let entry = entries[notebookId], entry.session === session else { return }
        entries.removeValue(forKey: notebookId)
        CloudClaims.release(notebookId)
        onTabUnsavedChange?(notebookId, false)
        if activeId == notebookId {
            activeId = nil
            publishActive()
        }
    }

    func background(done: @escaping () -> Void = {}) {
        let activePairs: [(String, CloudSyncController)] = entries.compactMap { id, entry in
            guard let controller = entry.controller else { return nil }
            return (id, controller)
        }
        guard !activePairs.isEmpty else {
            done()
            return
        }
        SyncEngine.shared.queue.async {
            var snapshots: [Snapshot] = []
            for (folderId, controller) in activePairs {
                controller.background()
                snapshots.append(Self.snapshot(controller, folderId: folderId))
            }
            Task { @MainActor in
                for snap in snapshots {
                    self.apply(snap)
                }
                done()
            }
        }
    }

    func setOnline(_ online: Bool) {
        let changed = self.online != online
        self.online = online
        for folderId in entries.keys {
            mutate(folderId: folderId) { $0.setOnline(online) }
        }
        if online && changed { drainUnsent() }
    }

    /// Uploads notebooks that were edited offline and then killed, except ones currently open in tabs.
    func drainUnsent() {
        guard let owner = ownerId ?? (usingPreview ? PreviewLibrary.ownerId : nil),
              let store = activeStore() else { return }
        let directory = LocalStore.directory.pinned()
        let openIds = Set(entries.keys)
        let onlineNow = online
        SyncEngine.shared.queue.async {
            let metas = PendingSaveStore.loadUnsent(directory: directory)
            for meta in metas {
                if openIds.contains(meta.id) { continue }
                guard CloudClaims.claim(meta.id) else { continue }
                guard let cloudId = meta.cloudId, let version = meta.baseVersion, version >= 1,
                      let bytes = Self.storedXopp(id: meta.id, in: directory), !bytes.isEmpty else {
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
        if let entry = activeEntry {
            entry.notice = nil
            entry.noticeIsError = false
            entry.controller.map { made in
                SyncEngine.shared.queue.async { made.dismissNotice() }
            }
        }
    }

    func uploadCover(notebookId: String, reason: String) {
        let left = leftLinks.removeValue(forKey: notebookId)
        let isLinked = entries[notebookId]?.linked ?? left?.linked ?? false
        guard coverMayUpload(linked: isLinked) else { return }
        let owner = ownerId ?? (usingPreview ? PreviewLibrary.ownerId : nil)
        let store = activeStore()
        guard let owner, let store else { return }
        let nowMs = Date().timeIntervalSince1970 * 1000
        let last = entries[notebookId]?.lastThumbMs ?? left?.lastThumbMs
        let known = last != nil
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
            Task { @MainActor in
                self?.entries[notebookId]?.lastThumbMs = nowMs
            }
        }
    }

    private func flushController(_ controller: CloudSyncController, folderId: String) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let gate = LeaveGate()
            let finish = {
                guard gate.claim() else { return }
                continuation.resume()
            }
            SyncEngine.shared.queue.async {
                controller.leave()
                let snapshot = Self.snapshot(controller, folderId: folderId)
                Task { @MainActor in
                    self.apply(snapshot)
                    finish()
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                finish()
            }
        }
    }

    /// The notebook on disk as `.xopp`, whichever file holds it. On the sync queue.
    nonisolated private static func storedXopp(id: String, in directory: LocalDirectory) -> Data? {
        directory.writer.sync {
            // A file from a newer app is not converted back: `.xopp` would drop what is new in it.
            if directory.documentKind(id: id) == .kallio,
               let url = directory.fileURL(id: id, name: LocalNotebookName.kallio),
               case .readOnly = KallioManifestReader.manifest(at: url)?.compatibility() {
                return nil
            }
            do {
                return try KallioLibrary.xoppBytes(id: id, in: directory)
            } catch {
                NSLog("kallio-cloud-read-failed %@ %@", id, String(describing: error))
                return nil
            }
        }
    }

    private func activeStore() -> NotebookDirectory? {
        if suspended { return nil }
        if usingPreview { return previewStore }
        if ownerId != nil { return AccessStore.shared.directory }
        return nil
    }

    private func edited(notebookId: String, generation: Int) {
        guard let entry = entries[notebookId] else { return }
        guard generation != entry.seenGeneration else { return }
        entry.seenGeneration = generation
        mutate(folderId: notebookId) { controller in
            controller.noteEdit(generation: generation)
            if controller.link?.linked == true {
                Task { @MainActor in
                    self.markUnsentOnce(notebookId)
                }
            }
        }
    }

    private func markUnsentOnce(_ folder: String) {
        guard let entry = entries[folder], !entry.unsentMarked else { return }
        entry.unsentMarked = true
        let directory = LocalStore.directory.pinned()
        directory.writer.async {
            guard var meta = try? directory.readMeta(id: folder), meta.unsent != true else { return }
            meta.unsent = true
            try? directory.writeMeta(meta)
        }
    }

    private func landed(notebookId: String, bytes: Data, generation: Int) {
        guard let entry = entries[notebookId] else { return }
        let pages = entry.session?.document.pages.count ?? 1
        mutate(folderId: notebookId) { controller in
            controller.pageCount = pages
            controller.noteLanded(bytes: bytes, generation: generation)
        }
    }

    private func mutate(folderId: String, _ body: @escaping (CloudSyncController) -> Void) {
        guard let entry = entries[folderId], let controller = entry.controller else {
            if folderId == activeId { publishActive() }
            return
        }
        SyncEngine.shared.queue.async {
            body(controller)
            let snapshot = Self.snapshot(controller, folderId: folderId)
            Task { @MainActor in
                self.apply(snapshot)
            }
        }
    }

    private struct Snapshot {
        var folderId: String
        var token: ObjectIdentifier
        var phase: CloudPhase
        var unsaved: Bool
        var linked: Bool
        var notice: String?
        var noticeIsError: Bool
        var savedAtMs: Double?
        var queued: Bool
        var stale: Int?
        var title: String
    }

    /// Reads the controller on the sync queue (its only thread); touches nothing main-actor.
    nonisolated private static func snapshot(_ controller: CloudSyncController, folderId: String) -> Snapshot {
        Snapshot(
            folderId: folderId,
            token: ObjectIdentifier(controller),
            phase: controller.phase,
            unsaved: controller.unsaved,
            linked: controller.link?.linked == true,
            notice: controller.notice,
            noticeIsError: controller.noticeIsError,
            savedAtMs: controller.savedAtMs,
            queued: !controller.queue.isEmpty,
            stale: controller.stale,
            title: controller.link?.title ?? ""
        )
    }

    private func apply(_ snapshot: Snapshot) {
        guard let entry = entries[snapshot.folderId],
              let controller = entry.controller,
              ObjectIdentifier(controller) == snapshot.token else { return }
        let phaseChanged = entry.appliedPhase != snapshot.phase
        let unsavedChanged = entry.appliedUnsaved != snapshot.unsaved
        let finishedSave = !snapshot.queued && snapshot.phase == .saved && (entry.appliedPhase == .saving || entry.appliedUnsaved)
        entry.phase = snapshot.phase
        entry.unsaved = snapshot.unsaved
        entry.linked = snapshot.linked
        entry.savedAtMs = snapshot.savedAtMs
        entry.appliedPhase = snapshot.phase
        entry.appliedUnsaved = snapshot.unsaved
        entry.noticeIsError = snapshot.noticeIsError
        entry.stale = snapshot.stale
        entry.title = snapshot.title
        if let notice = snapshot.notice, !notice.isEmpty {
            entry.notice = notice
        } else if !snapshot.noticeIsError, snapshot.phase == .saved, snapshot.notice == nil {
            if entry.noticeIsError { entry.notice = nil }
        }
        onTabUnsavedChange?(snapshot.folderId, entry.linked && entry.unsaved)
        if activeId == snapshot.folderId {
            publishActive()
        }
        guard phaseChanged || unsavedChanged else { return }
        let folder = snapshot.folderId
        let directory = LocalStore.directory.pinned()
        if finishedSave {
            entry.unsentMarked = false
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

    private func publishFromEntry(_ entry: TabEntry) {
        entry.linked = entry.controller?.link?.linked == true
        entry.phase = entry.controller?.phase ?? .idle
        entry.unsaved = entry.controller?.unsaved ?? false
        entry.appliedPhase = entry.phase
        entry.appliedUnsaved = entry.unsaved
        if activeId == entry.folderId {
            publishActive()
        }
    }

    private func publishActive() {
        guard let entry = activeEntry else {
            if staleNotice != nil { staleNotice = nil }
            phase = .idle
            unsaved = false
            linked = false
            notice = nil
            noticeIsError = false
            refreshLabels(linked: false, phase: .idle, savedAt: nil, unsaved: false)
            return
        }
        phase = entry.phase
        unsaved = entry.unsaved
        linked = entry.linked
        let nextStale = entry.stale.map { StaleNotice(id: entry.folderId, version: $0, title: entry.title) }
        if staleNotice != nextStale { staleNotice = nextStale }
        // Each tab's own notice: switching tabs never carries another tab's error along.
        noticeIsError = entry.noticeIsError
        notice = (entry.notice?.isEmpty == false) ? entry.notice : nil
        refreshLabels(linked: entry.linked, phase: entry.phase, savedAt: entry.savedAtMs, unsaved: entry.unsaved)
    }

    private func refreshLabels(linked: Bool, phase: CloudPhase, savedAt: Double?, unsaved: Bool) {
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
        LaunchArgs.current.contains("-xwLibraryPreview")
    }
}
