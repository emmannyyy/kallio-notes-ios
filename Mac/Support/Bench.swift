import AppKit
import XoppCore

/// The `-kallioBench <out.json>` launch argument: show a synthetic 500-page notebook in a
/// 1440×900 window, time opening it, scrolling 100 pages down and back, and a jump to the
/// last page, write the numbers and quit. Later cards add pen, erase and export.
enum Bench {
    private static var run: BenchRun?

    static func runIfRequested() {
        guard let path = LaunchArgs.benchPath else { return }
        let bench = BenchRun(output: URL(fileURLWithPath: path))
        run = bench
        bench.start()
    }
}

private final class BenchResults: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Any] = [:]
    private let output: URL

    init(output: URL) {
        self.output = output
    }

    func set(_ key: String, _ value: Any) {
        lock.lock()
        values[key] = value
        lock.unlock()
    }

    /// Writes the JSON file and prints the `KALLIO_BENCH` line.
    func write() {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? JSONSerialization.data(withJSONObject: values, options: [.sortedKeys]),
              let line = String(data: data, encoding: .utf8) else {
            print("KALLIO_BENCH fail encode")
            return
        }
        do {
            try data.write(to: output)
        } catch {
            print("KALLIO_BENCH fail \(error)")
        }
        print("KALLIO_BENCH \(line)")
        fflush(stdout)
    }
}

private final class BenchRun {
    private static let pageCount = 500
    private static let scrollPages = 100
    /// Zoom-1 points per second.
    private static let scrollSpeed = 8000.0
    private static let watchdogSeconds = 90.0

    private let results: BenchResults
    private var windowController: EditorWindowController?
    private var notebook: NotebookDocument?
    private var activity: NSObjectProtocol?

    private var work: [Double] = []
    private var deltas: [Double] = []
    private var blankFrames = 0
    private var timerFrames = 0
    private var lastTimestamp: CFTimeInterval?
    private var position = 0.0
    private var top = 0.0
    private var bottom = 0.0
    private var direction = 1.0
    private var scrollStarted: CFTimeInterval = 0

    private var canvas: CanvasViewController? { windowController?.editorViewController.canvasViewController }

    init(output: URL) {
        results = BenchResults(output: output)
    }

