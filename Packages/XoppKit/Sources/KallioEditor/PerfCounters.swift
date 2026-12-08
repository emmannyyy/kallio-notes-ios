import Foundation

/// Integer counters for the ink and paint paths. The native twin of the web's `window.__xwPerf`.
/// Render jobs increment these off the main thread, so every write takes the lock.
public final class PerfCounters: @unchecked Sendable {
    public struct Values: Equatable {
        public var fullRepaints = 0
        public var incrementalCommits = 0
        public var wetFullRedraws = 0
        public var wetTailDraws = 0
        public var tileRenders = 0
        public var backdropRenders = 0
        public var imageDecodes = 0
        public var estimatesRemembered = 0
        public var estimatesReceived = 0
        public var estimatesApplied = 0
        public var wetTailReversals = 0
    }

    private let lock = NSLock()
    private var values = Values()

    public init() {}

    public func addTileRender() {
        lock.lock()
        values.tileRenders += 1
        lock.unlock()
    }

    public func addBackdropRender() {
        lock.lock()
        values.backdropRenders += 1
        lock.unlock()
    }

    public func addIncrementalCommit() {
        lock.lock()
        values.incrementalCommits += 1
        lock.unlock()
    }

    public func addWetFullRedraw() {
        lock.lock()
        values.wetFullRedraws += 1
        lock.unlock()
    }

    public func addWetTailDraw() {
        lock.lock()
        values.wetTailDraws += 1
        lock.unlock()
    }

    public func addEstimateRemembered() {
        lock.lock()
        values.estimatesRemembered += 1
        lock.unlock()
    }

    public func addEstimateReceived() {
        lock.lock()
        values.estimatesReceived += 1
        lock.unlock()
    }

    public func addEstimateApplied() {
        lock.lock()
        values.estimatesApplied += 1
        lock.unlock()
    }

    public func addWetTailReversal() {
        lock.lock()
        values.wetTailReversals += 1
        lock.unlock()
    }

    public func addFullRepaint() {
        lock.lock()
        values.fullRepaints += 1
        lock.unlock()
    }

    /// Tiles whose bitmap changed on the last successful append.
    private var lastTiles = 0

    public func noteCommitTiles(_ count: Int) {
        lock.lock()
        lastTiles = count
        lock.unlock()
    }

    public var lastCommitTiles: Int {
        lock.lock()
        defer { lock.unlock() }
        return lastTiles
    }

    public var snapshot: Values {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}
