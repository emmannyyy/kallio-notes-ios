import Foundation
import XoppCore

/// Delayed work and a clock, so tests can drive the debounce and the save throttle.
public protocol InkScheduler: AnyObject {
    /// Seconds, monotonic.
    var now: TimeInterval { get }
    /// Runs `work` on the main queue after `delay`. Call the result to cancel it.
    func schedule(after delay: TimeInterval, _ work: @escaping () -> Void) -> () -> Void
}

public final class InkMainScheduler: InkScheduler {
    public init() {}

    public var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    public func schedule(after delay: TimeInterval, _ work: @escaping () -> Void) -> () -> Void {
        let item = DispatchWorkItem(block: work)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return { item.cancel() }
    }
}

/// Builds the handwriting index in the background (spec §6.2–6.3): one page at a time on a
/// serial `.utility` queue, nearest the visible page first.
///
/// Main thread only: call every method there. The live `Page` is read there and copied;
/// rendering and recognition happen on the worker. Callbacks arrive on the main queue.
/// After pages are inserted, deleted or moved, call `setPages` again.
public final class InkIndexer {
    /// `(done, total)` over the pages that have ink.
    public var onProgress: ((Int, Int) -> Void)?

    public private(set) var isPaused = false

    private struct Job {
        let key: String
        let snapshot: InkPageSnapshot
    }

    private struct PageState {
        var page: Page
        var key: String
        var hasInk: Bool
    }

    private let recognizer: InkRecognizer
    private let store: InkIndexStore?
    private let scheduler: InkScheduler
    private let debounce: TimeInterval
    private let saveInterval: TimeInterval
    private let worker = DispatchQueue(label: "kallio.find.ink-index", qos: .utility)
    private let writer = DispatchQueue(label: "kallio.find.ink-save", qos: .utility)

    private var index: InkIndex
    private var pages: [Int: PageState] = [:]
    private var pending: [Int: Job] = [:]
    /// Pages the recogniser threw on. Not retried until `setPages` or an edit.
    private var failed: Set<String> = []
    private var inFlight: String?
    /// Bumped by `cancel`, so a page still being read then is dropped.
    private var epoch = 0
    private var visible = 0
    private var debounces: [Int: () -> Void] = [:]
    private var cancelSave: (() -> Void)?
    private var lastSave: TimeInterval?
    private var dirty = false
    private var lastProgress: (Int, Int)?

    /// Loads the stored index, if it was built by the same engine and languages.
    public init(
        recognizer: InkRecognizer,
        store: InkIndexStore?,
        scheduler: InkScheduler = InkMainScheduler(),
        debounce: TimeInterval = 1.5,
        saveInterval: TimeInterval = 5
    ) {
        self.recognizer = recognizer
        self.store = store
        self.scheduler = scheduler
        self.debounce = debounce
        self.saveInterval = saveInterval
        index = store?.load(engine: recognizer.engine, langs: recognizer.languages)
            ?? InkIndex(engine: recognizer.engine, langs: recognizer.languages)
    }

    public func entry(for key: String) -> InkPageEntry? {
        index.pages[key]
    }

    /// The current content key of a page given to `setPages`, kept up to date by `pageEdited`.
    public func key(forPage pageIndex: Int) -> String? {
        pages[pageIndex]?.key
    }

    /// Replaces the page list and queues every page whose key has no entry. `visible` is the
    /// index of the page on screen.
    public func setPages(_ list: [(index: Int, key: String, page: Page)], visible: Int) {
        cancelDebounces()
        pages = [:]
        pending = [:]
        failed = []
        lastProgress = nil
        self.visible = visible
        for item in list {
            let snapshot = InkPageSnapshot(page: item.page)
            pages[item.index] = PageState(page: item.page, key: item.key, hasInk: !snapshot.isEmpty)
            if !snapshot.isEmpty, index.pages[item.key] == nil {
                pending[item.index] = Job(key: item.key, snapshot: snapshot)
            }
        }
        index.touch(pages.values.map(\.key))
        reportProgress()
        pump()
    }

