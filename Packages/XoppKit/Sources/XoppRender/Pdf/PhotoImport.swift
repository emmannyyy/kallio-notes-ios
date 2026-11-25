import Foundation

/// Limits and wording for "From photos". The web has no cap (`docs/NOTEBOOK_FLOWS.md`), so the
/// iPad caps one notebook at 50 photos to keep the build inside an iPad's memory.
public enum PhotoImportLimits {
    public static let maxPhotos = 50

    /// Shown when more photos arrive than one notebook takes (a camera scan, or a picker that
    /// ignored the limit). Nothing is created.
    public static func tooManyMessage(count: Int) -> String {
        "You chose \(count) photos. A notebook can take up to \(maxPhotos) photos at a time. Choose fewer, then add the rest as a second notebook."
    }

    /// Short line for the From photos card.
    public static let hint = "Up to \(maxPhotos) photos."

    /// Progress while each photo is fetched (iCloud photos download here).
    public static func addingText(index: Int, count: Int) -> String {
        count == 1 ? "Adding your photo…" : "Adding photo \(index) of \(count)…"
    }

    public static func isTooMany(_ count: Int) -> Bool {
        count > maxPhotos
    }
}

/// One photo import at a time. A second From photos while one is still downloading is refused.
public final class PhotoImportGate: @unchecked Sendable {
    private let lock = NSLock()
    private var busy = false

    public init() {}

    public var isBusy: Bool {
        lock.lock()
        defer { lock.unlock() }
        return busy
    }

    /// True when the caller now owns the import. False while another one runs.
    public func tryBegin() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if busy { return false }
        busy = true
        return true
    }

    public func end() {
        lock.lock()
        busy = false
        lock.unlock()
    }
}

/// Fetches photos strictly one after another, so only one photo's bytes are in flight and each
/// can report "Adding photo i of n…" while it downloads.
public enum SequentialPhotoLoader {
    public enum Outcome: Equatable {
        case loaded([URL])
        /// The photo at this index could not be read. Files already fetched are deleted.
        case failed(index: Int)
    }

    /// `load(index, done)` fetches one photo to a file and calls `done` once, on any queue.
    /// `progress(index, count)` (1-based) fires before each fetch. `completion` fires once.
    public static func run(
        count: Int,
        load: @escaping (Int, @escaping (URL?) -> Void) -> Void,
        progress: @escaping (Int, Int) -> Void,
        completion: @escaping (Outcome) -> Void
    ) {
        guard count > 0 else {
            completion(.loaded([]))
            return
        }
        let state = LoaderState(count: count, load: load, progress: progress, completion: completion)
        state.next()
    }

    private final class LoaderState: @unchecked Sendable {
        let count: Int
        let load: (Int, @escaping (URL?) -> Void) -> Void
        let progress: (Int, Int) -> Void
        let completion: (Outcome) -> Void
        var urls: [URL] = []

        init(
            count: Int,
            load: @escaping (Int, @escaping (URL?) -> Void) -> Void,
            progress: @escaping (Int, Int) -> Void,
            completion: @escaping (Outcome) -> Void
        ) {
            self.count = count
            self.load = load
            self.progress = progress
            self.completion = completion
        }

        func next() {
            let index = urls.count
            if index == count {
                completion(.loaded(urls))
                return
            }
            progress(index + 1, count)
            var called = false
            let lock = NSLock()
            load(index) { url in
                lock.lock()
                let first = !called
                called = true
                lock.unlock()
                guard first else { return }
                guard let url else {
                    for done in self.urls { try? FileManager.default.removeItem(at: done) }
                    self.completion(.failed(index: index))
                    return
                }
                self.urls.append(url)
                self.next()
            }
        }
    }
}
