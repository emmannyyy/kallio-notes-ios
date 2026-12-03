import Foundation
import XoppCore

public enum CloudPhase: String, Equatable, Sendable {
    case idle
    case saving
    case saved
    case offline
}

public struct CloudLink: Equatable, Sendable {
    public var id: String
    public var version: Int
    public var title: String
    public var pdfPath: String?
    /// False until the user asks to save a local notebook, or the notebook was opened from the cloud.
    public var linked: Bool

    public init(id: String, version: Int, title: String, pdfPath: String?, linked: Bool) {
        self.id = id
        self.version = version
        self.title = title
        self.pdfPath = pdfPath
        self.linked = linked
    }
}

/// Chip copy. Visible label is the short form; `title` is the accessibility name.
public func cloudStatusText(
    linked: Bool,
    phase: CloudPhase,
    savedAt: Double?,
    now: Double,
    online: Bool,
    unsaved: Bool
) -> (title: String, label: String) {
    if !linked {
        return ("Not in cloud – Save to cloud", "Save to cloud")
    }
    if !online || phase == .offline {
        return ("Offline – will sync", "Offline")
    }
    if phase == .saving {
        return ("Saving…", "Saving…")
    }
    if unsaved {
        return ("Unsaved", "Unsaved")
    }
    if let savedAt {
        return ("Saved to cloud · \(savedAgo(then: savedAt, now: now))", "Saved")
    }
    return ("Saved to cloud", "Saved")
}

/// Cloud autosave for one open notebook. Uses the bytes already written to disk.
/// The edit generation is read before those bytes are taken, so an edit during the
/// capture leaves the notebook dirty. Cadence is `SaveCadence` (25 s / 2 min), not the 2 s local save.
/// `@unchecked Sendable`: not thread-safe. The app confines each controller to its one serial sync
/// queue (`SyncEngine.queue`); it is only *passed* between threads, never used from two at once.
public final class CloudSyncController: @unchecked Sendable {
    public private(set) var link: CloudLink?
    public private(set) var phase: CloudPhase = .idle
    public private(set) var unsaved = false
    public private(set) var notice: String?
    public private(set) var queue: [QueuedSave] = []
    public private(set) var savedAtMs: Double?
    public private(set) var online: Bool
    public var pageCount = 1
    public var pdf: Data?
    public var pdfName: String?
    /// Called on the sync queue when a save changes the cloud id or version.
    public var onLink: ((CloudLink) -> Void)?
    /// When set, each uploaded object is `v<version>-<8 hex>.xopp` instead of `<version>.xopp`.
    public var objectSuffix: (() -> String)?
    /// Test hook. Runs after the generation is read and before the landed bytes are taken.
    public var beforeCapture: (() -> Void)?
    public private(set) var noticeIsError = false
    /// SAV-06 (web Round 13a, "Changed on another device"): before an upload over the linked row,
    /// read its version. When another device saved a newer one, hold the upload (`stale`) instead of
    /// making a copy, until the app answers with `keepMineAsCopy` or `loadTheirs`. Off by default.
    public var holdOnStale = false
    /// The newer server version waiting for an answer.
    public private(set) var stale: Int?

    public enum RemoteCheck: Equatable, Sendable {
        /// Offline, not linked, or the version could not be read.
        case unknown
        case current
        /// Newer on the server and nothing unsaved here: reload it in place.
        case newerClean(Int)
        /// Newer on the server while this tab has unsaved edits: ask (now `stale`).
        case newerDirty(Int)
    }

    private let store: CloudStore
    private let ownerId: String
    private let now: () -> Double
    private let isoNow: () -> String
    private let newId: () -> String
    private let armTimer: ((@escaping () -> Void, Double) -> AnyObject)?
    private let disarmTimer: ((AnyObject) -> Void)?
    private var scheduler: AutosaveScheduler?
    private var editGeneration = 0
    private var dirty = false
    private var landed: (bytes: Data, generation: Int)?
    private var awaitingLand = false
    private var sequence = 0
    private var saving = false
    private var retryAttempt = 0
    private var retryToken: AnyObject?

    public init(
        store: CloudStore,
        ownerId: String,
        online: Bool = true,
        now: @escaping () -> Double = { Date().timeIntervalSince1970 * 1000 },
        isoNow: @escaping () -> String = { SyncClock.iso(Date()) },
        newId: @escaping () -> String = { UUID().uuidString.lowercased() },
        setTimer: ((@escaping () -> Void, Double) -> AnyObject)? = nil,
        clearTimer: ((AnyObject) -> Void)? = nil
    ) {
        self.store = store
        self.ownerId = ownerId
        self.online = online
        self.now = now
        self.isoNow = isoNow
        self.newId = newId
        self.armTimer = setTimer
        self.disarmTimer = clearTimer
        self.scheduler = AutosaveScheduler(
            idleMs: SaveCadence.cloudIdleMs,
            maxMs: SaveCadence.cloudMaxMs,
            save: { [weak self] in self?.performSave() },
            now: now,
            setTimer: setTimer,
            clearTimer: clearTimer
        )
    }

