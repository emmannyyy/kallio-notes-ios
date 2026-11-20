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
    /// In-memory cloud used by `-xwLibraryPreview`. Tests never touch Supabase.
    let previewStore = InMemoryStore()
    private var controller: CloudSyncController?
    private var seenGeneration = -1
    private var ownerId: String?
    private var usingPreview = false
    private var lastThumbMs: Double?
    private var openId: String?

    private init() {
        SyncEngine.shared.start()
    }

    var tappable: Bool {
        !linked || unsaved
    }

    func prepare(ownerId: String?, preview: Bool) {
        self.ownerId = ownerId
        usingPreview = preview
    }

    func attach(_ session: DocumentSession) {
        openId = session.notebookId
        let meta = try? LocalStore.directory.readMeta(id: session.notebookId)
        let cloud = cloudDirectory(meta: meta)
        let owner = ownerId ?? (usingPreview ? PreviewLibrary.ownerId : nil)
        if let cloud, let owner, usingPreview || (meta?.baseVersion ?? 0) > 0 {
            let version = meta?.baseVersion ?? 1
            let made = makeController(store: cloud, ownerId: owner)
            controller = made
            SyncEngine.shared.queue.async {
                made.attachCloud(id: session.notebookId, version: version, title: session.title, pdfPath: nil)
            }
        } else if let cloud, let owner {
            let made = makeController(store: cloud, ownerId: owner)
            controller = made
            SyncEngine.shared.queue.async {
                made.attachLocal(id: session.notebookId, title: session.title)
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
            return
        }
        mutate { $0.saveToCloud() }
    }

    func leave() async {
        await mutateAndWait { $0.leave() }
        if let openId {
            uploadCover(notebookId: openId, reason: "leave")
        }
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
        self.online = online
        mutate { $0.setOnline(online) }
    }

    func dismissNotice() {
        notice = nil
        controller.map { made in
            SyncEngine.shared.queue.async { made.dismissNotice() }
        }
    }

    func uploadCover(notebookId: String, reason: String) {
        let owner = ownerId ?? (usingPreview ? PreviewLibrary.ownerId : nil)
        let store: NotebookDirectory? = usingPreview ? previewStore : AccessStore.shared.directory
        guard let owner, let store else { return }
        let nowMs = Date().timeIntervalSince1970 * 1000
        let known = lastThumbMs != nil
        let last = lastThumbMs
        let directory = LocalStore.directory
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

    private func edited(generation: Int) {
        guard generation != seenGeneration else { return }
        seenGeneration = generation
        mutate { $0.noteEdit(generation: generation) }
    }

    private func landed(bytes: Data, generation: Int) {
        let directory = LocalStore.directory
        mutate { controller in
            controller.noteLanded(bytes: bytes, generation: generation)
            PendingSaveStore.write(controller.queue, directory: directory)
        }
    }

    private func cloudDirectory(meta: LocalNotebookMeta?) -> NotebookDirectory? {
        if usingPreview { return previewStore }
        if meta?.baseVersion != nil || ownerId != nil {
            return AccessStore.shared.directory
        }
        return nil
    }

    private func makeController(store: CloudStore, ownerId: String) -> CloudSyncController {
        let queue = SyncEngine.shared.queue
        return CloudSyncController(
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

    private func mutateAndWait(_ body: @escaping (CloudSyncController) -> Void) async {
        guard let controller else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            SyncEngine.shared.queue.async {
                body(controller)
                let snapshot = Self.snapshot(controller)
                Task { @MainActor in
                    self.apply(snapshot)
                    continuation.resume()
                }
            }
        }
    }

    private struct Snapshot {
        var phase: CloudPhase
        var unsaved: Bool
        var linked: Bool
        var notice: String?
        var savedAtMs: Double?
        var notebookId: String?
        var queued: Bool
    }

    private static func snapshot(_ controller: CloudSyncController) -> Snapshot {
        Snapshot(
            phase: controller.phase,
            unsaved: controller.unsaved,
            linked: controller.link?.linked == true,
            notice: controller.notice,
            savedAtMs: controller.savedAtMs,
            notebookId: controller.link?.id,
            queued: !controller.queue.isEmpty
        )
    }

    private func apply(_ snapshot: Snapshot) {
        phase = snapshot.phase
        unsaved = snapshot.unsaved
        linked = snapshot.linked
        if let notice = snapshot.notice, !notice.isEmpty {
            self.notice = notice
        }
        refreshLabels(savedAt: snapshot.savedAtMs)
        guard let id = snapshot.notebookId else { return }
        if !snapshot.queued && snapshot.phase == .saved {
            PendingSaveStore.clear(ids: [id], directory: LocalStore.directory)
            LocalStore.directory.setExcludedFromBackup(id: id, excluded: true)
        } else if snapshot.unsaved {
            LocalStore.directory.setExcludedFromBackup(id: id, excluded: false)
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
        refreshLabels(savedAt: nil)
    }
}

enum PreviewLibrary {
    static let ownerId = "cccccccc-cccc-4ccc-8ccc-cccccccccccc"
    static var isOn: Bool {
        ProcessInfo.processInfo.arguments.contains("-xwLibraryPreview")
    }
}
