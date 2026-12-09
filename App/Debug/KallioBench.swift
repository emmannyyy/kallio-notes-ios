#if DEBUG
import Darwin
import KallioEditor
import QuartzCore
import UIKit
import XoppCore
import XoppKallio
import XoppSync

/// Card 108, part B: the simulator half of the speed benchmarks (see
/// `kallio-qa/specs/performance-targets.md` for T1…T4a and the targets).
///
/// Launch arguments, DEBUG only, handled in `XournalApp.init`:
/// - `-xwBench scroll`: open `bench-500`, scroll it end to end at 3,000 pt/s with a fling decay,
///   and record frame times and how long a visible tile stays blank (T3, T3a).
/// - `-xwBench pen`: open `bench-dense` and replay a 240 Hz stroke for 10 s through the same
///   `InkInputPipeline` path `App/Debug/Replay.swift` uses (T4a).
/// - `-xwBench open`: open `bench-500` from the library ten times, closing the tab between runs,
///   and record tap-to-page-frames (T1) and tap-to-page-1-sharp (T2).
///
/// `scripts/kallio-bench.sh` runs the three modes, one app launch each. It puts
/// `bench-500.kallio` and `bench-dense.kallio` into the app's `tmp/` folder first; the notebook
/// is then copied into the `-xwUITest` library. Without the corpus files a small notebook is
/// built instead, so the harness still runs. Results go to `Library/Caches/kallio-bench.txt`,
/// and `Library/Caches/kallio-bench.ready` is written right before `exit(0)`.
///
/// The numbers are the simulator's (CPU only). They are recorded so regressions show up between
/// device runs; the targets in the spec are reference-device numbers and do not gate here.
@MainActor
enum KallioBench {
    enum Mode: String {
        case scroll
        case pen
        case open
    }

    static var requestedMode: Mode? {
        let args = LaunchArgs.current
        guard let index = args.firstIndex(of: "-xwBench"), args.indices.contains(index + 1) else { return nil }
        return Mode(rawValue: args[index + 1])
    }

    static func startIfRequested() {
        guard let mode = requestedMode else { return }
        try? FileManager.default.removeItem(at: readyFile)
        try? FileManager.default.removeItem(at: resultsFile)
        UIView.setAnimationsEnabled(false)
        Task { @MainActor in await run(mode) }
    }

    // MARK: - Run

    private struct BenchFailure: Error {
        var message: String
    }

    private static func run(_ mode: Mode) async {
        guard await wait(seconds: 20, { appWindow != nil }) else {
            return finish("problem: no window")
        }
        let ticker = FrameTicker()
        ticker.start()
        defer { ticker.stop() }
        do {
            switch mode {
            case .scroll: try await runScroll()
            case .pen: try await runPen()
            case .open: try await runOpen(ticker: ticker)
            }
            finish("ok")
        } catch let failure as BenchFailure {
            finish("problem: \(failure.message)")
        } catch {
            finish("problem: \(error)")
        }
    }

    /// Open `bench-500` and scroll it end to end, then report T3 and T3a.
    private static func runScroll() async throws {
        let placed = try place("bench-500", title: "bench-500", pageCount: 500, fallbackPages: 60)
        print("KALLIO-BENCH placed bench-500")
        guard await open(placed) != nil else {
            throw BenchFailure(message: "bench-500 did not open")
        }
        print("KALLIO-BENCH opened bench-500")
        guard await wait(seconds: 60, { openedCanvas(for: placed.id).map { firstPageTilesFinal($0) } ?? false }) else {
            throw BenchFailure(message: "page 1 of bench-500 did not finish")
        }
        print("KALLIO-BENCH page 1 final")
        guard let canvas = openedCanvas(for: placed.id) else {
            throw BenchFailure(message: "no canvas for bench-500")
        }
        let run = ScrollRun(canvas: canvas)
        await run.start()
        print("KALLIO-BENCH scroll finished")
        let stats = run.stats
        print(stats.note)
        emit(String(
            format: "BENCH T3 scroll p50 %.1f p95 %.1f max %.1f long-frames %d",
            stats.p50, stats.p95, stats.max, stats.longFrames
        ))
        emit(String(format: "BENCH T3a blank-tile-max %.1f", stats.blankMax))
    }