    /// Opened from the cloud. Later edits autosave.
    public func attachCloud(id: String, version: Int, title: String, pdfPath: String?) {
        link = CloudLink(id: id, version: version, title: title, pdfPath: pdfPath, linked: true)
        dirty = false
        unsaved = false
        awaitingLand = false
        scheduler?.cancel()
        phase = online ? .saved : .offline
        if savedAtMs == nil { savedAtMs = now() }
    }

    /// On this iPad only. Edits do not upload until `saveToCloud`.
    public func attachLocal(id: String, title: String) {
        link = CloudLink(id: id, version: 0, title: title, pdfPath: nil, linked: false)
        dirty = false
        unsaved = false
        awaitingLand = false
        scheduler?.cancel()
        phase = .idle
        savedAtMs = nil
    }

    public func noteEdit(generation: Int) {
        editGeneration = generation
        guard link?.linked == true else { return }
        dirty = true
        unsaved = true
        scheduler?.poke()
    }

    /// The bytes just written to disk, and the generation they belong to.
    public func noteLanded(bytes: Data, generation: Int) {
        guard !bytes.isEmpty else { return }
        landed = (bytes, generation)
        if awaitingLand {
            awaitingLand = false
            performSave()
        }
    }

    public func setOnline(_ online: Bool) {
        self.online = online
        if online {
            if dirty || !queue.isEmpty {
                scheduler?.cancel()
                performSave()
            } else if phase == .offline {
                phase = .saved
            }
        } else if dirty || !queue.isEmpty || link?.linked == true {
            if dirty || !queue.isEmpty {
                phase = .offline
            }
        }
    }

    /// App background. Saves at once when a cloud save is waiting.
    public func background() {
        flushNow()
    }

    /// Leaving the editor. Returns after the pending upload has been attempted.
    public func leave() {
        flushNow()
    }

    /// The chip's "Save to cloud", or Save now on a notebook that is already linked.
    public func saveToCloud() {
        guard var link else { return }
        if !link.linked {
            link.linked = true
            link.version = 0
            self.link = link
        }
        dirty = true
        unsaved = true
        scheduler?.cancel()
        performSave()
    }

    public func dismissNotice() {
        notice = nil
        noticeIsError = false
    }

    /// Keeps the cloud link and any queued save aligned after a Library rename while open.
    public func updateTitle(_ title: String) {
        if var current = link {
            current.title = title
            link = current
        }
        for index in queue.indices {
            queue[index].title = title
        }
    }

    private func scheduleRetry() {
        guard let armTimer else { return }
        cancelRetry()
        let delay = backoffDelay(attempt: retryAttempt)
        retryAttempt += 1
        retryToken = armTimer({ [weak self] in
            self?.retryToken = nil
            self?.performSave()
        }, delay)
    }

    private func cancelRetry() {
        if let retryToken, let disarmTimer {
            disarmTimer(retryToken)
        }
        retryToken = nil
    }

    private func flushNow() {
        if scheduler?.pending() == true {
            scheduler?.flush()
        } else if dirty || !queue.isEmpty {
            performSave()
        }
    }

    private func performSave() {
        if saving { return }
        saving = true
        defer { saving = false }
        var spins = 0
        while spins < 8 {
            spins += 1
            captureIfDirty()
            if !online {
                if dirty || !queue.isEmpty { phase = .offline }
                return
            }
            if queue.isEmpty {
                return
            }
            if holdOnStale, heldForNewerVersion() {
                return
            }
            phase = .saving
            let result = runQueuedSaves(
                store: store,
                queue: queue,
                ownerId: ownerId,
                newId: newId,
                onLine: true,
                objectSuffix: objectSuffix
            )
            queue = result.queue
            apply(result)
            if result.offline {
                phase = .offline
                return
            }
            if let error = result.error {
                notice = error
                noticeIsError = true
                phase = .idle
                scheduleRetry()
                return
            }
            cancelRetry()
            retryAttempt = 0
            if !dirty && queue.isEmpty {
                let conflict = result.outcomes.contains { $0.status == .conflictCopy }
                if conflict {
                    phase = .idle
                    unsaved = false
                    savedAtMs = now()
                } else if !result.outcomes.isEmpty {
                    phase = .saved
                    savedAtMs = now()
                    unsaved = false
                    if noticeIsError {
                        notice = nil
                        noticeIsError = false
                    }
                }
                return
            }
            if awaitingLand { return }
        }
    }