    /// Call after every change to a page's content. Once the page has been quiet for the
    /// debounce time, it is read again if its key changed.
    public func pageEdited(index pageIndex: Int) {
        guard pages[pageIndex] != nil else { return }
        debounces[pageIndex]?()
        debounces[pageIndex] = scheduler.schedule(after: debounce) { [weak self] in
            self?.reindex(pageIndex)
        }
    }

    /// No new page is started while paused (pen down, app in the background). A page already
    /// being read finishes.
    public func pause() {
        isPaused = true
    }

    public func resume() {
        isPaused = false
        pump()
    }

    /// Forgets all queued work. What was read so far stays; `flush` still saves it.
    public func cancel() {
        cancelDebounces()
        pending = [:]
        inFlight = nil
        epoch += 1
    }

    /// Saves now (notebook closed, app to the background). Returns when the file is written.
    public func flush() {
        cancelSave?()
        cancelSave = nil
        if dirty {
            save()
        }
        writer.sync {}
    }

    private func cancelDebounces() {
        for cancel in debounces.values { cancel() }
        debounces = [:]
    }

    private func reindex(_ pageIndex: Int) {
        debounces[pageIndex] = nil
        guard var state = pages[pageIndex] else { return }
        let snapshot = InkPageSnapshot(page: state.page)
        let key = InkContentKey.key(for: snapshot)
        guard key != state.key else { return }
        state.key = key
        state.hasInk = !snapshot.isEmpty
        pages[pageIndex] = state
        failed.remove(key)
        if state.hasInk, index.pages[key] == nil {
            pending[pageIndex] = Job(key: key, snapshot: snapshot)
        } else {
            pending[pageIndex] = nil
            index.touch([key])
        }
        reportProgress()
        pump()
    }

    private func pump() {
        guard !isPaused, inFlight == nil, let job = nextJob() else { return }
        inFlight = job.key
        let epoch = epoch
        let recognizer = recognizer
        worker.async { [weak self] in
            let result: Result<[InkLine], Error> = autoreleasepool {
                Result {
                    guard let raster = InkPageRaster.render(job.snapshot) else { return [] }
                    return try recognizer.recognize(raster)
                }
            }
            DispatchQueue.main.async {
                self?.finish(job.key, result: result, epoch: epoch)
            }
        }
    }

    /// Nearest to the visible page first. Skips pages already read (duplicated pages).
    private func nextJob() -> Job? {
        while let nearest = pending.keys.min(by: { (abs($0 - visible), $0) < (abs($1 - visible), $1) }) {
            guard let job = pending.removeValue(forKey: nearest) else { continue }
            if index.pages[job.key] == nil, !failed.contains(job.key) { return job }
        }
        return nil
    }

    private func finish(_ key: String, result: Result<[InkLine], Error>, epoch: Int) {
        guard epoch == self.epoch else { return }
        inFlight = nil
        switch result {
        case .success(let lines):
            index.insert(lines, for: key)
            dirty = true
            scheduleSave()
        case .failure:
            failed.insert(key)
        }
        reportProgress()
        pump()
    }

    private func reportProgress() {
        let withInk = pages.values.filter(\.hasInk)
        let done = withInk.filter { index.pages[$0.key] != nil || failed.contains($0.key) }.count
        let progress = (done, withInk.count)
        if let lastProgress, lastProgress == progress { return }
        lastProgress = progress
        onProgress?(progress.0, progress.1)
    }

    /// At most one write per `saveInterval`, with a trailing write for the last pages.
    private func scheduleSave() {
        guard store != nil, cancelSave == nil else { return }
        let wait = lastSave.map { $0 + saveInterval - scheduler.now } ?? 0
        if wait <= 0 {
            save()
        } else {
            cancelSave = scheduler.schedule(after: wait) { [weak self] in
                guard let self else { return }
                self.cancelSave = nil
                if self.dirty { self.save() }
            }
        }
    }

    private func save() {
        guard let store else { return }
        // Before `setPages`, nothing is known to be unused.
        if !pages.isEmpty {
            index.prune(keeping: Set(pages.values.map(\.key)))
        }
        let copy = index
        dirty = false
        lastSave = scheduler.now
        writer.async {
            // A cache: if the write fails, the pages are read again next time.
            try? store.save(copy)
        }
    }
}
