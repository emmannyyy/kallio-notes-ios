import UIKit
import XoppCore
import XoppFind

/// One open notebook's handwriting index (spec §6, `FND-07` / `FND-08`). It starts when the
/// notebook opens, reads pages on a background queue, re-reads edited pages after a pause, and
/// keeps its sidecar in Caches. Main thread only. Nothing leaves the device.
final class FindInkSession {
    /// Why no new page may be started.
    enum Pause: Hashable {
        case pen
        case background
        /// The screenshot harness holds the progress still.
        case harness
    }

    /// Created off the main thread on first use: asking Vision for its languages takes a moment.
    static let recognizer = VisionInkRecognizer()

    static var location: FindIndexLocation {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return FindIndexLocation(caches: caches, uiTest: LocalStore.isUITest)
    }

    private static let preparing = DispatchQueue(label: "kallio.find.keys", qos: .utility)
    private static let live = NSHashTable<FindInkSession>.weakObjects()

    /// The notebook is being deleted: stop whoever is writing its index, then remove it.
    static func deleteIndex(notebookID: String, space: String) {
        // A failed import removes its folder from a background queue.
        guard Thread.isMainThread else {
            DispatchQueue.main.async { deleteIndex(notebookID: notebookID, space: space) }
            return
        }
        for session in live.allObjects where session.notebookID == notebookID && session.space == space {
            session.stop()
        }
        location.store(space: space, notebookID: notebookID).delete()
    }

    static func deleteSpace(_ space: String) {
        for session in live.allObjects where session.space == space {
            session.stop()
        }
        location.removeSpace(space)
    }

    /// Progress moved, or a page's words may have changed.
    var onChange: (() -> Void)?
    /// Pages with ink that have been read, and pages with ink.
    private(set) var done = 0
    private(set) var total = 0
    /// Opening the notebook to every page read, once.
    private(set) var indexedMilliseconds: Int?

    var isReading: Bool { done < total }

    /// The pages read here (not from the cache) and the seconds they took.
    var measured: (pages: Int, seconds: Double) { reader?.measured ?? (0, 0) }
    private var reader: MeasuredRecognizer?

    let notebookID: String?
    let space: String
    private let document: XoppDocument
    private let store: InkIndexStore?
    private var indexer: InkIndexer?
    private var visible: Int
    private var pauses: Set<Pause> = []
    /// The pages given to the indexer, in its order; the revisions last seen; and the revision
    /// each of the indexer's keys was worked out from.
    private var tracked: [Page] = []
    /// Which of `tracked` were loaded, so are in the indexer. A lazy page is not loaded for this.
    private var listed: [Bool] = []
    private var revisions: [Int] = []
    private var keyed: [Int] = []
    private var position: [ObjectIdentifier: Int] = [:]
    /// Keys already worked out, so re-listing the pages does not hash them again.
    private var cache: [ObjectIdentifier: (page: Page, revision: Int, key: String)] = [:]
    private var preparing = false
    private var stopped = false
    private let started = ProcessInfo.processInfo.systemUptime
    private var observers: [NSObjectProtocol] = []