    /// Replay 2,400 samples (10 s at 240 Hz) on `bench-dense`, then report T4a.
    private static func runPen() async throws {
        let placed = try place("bench-dense", title: "bench-dense", pageCount: 1, fallbackPages: 2)
        guard let canvas = await open(placed) else {
            throw BenchFailure(message: "bench-dense did not open")
        }
        guard await wait(seconds: 60, { openedCanvas(for: placed.id).map { firstPageTilesFinal($0) } ?? false }) else {
            throw BenchFailure(message: "page 1 of bench-dense did not finish")
        }
        guard let pageView = canvas.scrollView.pageViews.first else {
            throw BenchFailure(message: "bench-dense has no page view")
        }

        let result = penStroke(canvas: canvas, pageView: pageView)
        emit(String(
            format: "BENCH T4a per-sample p99 %.2f dropped %d net-retained-bytes %lld",
            result.p99, result.dropped, result.bytes
        ))
    }

    /// The 240 Hz replay itself. Synchronous: it paces itself with the run loop the way
    /// `App/Debug/Replay.swift` does, and the surrounding code is async only for opening.
    private static func penStroke(
        canvas: CanvasViewController,
        pageView: PageView
    ) -> (p99: Double, dropped: Int, bytes: Int64) {
        let count = 2_400
        let interval = 1.0 / 240.0
        let clock = ProcessInfo.processInfo.systemUptime * 1000
        let width = pageView.page.width
        let height = pageView.page.height
        var samples: [InkSample] = []
        samples.reserveCapacity(count)
        for index in 0..<count {
            let t = Double(index) / Double(count - 1)
            let x = 60 + (width - 120) * (0.5 + 0.5 * sin(t * 9))
            let y = 70 + (height - 140) * t
            let pressure = 0.55 + 0.2 * sin(Double(index) * 0.05)
            samples.append(InkSample(
                x: x,
                y: y,
                time: clock + Double(index) * interval * 1000,
                pressure: pressure
            ))
        }

        let anchor = StrokeAnchor(
            pageIndex: pageView.index,
            pageFrame: pageView.frame,
            zoom: canvas.scrollView.zoomScale,
            contentOffset: canvas.scrollView.contentOffset,
            screenScale: canvas.scrollView.screenScale,
            pageWidth: pageView.page.width,
            pageHeight: pageView.page.height
        )
        let before = mallocBytesInUse()
        canvas.pipeline.begin(
            pageIndex: anchor.pageIndex,
            pageWidth: anchor.pageWidth,
            pageHeight: anchor.pageHeight,
            tool: .pen,
            color: Rgba(r: 0x1f, g: 0x2a, b: 0x44),
            width: 2,
            sample: samples[0],
            view: InkGeometry.inkView(anchor: anchor),
            clip: InkGeometry.pageClip(anchor: anchor),
            penType: canvas.penType,
            stabilizer: canvas.stabilizerLevel,
            pointer: "pen"
        )

        var perSample: [Double] = []
        perSample.reserveCapacity(count - 1)
        var dropped = 0
        let budget = interval * 1000
        let start = ProcessInfo.processInfo.systemUptime
        for index in 1..<count {
            let due = start + Double(index) * interval
            let now = ProcessInfo.processInfo.systemUptime
            if due > now {
                RunLoop.current.run(until: Date(timeIntervalSinceNow: due - now))
            }
            let begin = CACurrentMediaTime()
            canvas.pipeline.move(coalesced: [samples[index]], predicted: [])
            let elapsed = (CACurrentMediaTime() - begin) * 1000
            perSample.append(elapsed)
            if elapsed > budget { dropped += 1 }
            // Four samples to a 60 Hz frame: one wet draw, as the display would do it.
            if index % 4 == 0 {
                canvas.wetView.layer.displayIfNeeded()
            }
        }
        _ = canvas.pipeline.end(sample: samples[count - 1])
        canvas.pipeline.releaseOverlay(drawFinal: false)
        canvas.wetView.layer.displayIfNeeded()
        Thread.sleep(forTimeInterval: 0.05)
        let after = mallocBytesInUse()
        return (percentile(perSample, 0.99), dropped, after - before)
    }

