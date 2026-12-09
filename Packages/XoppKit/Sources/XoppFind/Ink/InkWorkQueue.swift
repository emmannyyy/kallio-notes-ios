import Foundation

/// What the handwriting and scan indexers share: one page at a time on a serial `.utility` queue,
/// nearest the visible page first, pause and cancel, progress, and a throttled sidecar write.
///
/// The queue is one for all indexers (spec §6.2), so only one page is ever being rendered and
/// recognised; indexers running together take turns.
///
/// Main thread only, apart from the `Read` closures, which run on `worker`.
final class InkWorkQueue {
    /// Renders and recognises one page. Runs on `worker`.
    typealias Read = () throws -> [InkLine]

    enum Saving {
        /// One notebook's file: entries no tracked page uses are dropped (`InkIndex.prune`).
        case pruneUnused
        /// A file several notebooks share: nothing is dropped, and entries another of them has
        /// written since are kept.
        case mergeShared
    }

    private struct Tracked {
        var key: String
        /// Has something to read, so it counts towards the progress.
        var counted: Bool
    }

    private struct Job {
        let key: String
        let read: Read
    }

    /// One queue for every file written, so two writers of a shared file take turns.
    private static let writer = DispatchQueue(label: "kallio.find.index-save", qos: .utility)

    static let worker = DispatchQueue(label: "kallio.find.index", qos: .utility)
    var onProgress: ((Int, Int) -> Void)?
    private(set) var isPaused = false
    private(set) var index: InkIndex
    /// Position of the page on screen.
    var visible = 0
    /// The tracked pages are only part of the notebook: drop nothing.
    var keepUnused = false

    private let store: InkIndexStore?
    private let scheduler: InkScheduler
    private let saveInterval: TimeInterval
    private let saving: Saving
    private var tracked: [Int: Tracked] = [:]
    private var pending: [Int: Job] = [:]
    /// Pages whose read threw. Not retried until `reset` or `update`.
    private var failed: Set<String> = []
    private var inFlight: String?
    /// Bumped by `cancel`, so a page still being read then is dropped.
    private var epoch = 0
    private var cancelSave: (() -> Void)?
    private var lastSave: TimeInterval?
    private var dirty = false
    private var lastProgress: (Int, Int)?

    init(index: InkIndex, store: InkIndexStore?, saving: Saving, scheduler: InkScheduler, saveInterval: TimeInterval) {
        self.index = index
        self.store = store
        self.saving = saving
        self.scheduler = scheduler
        self.saveInterval = saveInterval
    }

    func key(at position: Int) -> String? {
        tracked[position]?.key
    }

    /// Adds entries read from the sidecar. What was read in this session wins.
    func adopt(_ stored: InkIndex) {
        guard stored.matches(engine: index.engine, langs: index.langs) else { return }
        index.pages.merge(stored.pages) { mine, _ in mine }
        index.clock = max(index.clock, stored.clock)
    }

    /// Forgets the page list and what was queued from it.
    func reset() {
        tracked = [:]
        pending = [:]
        failed = []
        lastProgress = nil
    }

    /// `read` is `nil` when the page has nothing to read.
    func track(_ position: Int, key: String, read: Read?) {
        tracked[position] = Tracked(key: key, counted: read != nil)
        if let read, index.pages[key] == nil {
            pending[position] = Job(key: key, read: read)
        } else {
            pending[position] = nil
        }
    }

    /// Call after tracking the page list.
    func start() {
        index.touch(tracked.values.map(\.key))
        reportProgress()
        pump()
    }

    /// One page changed.
    func update(_ position: Int, key: String, read: Read?) {
        failed.remove(key)
        track(position, key: key, read: read)
        index.touch([key])
        reportProgress()
        pump()
    }

    func pause() {
        isPaused = true
    }

    func resume() {
        isPaused = false
        pump()
    }

    func cancel() {
        pending = [:]
        inFlight = nil
        epoch += 1
    }

    /// Saves now. Returns when the file is written.
    func flush() {
        cancelSave?()
        cancelSave = nil
        if dirty {
            save()
        }
        Self.writer.sync {}
    }

    private func pump() {
        guard !isPaused, inFlight == nil, let job = nextJob() else { return }
        inFlight = job.key
        let epoch = epoch
        Self.worker.async { [weak self] in
            let result: Result<[InkLine], Error> = autoreleasepool {
                Result { try job.read() }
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
        let counted = tracked.values.filter(\.counted)
        let done = counted.filter { index.pages[$0.key] != nil || failed.contains($0.key) }.count
        let progress = (done, counted.count)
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
        // Before there is a page list, nothing is known to be unused.
        if saving == .pruneUnused, !keepUnused, !tracked.isEmpty {
            index.prune(keeping: Set(tracked.values.map(\.key)))
        }
        let copy = index
        let saving = saving
        dirty = false
        lastSave = scheduler.now
        Self.writer.async {
            var out = copy
            if saving == .mergeShared {
                let disk = store.load(engine: copy.engine, langs: copy.langs)
                out.pages.merge(disk.pages) { mine, _ in mine }
                out.clock = max(out.clock, disk.clock)
            }
            // A cache: if the write fails, the pages are read again next time.
            try? store.save(out)
        }
    }
}