    func start() {
        // App Nap would slow the timers and renders of an app that is not in front.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .latencyCritical],
            reason: "Kallio benchmark"
        )
        // Off the main thread, so a stuck main thread still ends the run.
        let results = results
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + Self.watchdogSeconds) {
            results.set("watchdog", true)
            results.write()
            exit(0)
        }

        let notebook = NotebookDocument(model: milestoneLinedDocument(pageCount: Self.pageCount))
        self.notebook = notebook
        let controller = EditorWindowController()
        windowController = controller
        guard let window = controller.window else { return finish() }
        window.setFrameAutosaveName("")
        window.tabbingMode = .disallowed
        // The same canvas size on every machine, whatever the user left the Notes panel at.
        controller.notesItem.isCollapsed = true
        let origin = NSScreen.main?.visibleFrame.origin ?? .zero
        window.setFrame(NSRect(x: origin.x, y: origin.y, width: 1440, height: 900), display: true)
        NSApp.setActivationPolicy(.regular)
        window.orderFrontRegardless()
        window.layoutIfNeeded()
        canvas?.backingScaleOverride = LaunchArgs.benchScale.map { CGFloat($0) }
        after(0.5) { $0.measureOpen() }
    }

    private func after(_ seconds: Double, _ body: @escaping (BenchRun) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [self] in body(self) }
    }

    // MARK: Open

    private func measureOpen() {
        guard let windowController, let notebook, let canvas, let window = windowController.window else { return finish() }
        let started = CACurrentMediaTime()
        canvas.onTilesLanded = { [weak self, weak canvas] in
            guard let self, let canvas else { return }
            guard let first = canvas.mount.pages(intersecting: canvas.visibleRect).first,
                  canvas.tilesReady(page: first) else { return }
            canvas.onTilesLanded = nil
            self.results.set("open_ms", Self.round2((CACurrentMediaTime() - started) * 1000))
            self.describe(window: window, canvas: canvas)
            self.after(1) { $0.measureScroll() }
        }
        NSDocumentController.shared.addDocument(notebook)
        notebook.addWindowController(windowController)
        window.layoutIfNeeded()
        results.set("layout_ms_500", Self.round2(canvas.lastLoadSeconds * 1000))
    }

    private func describe(window: NSWindow, canvas: CanvasViewController) {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var model = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &model, &size, nil, 0)
        results.set("model", String(cString: model))
        results.set("os", ProcessInfo.processInfo.operatingSystemVersionString)
        results.set("backing_scale", Double(window.backingScaleFactor))
        results.set("pixel_scale", Double(canvas.backingScaleOverride ?? window.backingScaleFactor))
        results.set("refresh_hz", window.screen?.maximumFramesPerSecond ?? 0)
        let view = canvas.scrollView.frame.size
        results.set("viewport", "\(Int(view.width))x\(Int(view.height))")
        results.set("zoom_percent", canvas.viewport.zoomPercent)
        results.set("pages", canvas.viewport.pageCount)
        #if DEBUG
        results.set("configuration", "Debug")
        #else
        results.set("configuration", "Release")
        #endif
    }

    // MARK: Scroll

    private func measureScroll() {
        guard let canvas, canvas.mount.placements.count > Self.scrollPages else { return finish() }
        top = Double(canvas.visibleRect.minY)
        position = top
        bottom = top + canvas.mount.placements[Self.scrollPages].y - canvas.mount.placements[0].y
        direction = 1
        lastTimestamp = nil
        scrollStarted = CACurrentMediaTime()
        canvas.onFrameStart = { [weak self] timestamp in self?.scrollStep(timestamp) }
        canvas.onFrameEnd = { [weak self] _, seconds in self?.frameDone(seconds) }
        canvas.ticker.start()
    }

    private func scrollStep(_ timestamp: CFTimeInterval) {
        guard let canvas else { return }
        let delta = lastTimestamp.map { timestamp - $0 } ?? 0
        lastTimestamp = timestamp
        if delta > 0 { deltas.append(delta * 1000) }
        if canvas.ticker.usesTimer { timerFrames += 1 }
        // A long stall must not become one huge jump.
        position += direction * Self.scrollSpeed * min(delta, 0.05)
        if direction > 0, position >= bottom {
            position = bottom
            direction = -1
        } else if direction < 0, position <= top {
            position = top
            direction = 0
        }
        canvas.scroll(to: CGPoint(x: canvas.visibleRect.minX, y: position))
    }

    private func frameDone(_ seconds: Double) {
        guard let canvas else { return }
        work.append(seconds * 1000)
        if canvas.blankVisiblePageCount() > 0 { blankFrames += 1 }
        guard direction == 0 else { return }
        canvas.onFrameStart = nil
        canvas.onFrameEnd = nil
        let frames = work.count
        results.set("scroll", [
            "frames": frames,
            "seconds": Self.round2(CACurrentMediaTime() - scrollStarted),
            "work_p50_ms": Self.round2(Self.percentile(work, 0.5)),
            "work_p95_ms": Self.round2(Self.percentile(work, 0.95)),
            "work_max_ms": Self.round2(work.max() ?? 0),
            "frame_delta_p95_ms": Self.round2(Self.percentile(deltas, 0.95)),
            "hitches": deltas.filter { $0 > 16.7 }.count,
            "blank_page_frames": blankFrames,
            "timer_frames": timerFrames,
        ] as [String: Any])
        results.set("rss_mb_peak", Self.peakFootprintMB())
        after(1) { $0.measureJump() }
    }

    // MARK: Jump

    private func measureJump() {
        guard let canvas else { return finish() }
        canvas.firstPage(nil)
        after(0.5) { bench in
            let last = Self.pageCount - 1
            let started = CACurrentMediaTime()
            canvas.onTilesLanded = { [weak bench, weak canvas] in
                guard let bench, let canvas, canvas.tilesReady(page: last) else { return }
                canvas.onTilesLanded = nil
                bench.results.set("jump_ms", Self.round2((CACurrentMediaTime() - started) * 1000))
                bench.after(0.5) { $0.finish() }
            }
            canvas.lastPage(nil)
        }
    }

    private func finish() {
        results.set("rss_mb_peak", Self.peakFootprintMB())
        if let canvas { results.set("tile_renders", canvas.counters.snapshot.tileRenders) }
        results.write()
        for document in NSDocumentController.shared.documents {
            document.updateChangeCount(.changeCleared)
            document.close()
        }
        fflush(stdout)
        exit(0)
    }

    // MARK: Numbers

    private static func percentile(_ values: [Double], _ fraction: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let index = Int((Double(sorted.count - 1) * fraction).rounded())
        return sorted[index]
    }

    private static func round2(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    private static func peakFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return 0 }
        return round2(Double(info.ledger_phys_footprint_peak) / 1_048_576)
    }
}