    /// The server version of the linked row, nil when it cannot be read.
    private func serverVersion() -> Int? {
        guard let link, link.linked, link.version >= 1 else { return nil }
        return ((try? store.getNotebook(id: link.id)) ?? nil)?.version
    }

    /// True (and `stale` set) when the upload must wait for the user's answer.
    private func heldForNewerVersion() -> Bool {
        if stale != nil {
            phase = .idle
            return true
        }
        guard let link, let server = serverVersion(), server > link.version else { return false }
        stale = server
        phase = .idle
        return true
    }

    /// The stale-tab check (scene active, every minute, before a save): the row's version only.
    public func checkRemote() -> RemoteCheck {
        if let stale { return .newerDirty(stale) }
        guard online, let link, let server = serverVersion() else { return .unknown }
        guard server > link.version else { return .current }
        if dirty || unsaved || !queue.isEmpty || awaitingLand {
            stale = server
            phase = .idle
            return .newerDirty(server)
        }
        return .newerClean(server)
    }

    /// "Keep mine as a copy": the bytes that would have been uploaded become a new notebook
    /// (`title`, its own PDF upload). The original row is never written. Then the tab may load theirs.
    public func keepMineAsCopy(title: String, pdf: Data?, pdfName: String?) throws -> NotebookMeta {
        captureIfDirty()
        guard let bytes = queue.last?.xopp ?? landed?.bytes, !bytes.isEmpty else {
            throw CloudFailure(message: "Nothing to keep.")
        }
        let outcome = try saveCloudNotebook(
            store: store,
            request: SaveRequest(
                notebookId: nil,
                baseVersion: 0,
                title: title,
                pageCount: pageCount,
                xopp: bytes,
                pdf: pdf,
                pdfName: pdfName,
                ownerId: ownerId,
                now: isoNow()
            ),
            newId: newId,
            objectSuffix: objectSuffix?()
        )
        dropLocalEdits()
        notice = conflictMessage(title)
        noticeIsError = false
        return outcome.notebook
    }

    /// "Load theirs": forget this tab's unsent edits to the row; the app reloads the newer save.
    public func loadTheirs() {
        dropLocalEdits()
    }

    private func dropLocalEdits() {
        scheduler?.cancel()
        cancelRetry()
        queue = []
        dirty = false
        unsaved = false
        awaitingLand = false
        stale = nil
        phase = online ? .saved : .offline
    }

    private func captureIfDirty() {
        guard dirty, let link, link.linked else { return }
        let started = editGeneration
        beforeCapture?()
        guard let landed else {
            awaitingLand = true
            return
        }
        let matchesStart = landed.generation == started
        let matchesNow = landed.generation == editGeneration
        guard matchesStart || matchesNow else {
            awaitingLand = true
            return
        }
        sequence += 1
        let item = buildCloudSave(
            xopp: landed.bytes,
            generation: landed.generation,
            sequence: sequence,
            pageCount: pageCount,
            pdf: pdf,
            pdfName: pdfName,
            target: CloudSaveTarget(
                notebookId: link.id,
                baseVersion: link.version,
                title: link.title,
                folderId: nil
            ),
            now: isoNow()
        )
        queue = enqueueSave(queue, item)
        if editGeneration == started && landed.generation == started {
            dirty = false
            awaitingLand = false
        } else {
            dirty = true
            unsaved = true
            awaitingLand = landed.generation != editGeneration
        }
    }

    private func apply(_ result: DrainResult) {
        for outcome in result.outcomes {
            guard let current = link else { continue }
            let relevant = outcome.notebook.id == current.id || outcome.previousId == current.id
            guard relevant else { continue }
            let next = CloudLink(
                id: outcome.notebook.id,
                version: outcome.notebook.version,
                title: outcome.notebook.title,
                pdfPath: outcome.notebook.pdfPath,
                linked: true
            )
            let changed = link != next
            link = next
            if next.pdfPath != nil { pdf = nil }
            if outcome.status == .conflictCopy {
                notice = outcome.message
                noticeIsError = false
            }
            if changed { onLink?(next) }
        }
    }
}

/// Writes the cloud id and version onto the notebook's `meta.json` fields.
public func applyCloudLink(_ meta: inout LocalNotebookMeta, _ link: CloudLink) {
    meta.cloudId = link.id
    meta.baseVersion = link.version
    meta.unsent = false
    meta.cloudPdfPath = link.pdfPath
}

/// A local notebook is not uploaded, including its cover, until the user saves it to the cloud.
public func coverMayUpload(linked: Bool) -> Bool {
    linked
}

/// Local-only notebooks and ones with unsent edits stay on this iPad when the cache is trimmed.
public func isEvictableCacheNotebook(cloudId: String?, unsent: Bool?) -> Bool {
    cloudId != nil && unsent != true
}