    /// Ten cold opens of `bench-500`, closing the tab between runs; report T1 and T2.
    private static func runOpen(ticker: FrameTicker) async throws {
        let placed = try place("bench-500", title: "bench-500", pageCount: 500, fallbackPages: 60)
        // The first open loads classes, fonts and the tile pipeline. Measure the ten after it.
        guard await open(placed) != nil else {
            throw BenchFailure(message: "bench-500 did not open")
        }
        guard await close(placed) else {
            throw BenchFailure(message: "bench-500 did not close after the warm-up")
        }
        var opens1: [Double] = []
        var opens2: [Double] = []
        for run in 1...10 {
            guard let timing = await timeOpen(placed, ticker: ticker) else {
                throw BenchFailure(message: "open \(run) did not finish")
            }
            opens1.append(timing.t1)
            opens2.append(timing.t2)
            guard await close(placed) else {
                throw BenchFailure(message: "bench-500 did not close after open \(run)")
            }
        }
        emit(String(
            format: "BENCH T1 open-sim p50 %.1f p95 %.1f",
            median(opens1), percentile(opens1, 0.95)
        ))
        emit(String(
            format: "BENCH T2 first-page-sim p50 %.1f p95 %.1f",
            median(opens2), percentile(opens2, 0.95)
        ))
    }

    // MARK: - Opening and closing

    private struct Placed {
        var id: String
        var title: String
    }

    /// Copies the corpus file (or a small fallback) into the UI-test library and returns its id.
    private static func place(
        _ name: String,
        title: String,
        pageCount: Int,
        fallbackPages: Int
    ) throws -> Placed {
        let fm = FileManager.default
        let source = fm.temporaryDirectory.appendingPathComponent("\(name).kallio")
        var pages = pageCount
        if !fm.fileExists(atPath: source.path) {
            pages = fallbackPages
            let document = milestoneLinedDocument(pageCount: pages)
            _ = try KallioNotebook.create(
                at: source,
                from: document,
                notebookId: nil,
                input: KallioSaveInput(title: title, generator: "Kallio Notes bench")
            )
        }
        let store = LocalStore.directory.pinned()
        let id = LocalLayout.newNotebookId()
        guard let destination = store.fileURL(id: id, name: LocalNotebookName.kallio) else {
            throw BenchFailure(message: "no library path for \(name)")
        }
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.copyItem(at: source, to: destination)
        let now = LocalLayout.timestamp()
        try store.writeMeta(LocalNotebookMeta(
            id: id,
            title: title,
            pageCount: pages,
            createdAt: now,
            updatedAt: now,
            hasBackground: false,
            missingPdf: nil
        ))
        AppModel.shared.refreshLibraryAfterCopy()
        return Placed(id: id, title: title)
    }

    private static func openedCanvas(for id: String) -> CanvasViewController? {
        guard AppModel.shared.activeTabId == id,
              let canvas = AppModel.shared.canvasController(for: id),
              canvas.view.window != nil else { return nil }
        let scroll = canvas.scrollView
        guard scroll.bounds.width > 1, scroll.bounds.height > 1,
              let first = scroll.pageViews.first,
              first.frame.width > 1, first.frame.height > 1 else { return nil }
        return canvas
    }

    /// Starts the open and waits until the page frames are laid out.
    private static func open(_ placed: Placed, timeout: Double = 60) async -> CanvasViewController? {
        AppModel.shared.open(placed.id)
        guard await wait(seconds: timeout, { openedCanvas(for: placed.id) != nil }) else { return nil }
        return openedCanvas(for: placed.id)
    }

    private static func close(_ placed: Placed) async -> Bool {
        AppModel.shared.closeTab(placed.id)
        return await wait(seconds: 90, { !AppModel.shared.tabs.contains { $0.id == placed.id } })
    }

    private struct OpenTiming {
        var t1: Double
        var t2: Double
    }

    /// T1: the first frame after the page frames are laid out. T2: the first frame after every
    /// visible tile of page 1 shows the page's current revision at the current scale.
    private static func timeOpen(_ placed: Placed, ticker: FrameTicker) async -> OpenTiming? {
        let start = CACurrentMediaTime()
        AppModel.shared.open(placed.id)
        guard await wait(seconds: 90, { openedCanvas(for: placed.id) != nil }) else { return nil }
        let readyFrames = ticker.frames
        guard await wait(seconds: 5, { ticker.frames > readyFrames }) else { return nil }
        let t1 = (ticker.last - start) * 1000

        guard await wait(seconds: 60, { openedCanvas(for: placed.id).map { firstPageTilesFinal($0) } ?? false }) else {
            return nil
        }
        let finalFrames = ticker.frames
        guard await wait(seconds: 5, { ticker.frames > finalFrames }) else { return nil }
        let t2 = (ticker.last - start) * 1000
        return OpenTiming(t1: t1, t2: t2)
    }

