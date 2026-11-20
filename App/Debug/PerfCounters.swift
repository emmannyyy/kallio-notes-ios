import Foundation

/// Integer counters for the ink and paint paths. The native twin of the web's `window.__xwPerf`.
/// Render jobs increment these off the main thread, so every write takes the lock.
final class PerfCounters: @unchecked Sendable {
    struct Values: Equatable {
        var fullRepaints = 0
        var incrementalCommits = 0
        var wetFullRedraws = 0
        var wetTailDraws = 0
        var tileRenders = 0
        var backdropRenders = 0
        var imageDecodes = 0
        var estimatesRemembered = 0
        var estimatesReceived = 0
        var estimatesApplied = 0
        var wetTailReversals = 0
    }

    private let lock = NSLock()
    private var values = Values()

    func addTileRender() {
        lock.lock()
        values.tileRenders += 1
        lock.unlock()
    }

    func addBackdropRender() {
        lock.lock()
        values.backdropRenders += 1
        lock.unlock()
    }

    func addIncrementalCommit() {
        lock.lock()
        values.incrementalCommits += 1
        lock.unlock()
    }

    func addWetFullRedraw() {
        lock.lock()
        values.wetFullRedraws += 1
        lock.unlock()
    }

    func addWetTailDraw() {
        lock.lock()
        values.wetTailDraws += 1
        lock.unlock()
    }

    func addEstimateRemembered() {
        lock.lock()
        values.estimatesRemembered += 1
        lock.unlock()
    }

    func addEstimateReceived() {
        lock.lock()
        values.estimatesReceived += 1
        lock.unlock()
    }

    func addEstimateApplied() {
        lock.lock()
        values.estimatesApplied += 1
        lock.unlock()
    }

    func addWetTailReversal() {
        lock.lock()
        values.wetTailReversals += 1
        lock.unlock()
    }

    func addFullRepaint() {
        lock.lock()
        values.fullRepaints += 1
        lock.unlock()
    }

    /// Tiles whose bitmap changed on the last successful append.
    private var lastTiles = 0

    func noteCommitTiles(_ count: Int) {
        lock.lock()
        lastTiles = count
        lock.unlock()
    }

    var lastCommitTiles: Int {
        lock.lock()
        defer { lock.unlock() }
        return lastTiles
    }

    var snapshot: Values {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}