    /// `notebookID` is `nil` for a canvas with no saved notebook: the index then stays in memory.
    init(document: XoppDocument, notebookID: String?, visible: Int) {
        self.document = document
        self.notebookID = notebookID
        self.visible = visible
        space = LocalStore.directory.spaceId
        store = notebookID.map { Self.location.store(space: LocalStore.directory.spaceId, notebookID: $0) }
        Self.live.add(self)
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.setPaused(.background, true)
                self?.indexer?.flush()
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.setPaused(.background, false)
            },
        ]
        if UIApplication.shared.applicationState == .background {
            pauses.insert(.background)
        }
        prepare()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        indexer?.cancel()
        indexer?.flush()
    }

    /// The notebook closed: drop queued pages and save what was read.
    func stop() {
        guard !stopped else { return }
        stopped = true
        onChange = nil
        indexer?.onProgress = nil
        indexer?.onPageReindexed = nil
        indexer?.cancel()
        indexer?.flush()
        indexer = nil
        Self.live.remove(self)
    }

    func setPaused(_ reason: Pause, _ on: Bool) {
        if on {
            pauses.insert(reason)
        } else {
            pauses.remove(reason)
        }
        if pauses.isEmpty {
            indexer?.resume()
        } else {
            indexer?.pause()
        }
    }

    func setVisible(_ page: Int) {
        guard page != visible else { return }
        visible = page
        indexer?.setVisible(page)
    }

    /// Cheap to call after any change: pages that moved are listed again, edited ones marked.
    func documentChanged() {
        guard !stopped, indexer != nil, !preparing else { return }
        let pages = document.pages
        guard pages.count == tracked.count, zip(pages, tracked).allSatisfy({ $0 === $1 }),
              !zip(pages, listed).contains(where: { $0.isLoaded && !$1 }) else {
            prepare()
            return
        }
        for (index, page) in pages.enumerated() where page.revision != revisions[index] {
            revisions[index] = page.revision
            indexer?.pageEdited(index: index)
        }
    }

    /// The content key a model page's handwriting is stored under.
    func key(of page: Page) -> String? {
        guard let index = position[ObjectIdentifier(page)] else { return nil }
        return indexer?.key(forPage: index)
    }

    /// What has been read of `pages`, one entry per distinct key: search it on any queue.
    func entries(for pages: [Page]) -> [(key: String, entry: InkPageEntry)] {
        var seen = Set<String>()
        return pages.compactMap { page in
            guard let key = key(of: page), seen.insert(key).inserted, let entry = indexer?.entry(for: key) else { return nil }
            return (key: key, entry: entry)
        }
    }

    // MARK: - Listing the pages

    /// Copy the ink here, hash it on a background queue, then hand the list to the indexer.
    private func prepare() {
        guard !stopped, !preparing else { return }
        preparing = true
        // Keys the indexer holds for pages that have not changed since it hashed them.
        for (index, page) in tracked.enumerated() where page.revision == keyed[index] {
            if let key = indexer?.key(forPage: index) {
                cache[ObjectIdentifier(page)] = (page, page.revision, key)
            }
        }
        let pages = document.pages
        let seen = pages.map(\.revision)
        let work: [(key: String?, ink: InkPageSnapshot?)] = pages.map { page in
            if let known = cache[ObjectIdentifier(page)], known.page === page, known.revision == page.revision {
                return (known.key, nil)
            }
            return (nil, page.isLoaded ? InkPageSnapshot(page: page) : nil)
        }
        let load = indexer == nil ? store : nil
        Self.preparing.async { [weak self] in
            let recognizer = Self.recognizer
            let stored = load?.load(engine: recognizer.engine, langs: recognizer.languages)
            let keys = work.map { item in item.key ?? item.ink.map { InkContentKey.key(for: $0) } }
            DispatchQueue.main.async {
                self?.install(pages, revisions: seen, keys: keys, stored: stored)
            }
        }
    }

    private func install(_ pages: [Page], revisions seen: [Int], keys: [String?], stored: InkIndex?) {
        guard !stopped else { return }
        preparing = false
        for (index, page) in pages.enumerated() {
            if let key = keys[index] { cache[ObjectIdentifier(page)] = (page, seen[index], key) }
        }
        let indexer = self.indexer ?? makeIndexer(stored)
        let now = document.pages
        // Edited or moved while hashing: do it again (only the changed pages are hashed).
        guard now.count == pages.count, zip(now, pages).allSatisfy({ $0 === $1 }), now.map(\.revision) == seen else {
            // The next pass has no sidecar to load: the indexer exists now.
            prepare()
            return
        }
        tracked = pages
        listed = keys.map { $0 != nil }
        revisions = seen
        keyed = seen
        position = [:]
        for (index, page) in pages.enumerated() { position[ObjectIdentifier(page)] = index }
        // Only the pages in use stay cached.
        cache = cache.filter { position[$0.key] != nil }
        let loaded = pages.enumerated().compactMap { index, page in
            keys[index].map { (index: index, key: $0, page: page) }
        }
        // With pages still to load, what was read of them before must stay in the sidecar.
        indexer.setPages(loaded, visible: visible, keepUnused: loaded.count < pages.count)
        onChange?()
    }

    private func makeIndexer(_ stored: InkIndex?) -> InkIndexer {
        let reader = MeasuredRecognizer(Self.recognizer)
        self.reader = reader
        let made = InkIndexer(recognizer: reader, store: store, preloaded: stored)
        if !pauses.isEmpty { made.pause() }
        made.onProgress = { [weak self] done, total in self?.progressed(done, total) }
        made.onPageReindexed = { [weak self] index in
            guard let self, self.tracked.indices.contains(index) else { return }
            self.keyed[index] = self.tracked[index].revision
            self.onChange?()
        }
        indexer = made
        return made
    }

    private func progressed(_ done: Int, _ total: Int) {
        self.done = done
        self.total = total
        if indexedMilliseconds == nil, total > 0, done == total {
            indexedMilliseconds = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
        }
        onChange?()
    }
}