    /// Every visible tile of page 1 (page margin tiles do not count) is painted at this revision.
    private static func firstPageTilesFinal(_ canvas: CanvasViewController) -> Bool {
        let scroll = canvas.scrollView
        guard let pageView = scroll.pageViews.first else { return false }
        let visible = scroll.visibleContentRect()
        guard visible.width > 1, visible.height > 1 else { return false }
        let local = CGRect(
            x: visible.minX - pageView.frame.minX,
            y: visible.minY - pageView.frame.minY,
            width: visible.width,
            height: visible.height
        ).intersection(pageView.bounds)
        guard local.width > 1, local.height > 1 else { return false }
        let records = pageView.tiles.records.values.filter { !$0.inMargin && $0.region.intersects(local) }
        guard !records.isEmpty else { return false }
        return records.allSatisfy { record in
            guard record.image != nil, let shown = record.imageScale else { return false }
            return abs(shown - record.scale) < 0.0001 && record.imageRevision == pageView.page.revision
        }
    }

    // MARK: - Results

    private static var resultsFile: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("kallio-bench.txt")
    }

    private static var readyFile: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("kallio-bench.ready")
    }

    private static var lines: [String] = []

    private static func emit(_ line: String) {
        lines.append(line)
        print(line)
    }

    private static func finish(_ status: String) {
        let text = ([status] + lines).joined(separator: "\n") + "\n"
        try? text.write(to: resultsFile, atomically: true, encoding: .utf8)
        try? status.write(to: readyFile, atomically: true, encoding: .utf8)
        exit(0)
    }

    // MARK: - Waiting and statistics

    private static var appWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?
            .windows
            .first { $0.rootViewController != nil }
    }

    @discardableResult
    private static func wait(seconds: Double = 10, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() > end { return false }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return true
    }

    private static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count % 2 == 1 { return sorted[middle] }
        return (sorted[middle - 1] + sorted[middle]) / 2
    }

    private static func percentile(_ values: [Double], _ p: Double) -> Double {
        let finite = values.filter(\.isFinite)
        guard !finite.isEmpty else { return 0 }
        let sorted = finite.sorted()
        let rank = min(sorted.count - 1, max(0, Int((Double(sorted.count - 1) * p).rounded(.down))))
        return sorted[rank]
    }

    /// `malloc_zone_statistics(nil)` sums every zone: bytes currently in use (not allocations).
    private static func mallocBytesInUse() -> Int64 {
        var stats = malloc_statistics_t()
        malloc_zone_statistics(nil, &stats)
        return Int64(stats.size_in_use)
    }
}

/// A CADisplayLink kept alive by the harness, so a measurement can name the frame it lands on.
@MainActor
private final class FrameTicker: NSObject {
    private(set) var frames = 0
    private(set) var last: CFTimeInterval = 0
    private var link: CADisplayLink?

    func start() {
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        frames += 1
        last = link.timestamp
    }
}

/// Scripted scroll of `bench-500`: 3,000 pt/s through the document, then a fling-like decay over
/// the last ~1,000 pt. Records every frame's interval and how long a visible blank tile stays blank.
@MainActor
private final class ScrollRun: NSObject {
    struct Stats {
        var p50: Double
        var p95: Double
        var max: Double
        var longFrames: Int
        var blankMax: Double
        var note: String
    }

    private let canvas: CanvasViewController
    private var link: CADisplayLink?
    private var continuation: CheckedContinuation<Void, Never>?
    private var durations: [Double] = []
    private var lastTick: CFTimeInterval?
    private var longFrames = 0
    private var offset: CGFloat = 0
    private var maxOffset: CGFloat = 0
    private var velocity = 3_000.0
    private var decaying = false
    private var blankSince: [String: CFTimeInterval] = [:]
    private var blankMax = 0.0
    private var note = ""

