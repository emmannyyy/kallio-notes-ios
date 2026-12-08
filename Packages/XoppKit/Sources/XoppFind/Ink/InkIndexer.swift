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
    public var onProgress: ((Int, Int) -> Void)? {
        get { queue.onProgress }
        set { queue.onProgress = newValue }
    }

    public var isPaused: Bool { queue.isPaused }

    /// A debounced edit gave a page a new key (read already, or about to be).
    public var onPageReindexed: ((Int) -> Void)?

    private let recognizer: InkRecognizer
    private let scheduler: InkScheduler
    private let debounce: TimeInterval
    private let queue: InkWorkQueue
    private var pages: [Int: Page] = [:]
    private var debounces: [Int: () -> Void] = [:]

    /// Loads the stored index, if it was built by the same engine and languages. `preloaded` is
    /// that index already read from `store` on another queue, so the caller's thread is not held.
    public init(
        recognizer: InkRecognizer,
        store: InkIndexStore?,
        preloaded: InkIndex? = nil,
        scheduler: InkScheduler = InkMainScheduler(),
        debounce: TimeInterval = 1.5,
        saveInterval: TimeInterval = 5
    ) {
        self.recognizer = recognizer
        self.scheduler = scheduler
        self.debounce = debounce
        let usable = preloaded.flatMap { $0.matches(engine: recognizer.engine, langs: recognizer.languages) ? $0 : nil }
        queue = InkWorkQueue(
            index: usable
                ?? store?.load(engine: recognizer.engine, langs: recognizer.languages)
                ?? InkIndex(engine: recognizer.engine, langs: recognizer.languages),
            store: store,
            saving: .pruneUnused,
            scheduler: scheduler,
            saveInterval: saveInterval
        )
    }

    public func entry(for key: String) -> InkPageEntry? {
        queue.index.pages[key]
    }

    /// The current content key of a page given to `setPages`, kept up to date by `pageEdited`.
    public func key(forPage pageIndex: Int) -> String? {
        queue.key(at: pageIndex)
    }

    /// Replaces the page list and queues every page whose key has no entry. `visible` is the
    /// index of the page on screen. `keepUnused` is for a list that is not the whole notebook:
    /// entries no listed page uses are then kept in the sidecar.
    public func setPages(_ list: [(index: Int, key: String, page: Page)], visible: Int, keepUnused: Bool = false) {
        cancelDebounces()
        pages = [:]
        queue.reset()
        queue.keepUnused = keepUnused
        queue.visible = visible
        for item in list {
            pages[item.index] = item.page
            queue.track(item.index, key: item.key, read: read(InkPageSnapshot(page: item.page)))
        }
        queue.start()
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

    /// The page on screen changed: read near there next.
    public func setVisible(_ pageIndex: Int) {
        queue.visible = pageIndex
    }

    /// No new page is started while paused (pen down, app in the background). A page already
    /// being read finishes.
    public func pause() {
        queue.pause()
    }

    public func resume() {
        queue.resume()
    }

    /// Forgets all queued work. What was read so far stays; `flush` still saves it.
    public func cancel() {
        cancelDebounces()
        queue.cancel()
    }

    /// Saves now (notebook closed, app to the background). Returns when the file is written.
    public func flush() {
        queue.flush()
    }

    private func cancelDebounces() {
        for cancel in debounces.values { cancel() }
        debounces = [:]
    }

    private func reindex(_ pageIndex: Int) {
        debounces[pageIndex] = nil
        guard let page = pages[pageIndex] else { return }
        let snapshot = InkPageSnapshot(page: page)
        let key = InkContentKey.key(for: snapshot)
        guard key != queue.key(at: pageIndex) else { return }
        queue.update(pageIndex, key: key, read: read(snapshot))
        onPageReindexed?(pageIndex)
    }

    /// `nil` for a page with no ink.
    private func read(_ snapshot: InkPageSnapshot) -> InkWorkQueue.Read? {
        guard !snapshot.isEmpty else { return nil }
        let recognizer = recognizer
        return {
            guard let raster = InkPageRaster.render(snapshot) else { return [] }
            return try recognizer.recognize(raster)
        }
    }
}
