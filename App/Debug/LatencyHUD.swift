import KallioEditor
import QuartzCore
import UIKit

/// Touch-to-commit times for the debug HUD. The ring is fixed: a delivery does not allocate.
final class LatencyHUD {
    let label = UILabel()
    private struct Sample {
        var ageMs = 0.0
        var coalesced = 0
        var intervalMs = 0.0
        var displayMs = 0.0
        var commitMs = 0.0
    }

    private var ring = [Sample](repeating: Sample(), count: 256)
    private var penUps = [Double](repeating: 0, count: 64)
    private var penUpTiles = [Int](repeating: 0, count: 64)
    private var count = 0
    private var head = 0
    private var penUpCount = 0
    private var penUpHead = 0
    private var lastDelivery = 0.0
    private var lastRefresh = 0.0
    private var pendingAge = 0.0
    private var pendingCoalesced = 0
    private var pendingInterval = 0.0
    var drawing = false
    private(set) var shown = false
    /// One commit handler per run-loop turn. A delivery does not allocate another block.
    private var commitArmed = false
    /// The wet layer's latest `display()` time, read after the commit that drew this delivery.
    var displayMilliseconds: () -> Double = { 0 }
    /// Estimates remembered, updates received, updates applied.
    var estimateCounts: () -> (Int, Int, Int) = { (0, 0, 0) }
    /// Pages read for search and how long it took (`XoppFind.FindHUD`).
    var findText: () -> String = { "" }

    func install(in view: UIView) {
        label.isAccessibilityElement = true
        label.accessibilityIdentifier = "latency-hud"
        label.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        label.textColor = .label
        label.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.9)
        label.numberOfLines = 0
        label.isUserInteractionEnabled = false
        label.isHidden = true
        label.text = "latency —"
        view.addSubview(label)
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.refresh(force: false)
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    func setShown(_ on: Bool) {
        shown = on
        label.isHidden = !on
        if on { refresh(force: true) }
    }

    /// Call at the start of a touch delivery. `now` is `CACurrentMediaTime`.
    func beginDelivery(ageMs: Double, coalesced: Int, now: Double) {
        pendingAge = ageMs
        pendingCoalesced = coalesced
        pendingInterval = lastDelivery > 0 ? (now - lastDelivery) * 1000 : 0
        lastDelivery = now
    }

    /// The commit that will draw this delivery.
    /// This SDK's `CATransaction` has no `addCommitHandler`. The completion block runs when the
    /// transaction group commits, and with no animation that is the commit itself, after `display()`.
    func armCommit() {
        guard shown, !commitArmed else { return }
        commitArmed = true
        let age = pendingAge
        let coalesced = pendingCoalesced
        let interval = pendingInterval
        let started = CACurrentMediaTime()
        let previous = CATransaction.completionBlock()
        CATransaction.setCompletionBlock { [weak self] in
            previous?()
            guard let self else { return }
            self.commitArmed = false
            let commitMs = (CACurrentMediaTime() - started) * 1000
            self.push(age: age, coalesced: coalesced, interval: interval, display: self.displayMilliseconds(), commit: commitMs)
        }
    }

    func notePenUp(milliseconds: Double, tiles: Int) {
        penUps[penUpHead] = milliseconds
        penUpTiles[penUpHead] = tiles
        penUpHead = (penUpHead + 1) % penUps.count
        if penUpCount < penUps.count { penUpCount += 1 }
    }

    private func push(age: Double, coalesced: Int, interval: Double, display: Double, commit: Double) {
        ring[head] = Sample(ageMs: age, coalesced: coalesced, intervalMs: interval, displayMs: display, commitMs: commit)
        head = (head + 1) % ring.count
        if count < ring.count { count += 1 }
    }

    func refresh(force: Bool) {
        guard shown else { return }
        let now = CACurrentMediaTime()
        if !force {
            if drawing { return }
            if now - lastRefresh < 0.5 { return }
        }
        if drawing { return }
        lastRefresh = now
        let find = findText()
        label.text = find.isEmpty ? summary() : summary() + "\n" + find
    }

    func summary() -> String {
        let commits = values(\.commitMs)
        let displays = values(\.displayMs)
        let intervals = values(\.intervalMs)
        let ages = values(\.ageMs)
        let coalesced = count == 0 ? 0 : ringPrefix().reduce(0) { $0 + $1.coalesced } / count
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let fps = UIScreen.main.maximumFramesPerSecond
        let pen = penUpValues()
        let estimates = estimateCounts()
        return String(
            format: "commit p50 %.2f  p95 %.2f ms   display p50 %.2f\nage p50 %.2f   interval p50 %.2f   coalesced %d\npen-up p50 %.2f ms  tiles %d   %@   %d Hz\nestimates %d  received %d  applied %d",
            percentile(commits, 0.50),
            percentile(commits, 0.95),
            percentile(displays, 0.50),
            percentile(ages, 0.50),
            percentile(intervals, 0.50),
            coalesced,
            percentile(pen.times, 0.50),
            pen.tiles,
            lowPower ? "Low Power" : "Full Power",
            fps,
            estimates.0,
            estimates.1,
            estimates.2
        )
    }

    private func ringPrefix() -> ArraySlice<Sample> {
        if count < ring.count { return ring[..<count] }
        return ring[...]
    }

    private func values(_ key: (Sample) -> Double) -> [Double] {
        ringPrefix().map(key)
    }

    private func penUpValues() -> (times: [Double], tiles: Int) {
        let times: [Double]
        if penUpCount < penUps.count {
            times = Array(penUps[..<penUpCount])
        } else {
            times = penUps
        }
        let last = penUpCount == 0 ? 0 : penUpTiles[(penUpHead + penUpTiles.count - 1) % penUpTiles.count]
        return (times, last)
    }

    private func percentile(_ values: [Double], _ p: Double) -> Double {
        let finite = values.filter(\.isFinite)
        guard !finite.isEmpty else { return 0 }
        let sorted = finite.sorted()
        let rank = min(sorted.count - 1, max(0, Int((Double(sorted.count - 1) * p).rounded(.down))))
        return sorted[rank]
    }
}