    init(canvas: CanvasViewController) {
        self.canvas = canvas
    }

    private(set) var stats = Stats(p50: 0, p95: 0, max: 0, longFrames: 0, blankMax: 0, note: "")

    func start() async {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            let scroll = canvas.scrollView
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: 0), animated: false)
            offset = 0
            maxOffset = max(0, scroll.contentSize.height - scroll.bounds.height)
            let zoom = Double(scroll.zoomScale)
            note = String(
                format: "BENCH-NOTE scroll distance=%.0fpt zoom=%.2f expected=%.0fs",
                maxOffset, zoom, maxOffset / velocity
            )
            print("KALLIO-BENCH " + note)
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        // Wall-clock frame interval. In the simulator under load CADisplayLink's `timestamp`
        // advances more slowly than real time, which would make the scripted scroll take far
        // longer than the card's 3,000 pt/s. Wall time keeps both the speed and the frame
        // statistics honest.
        let now = CACurrentMediaTime()
        let duration = lastTick.map { now - $0 } ?? link.duration
        if lastTick != nil {
            durations.append(duration * 1000)
            if duration * 1000 > 100 { longFrames += 1 }
        }
        lastTick = now

        // A janky frame moves the content further, keeping the 3,000 pt/s average the card asks for,
        // and the whole run at a fixed ~200 s of wall time whatever the simulator's frame rate.
        let dt = max(0, duration)
        let remaining = Double(maxOffset - offset)
        if !decaying, remaining < velocity * 0.325 {
            // Decay from the remaining distance: the fling lands exactly at the bottom.
            decaying = true
            velocity = remaining / 0.325
        }
        if decaying { velocity *= exp(-dt / 0.325) }
        offset = min(maxOffset, offset + CGFloat(velocity * dt))
        canvas.scrollView.setContentOffset(CGPoint(x: canvas.scrollView.contentOffset.x, y: offset), animated: false)
        recordBlankTiles(now: now)

        if offset >= maxOffset - 0.5, velocity < 20 || remaining <= 1 {
            finishRun()
        }
    }

    private func recordBlankTiles(now: CFTimeInterval) {
        let scroll = canvas.scrollView
        let visible = scroll.visibleContentRect()
        var seen: Set<String> = []
        for pageView in scroll.pageViews {
            let local = CGRect(
                x: visible.minX - pageView.frame.minX,
                y: visible.minY - pageView.frame.minY,
                width: visible.width,
                height: visible.height
            ).intersection(pageView.bounds)
            guard local.width > 1, local.height > 1 else { continue }
            for record in pageView.tiles.records.values
            where !record.inMargin && record.region.intersects(local) {
                let key = "\(pageView.index):\(record.index.column):\(record.index.row)"
                seen.insert(key)
                let isBlankOrLowRes = record.image == nil
                    || record.imageScale == nil
                    || abs((record.imageScale ?? 0) - record.scale) >= 0.0001
                if isBlankOrLowRes {
                    if blankSince[key] == nil { blankSince[key] = now }
                } else if let start = blankSince.removeValue(forKey: key) {
                    blankMax = max(blankMax, (now - start) * 1000)
                }
            }
        }
        for key in Array(blankSince.keys) where !seen.contains(key) {
            if let start = blankSince.removeValue(forKey: key) {
                blankMax = max(blankMax, (now - start) * 1000)
            }
        }
    }

    private func finishRun() {
        guard link != nil else { return }
        link?.invalidate()
        link = nil
        let endNow = CACurrentMediaTime()
        for start in blankSince.values {
            blankMax = max(blankMax, (endNow - start) * 1000)
        }
        blankSince.removeAll()
        let sorted = durations.sorted()
        func percentile(_ p: Double) -> Double {
            guard !sorted.isEmpty else { return 0 }
            let rank = min(sorted.count - 1, max(0, Int((Double(sorted.count - 1) * p).rounded(.down))))
            return sorted[rank]
        }
        stats = Stats(
            p50: percentile(0.50),
            p95: percentile(0.95),
            max: sorted.last ?? 0,
            longFrames: longFrames,
            blankMax: blankMax,
            note: note
        )
        let continuation = self.continuation
        self.continuation = nil
        continuation?.resume()
    }
}
#endif