public enum SyncClock {
    public static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

public struct DownloadCacheEntry: Equatable, Sendable {
    public var id: String
    public var bytes: Int
    public var openedAt: Double

    public init(id: String, bytes: Int, openedAt: Double) {
        self.id = id
        self.bytes = bytes
        self.openedAt = openedAt
    }
}

/// Opened notebooks kept on this iPad. Oldest first, until the remainder fits.
public let downloadCacheByteCap = 2 * 1024 * 1024 * 1024

public func idsToEvict(
    _ entries: [DownloadCacheEntry],
    cap: Int = downloadCacheByteCap,
    protecting: String? = nil
) -> [String] {
    var total = entries.reduce(0) { $0 + max(0, $1.bytes) }
    if total <= cap { return [] }
    let ordered = entries
        .filter { $0.id != protecting }
        .sorted { lhs, rhs in
            if lhs.openedAt != rhs.openedAt { return lhs.openedAt < rhs.openedAt }
            return lhs.id < rhs.id
        }
    var drop: [String] = []
    for entry in ordered {
        if total <= cap { break }
        drop.append(entry.id)
        total -= max(0, entry.bytes)
    }
    return drop
}

/// `xournal://notebook/<uuid>`, or `https://xournal.studyszn.com/?notebook=<uuid>`.
/// Auth callbacks and other URLs are nil.
public func notebookDeepLink(_ url: URL) -> String? {
    let scheme = url.scheme?.lowercased()
    if scheme == "xournal" {
        guard url.host?.lowercased() == "notebook" else { return nil }
        return notebookId(url.path)
    }
    if scheme == "https" {
        guard url.host?.lowercased() == "xournal.studyszn.com" else { return nil }
        let path = url.path
        guard path.isEmpty || path == "/" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let raw = items.first(where: { $0.name == "notebook" })?.value else { return nil }
        return notebookId(raw)
    }
    return nil
}

private func notebookId(_ raw: String) -> String? {
    let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard UUID(uuidString: trimmed) != nil else { return nil }
    let id = trimmed.lowercased()
    guard LocalLayout.isSafeId(id) else { return nil }
    return id
}

public struct PendingSaveRecord: Codable, Equatable, Sendable {
    public var localKey: String
    public var notebookId: String?
    public var baseVersion: Int
    public var title: String
    public var pageCount: Int
    public var xopp: Data
    public var pdf: Data?
    public var pdfName: String?
    public var enqueuedAt: String
    public var folderId: String?
    public var generation: Int
    public var sequence: Int

    public init(
        localKey: String,
        notebookId: String?,
        baseVersion: Int,
        title: String,
        pageCount: Int,
        xopp: Data,
        pdf: Data?,
        pdfName: String?,
        enqueuedAt: String,
        folderId: String?,
        generation: Int,
        sequence: Int
    ) {
        self.localKey = localKey
        self.notebookId = notebookId
        self.baseVersion = baseVersion
        self.title = title
        self.pageCount = pageCount
        self.xopp = xopp
        self.pdf = pdf
        self.pdfName = pdfName
        self.enqueuedAt = enqueuedAt
        self.folderId = folderId
        self.generation = generation
        self.sequence = sequence
    }
}

public func pendingRecord(from item: QueuedSave) -> PendingSaveRecord {
    PendingSaveRecord(
        localKey: item.localKey,
        notebookId: item.notebookId,
        baseVersion: item.baseVersion,
        title: item.title,
        pageCount: item.pageCount,
        xopp: item.xopp,
        pdf: item.pdf,
        pdfName: item.pdfName,
        enqueuedAt: item.enqueuedAt,
        folderId: item.folderId,
        generation: item.generation,
        sequence: item.sequence
    )
}

/// Writes the title into the model and the `<title>` node the file actually stores.
public func replaceDocumentTitle(_ document: XoppDocument, title: String) {
    document.title = title
    if let node = document.xml.root.children.compactMap(\.element).first(where: { $0.name == "title" }) {
        node.children = [.text(XmlText(title))]
    } else {
        let node = XmlElement(name: "title", children: [.text(XmlText(title))])
        document.xml.root.children.insert(.element(node), at: 0)
    }
}

public func queuedSave(from record: PendingSaveRecord) -> QueuedSave {
    QueuedSave(
        localKey: record.localKey,
        notebookId: record.notebookId,
        baseVersion: record.baseVersion,
        title: record.title,
        pageCount: record.pageCount,
        xopp: record.xopp,
        pdf: record.pdf,
        pdfName: record.pdfName,
        enqueuedAt: record.enqueuedAt,
        folderId: record.folderId,
        generation: record.generation,
        sequence: record.sequence
    )
}
