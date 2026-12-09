import AppKit
import QuartzCore
import XoppCore

/// The `-kallioBench <out.json>` launch argument: show a synthetic 500-page notebook in a
/// 1440×900 window, time opening it, scrolling 100 pages down and back, a jump to the last
/// page, a 240 Hz pen stroke on a dense page, a PDF export, the `.kallio` file operations
/// (`KallioBench`) and 600 eraser moves on a page of 5,000 strokes, write the numbers and quit.
enum Bench {
    private static var run: BenchRun?

    static func runIfRequested() {
        guard let path = LaunchArgs.benchPath else { return }
        let bench = BenchRun(output: URL(fileURLWithPath: path))
        run = bench
        bench.start()
    }
}

/// The `-kallioBench <out.json>` values, written once. Internal so `BenchCorpus` writes the same shape.
final class BenchResults: @unchecked Sendable {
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
    private static let watchdogSeconds = 300.0

    private let results: BenchResults
    private let output: URL
    private var windowController: EditorWindowController?
    private var notebook: NotebookDocument?
    private var kallio: KallioBench?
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
        self.output = output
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

    // MARK: Pen

    private static let denseStrokes = 2000
    private static let densePoints = 60
    private static let penEvents = 480

    /// Fills page 0 with ink, shows it and waits for its tiles.
    private func preparePen() {
        guard let canvas, let notebook else { return finish() }
        do {
            for index in 0..<Self.denseStrokes {
                let x = 18 + Double(index % 25) * 22.4
                let y = 14 + Double(index / 25) * 10.2
                let points = (0..<Self.densePoints).map { step in
                    StrokePoint(x: x + Double(step) * 0.32, y: y + 3 * sin(Double(step) * 0.45), z: -1)
                }
                let stroke = Stroke(tool: "pen", color: Rgba(r: 40, g: 40, b: 120), width: 0.85, points: points)
                _ = try insertStroke(notebook.model, pageIndex: 0, stroke: stroke)
            }
        } catch {
            results.set("pen", ["error": "\(error)"])
            return finish()
        }
        canvas.pageDidChange(0)
        canvas.reveal(page: 0)
        awaitTiles(deadline: CACurrentMediaTime() + 20)
    }

    private func awaitTiles(deadline: CFTimeInterval) {
        guard let canvas else { return finish() }
        if canvas.tilesReady(page: 0, includingMargin: true), canvas.rasterizer.isIdle {
            after(0.5) { $0.measurePen() }
            return
        }
        guard CACurrentMediaTime() < deadline else {
            results.set("pen", ["error": "page 0 tiles never ready"])
            return finish()
        }
        after(0.05) { $0.awaitTiles(deadline: deadline) }
    }

    private struct PenRun {
        var locations: [NSPoint] = []
        var timestamp: TimeInterval = 0
        /// Main-thread time of each down or move event, its wet draw included.
        var work: [Double] = []
        /// How long each event waited for the main thread after it was due.
        var wait: [Double] = []
        var strokesBefore = 0
        var commits = 0
        var draws = 0
        var pixels = 0.0
    }

    private var pen = PenRun()

    private var pageStrokes: Int {
        guard let notebook else { return 0 }
        return editingLayer(notebook.model.pages[0]).layer.elements.count
    }

    /// A smooth open curve, 240 samples a second for two seconds, through the real input path.
    /// The samples are delivered in real time with the run loop turning in between, as a tablet's
    /// are, so Core Animation commits when it would.
    private func measurePen() {
        guard let canvas, let wet = canvas.wetView else { return finish() }
        let frame = canvas.pageFrame(0)
        let count = Self.penEvents
        pen.locations = (0..<count).map { index in
            let t = Double(index) / Double(count - 1)
            let point = NSPoint(x: frame.minX + 90 + 280 * t, y: frame.minY + 120 + 130 * t + 40 * sin(2 * .pi * t))
            return canvas.documentView.convert(point, to: nil)
        }
        pen.work.reserveCapacity(count)
        pen.wait.reserveCapacity(count)
        pen.strokesBefore = pageStrokes
        pen.commits = canvas.counters.snapshot.incrementalCommits
        pen.draws = wet.drawCount
        pen.pixels = wet.drawnPixels
        pen.timestamp = ProcessInfo.processInfo.systemUptime
        let first = CACurrentMediaTime() + 0.05
        DispatchQueue.global(qos: .userInteractive).async { [self] in
            for index in 0..<count {
                let due = first + Double(index) / 240
                let early = due - CACurrentMediaTime()
                if early > 0 { Thread.sleep(forTimeInterval: early) }
                DispatchQueue.main.async { self.penEvent(index, due: due) }
            }
        }
    }

    private func penEvent(_ index: Int, due: CFTimeInterval) {
        guard let canvas, let ink = canvas.ink, let wet = canvas.wetView else { return finish() }
        let last = index == Self.penEvents - 1
        let began = CACurrentMediaTime()
        ink.feed(
            locationInWindow: pen.locations[index],
            timestamp: pen.timestamp + Double(index) / 240,
            pointer: .pen,
            pressure: last ? 0 : 0.6,
            phase: index == 0 ? .down : (last ? .up : .move)
        )
        wet.displayIfNeeded()
        let ended = CACurrentMediaTime()
        pen.wait.append(max(0, (began - due) * 1000))
        guard last else {
            pen.work.append((ended - began) * 1000)
            return
        }
        penUp(began: began, handled: ended)
    }

    private func penUp(began: CFTimeInterval, handled: CFTimeInterval) {
        guard let canvas, let wet = canvas.wetView else { return finish() }
        let draws = wet.drawCount - pen.draws
        var values: [String: Any] = [
            "events": Self.penEvents,
            "event_p50_ms": Self.round2(Self.percentile(pen.work, 0.5)),
            "event_p95_ms": Self.round2(Self.percentile(pen.work, 0.95)),
            "event_max_ms": Self.round2(pen.work.max() ?? 0),
            "delivery_wait_p95_ms": Self.round2(Self.percentile(pen.wait, 0.95)),
            "delivery_wait_max_ms": Self.round2(pen.wait.max() ?? 0),
            "up_ms": Self.round2((handled - began) * 1000),
            "wet_draws": draws,
            "wet_draw_mean_px": draws > 0 ? Int((wet.drawnPixels - pen.pixels) / Double(draws)) : 0,
            "wet_view_px": wet.canvasWidth * wet.canvasHeight,
        ]
        awaitCommit(deadline: began + 5) { bench in
            // Pen-up until the stroke is in the tiles and the wet layer is clear.
            values["commit_ms"] = Self.round2((CACurrentMediaTime() - began) * 1000)
            // And until that frame is with the render server, which can wait for the display.
            CATransaction.flush()
            values["commit_flushed_ms"] = Self.round2((CACurrentMediaTime() - began) * 1000)
            values["strokes_added"] = bench.pageStrokes - bench.pen.strokesBefore
            values["page_strokes"] = bench.pageStrokes
            values["incremental_commits"] = canvas.counters.snapshot.incrementalCommits - bench.pen.commits
            values["commit_tiles"] = canvas.counters.lastCommitTiles
            if bench.pageStrokes - bench.pen.strokesBefore != 1 { values["error"] = "expected one new stroke" }
            bench.after(1) { $0.measureSecondStroke(values) }
        }
    }

    /// The first edit of a document also marks the window edited and enables Undo. This is the
    /// pen-up every stroke after it pays.
    private func measureSecondStroke(_ values: [String: Any]) {
        guard let canvas, let ink = canvas.ink, let wet = canvas.wetView else { return finish() }
        var values = values
        let started = ProcessInfo.processInfo.systemUptime
        let last = Self.penEvents - 1
        for index in 0..<last {
            ink.feed(
                locationInWindow: pen.locations[index],
                timestamp: started + Double(index) / 240,
                pointer: .pen,
                pressure: 0.6,
                phase: index == 0 ? .down : .move
            )
        }
        wet.displayIfNeeded()
        let began = CACurrentMediaTime()
        ink.feed(
            locationInWindow: pen.locations[last],
            timestamp: started + Double(last) / 240,
            pointer: .pen,
            pressure: 0,
            phase: .up
        )
        wet.displayIfNeeded()
        awaitCommit(deadline: began + 5) { bench in
            values["second_commit_ms"] = Self.round2((CACurrentMediaTime() - began) * 1000)
            bench.results.set("pen", values)
            // After the preview refresh the stroke scheduled.
            bench.after(1) { $0.measureExport() }
        }
    }

    private func awaitCommit(deadline: CFTimeInterval, then body: @escaping (BenchRun) -> Void) {
        guard let canvas, let wet = canvas.wetView else { return finish() }
        if (!wet.hasInk && canvas.tilesReady(page: 0)) || CACurrentMediaTime() >= deadline {
            body(self)
            return
        }
        after(0.001) { $0.awaitCommit(deadline: deadline, then: body) }
    }

    // MARK: Export

    private func measureExport() {
        guard let notebook else { return finish() }
        do {
            let export = try NotebookExport.benchmarkExport(notebook.model)
            results.set("export_ms", Self.round2(export.ms))
            results.set("export_bytes", export.bytes)
        } catch {
            results.set("export", "\(error)")
        }
        after(0.5) { $0.measureErase() }
    }

    // MARK: Erase

    private static let eraseStrokes = 5000
    private static let erasePoints = 100
    private static let eraseMoves = 600
    private static let eraseCornerMoves = 100

    /// The tool state of the window on screen: the eraser's mode lives there.
    private var state: EditorState? { windowController?.editorViewController.state }

    /// T5: 600 eraser moves over a page of 5,000 strokes, for each mode, and 100 over bare paper.
    /// Only the `eraseSample` and the bookkeeping it brings are timed: the repaint is coalesced
    /// to the next turn of the run loop, which the tight loop never reaches.
    private func measureErase() {
        guard let canvas, canvas.eraser != nil, let model = notebook?.model, let state else {
            results.set("erase", ["error": "no eraser"])
            return finish()
        }
        guard let page = prepareErasePage() else {
            results.set("erase", ["error": "no erase page"])
            return finish()
        }
        canvas.reloadLayout()
        let savedMode = state.eraserMode
        let scrub = (0..<Self.eraseMoves).map { erasePoint($0, page: model.pages[page]) }
        let corner = (0..<Self.eraseCornerMoves).map { cornerPoint($0, page: model.pages[page]) }
        var values: [String: Any] = [
            "moves": Self.eraseMoves,
            "strokes": Self.eraseStrokes,
            "points_per_stroke": Self.erasePoints,
        ]
        var all: [Double] = []
        var changed: [Int] = []

        state.eraserMode = .stroke
        let whole = eraseRun(page: page, points: scrub)
        values["stroke_p95_ms"] = Self.round2(Self.percentile(whole.times, 0.95))
        values["stroke_changed"] = whole.changed
        changed.append(whole.changed)
        all.append(contentsOf: whole.times)
        // Both modes scrub the same ink.
        canvas.ink?.undo()

        state.eraserMode = .standard
        let split = eraseRun(page: page, points: scrub)
        values["standard_p95_ms"] = Self.round2(Self.percentile(split.times, 0.95))
        values["standard_changed"] = split.changed
        changed.append(split.changed)
        all.append(contentsOf: split.times)
        canvas.ink?.undo()

        let quiet = eraseRun(page: page, points: corner)
        values["corner_p95_ms"] = Self.round2(Self.percentile(quiet.times, 0.95))
        values["corner_changed"] = quiet.changed
        all.append(contentsOf: quiet.times)

        values["max_ms"] = Self.round2(all.max() ?? 0)
        values["strokes_after"] = pageStrokeCount(page)
        if changed.contains(0) { values["error"] = "a run erased nothing" }
        state.eraserMode = savedMode
        results.set("erase", values)
        // The `.kallio` file timings come next and must see the notebook they measured before:
        // the page added for the eraser, and its 5,000 strokes, are dropped again.
        removeErasePage(page)
        measureKallio()
    }

    private func removeErasePage(_ index: Int) {
        guard let canvas, let model = notebook?.model, deletePages(model, [index]) != nil else { return }
        canvas.reloadLayout()
    }

    private func eraseRun(page: Int, points: [CGPoint]) -> (times: [Double], changed: Int) {
        guard let eraser = canvas?.eraser, let first = points.first else { return ([], 0) }
        let before = pageStrokeCount(page)
        var times: [Double] = []
        times.reserveCapacity(points.count)
        eraser.feed(page: page, points: [first], phase: .down, pointer: .eraser)
        for point in points.dropFirst() {
            let started = CACurrentMediaTime()
            eraser.feed(page: page, points: [point], phase: .move, pointer: .eraser)
            times.append((CACurrentMediaTime() - started) * 1000)
        }
        eraser.feed(page: page, points: [], phase: .up, pointer: .eraser)
        return (times, abs(pageStrokeCount(page) - before))
    }

    /// A fresh page carrying the ink the eraser scrubs over, after the pages that were exported.
    private func prepareErasePage() -> Int? {
        guard let model = notebook?.model, let blank = blankLinedDocument().pages.first,
              let index = model.pages.indices.last.map({ $0 + 1 }),
              appendPages(model, [blank]) != nil else { return nil }
        let page = model.pages[index]
        // The grid stops short of the bottom-right corner, which the quiet run uses.
        let columns = 20
        let rows = Self.eraseStrokes / columns
        let dx = (page.width - 130) / Double(columns)
        let dy = (page.height - 130) / Double(rows)
        do {
            for item in 0..<Self.eraseStrokes {
                let x = 40 + Double(item % columns) * dx
                let y = 30 + Double(item / columns) * dy
                let points = (0..<Self.erasePoints).map { step in
                    StrokePoint(x: x + Double(step) * 0.3, y: y + 2 * sin(Double(step) * 0.45), z: noPressure)
                }
                _ = try insertStroke(
                    model,
                    pageIndex: index,
                    stroke: Stroke(tool: "pen", color: Rgba(r: 40, g: 40, b: 120), width: 0.85, points: points)
                )
            }
        } catch {
            return nil
        }
        return index
    }

    /// The scrub path: samples 2 pt apart, sweeping the page and coming back.
    private func erasePoint(_ index: Int, page: Page) -> CGPoint {
        let perPass = Self.eraseMoves / 2
        let step = Double(index % perPass) / Double(perPass - 1)
        let forward = (index / perPass) % 2 == 0
        let left = 40.0
        let right = page.width - 40
        let x = forward ? left + step * (right - left) : right - step * (right - left)
        return CGPoint(x: x, y: 120 + Double(index))
    }

    /// Bare paper in the bottom-right corner: 100 moves 2 pt apart.
    private func cornerPoint(_ index: Int, page: Page) -> CGPoint {
        let row = index / 10
        let column = index % 10
        let across = row % 2 == 0 ? Double(column) : Double(9 - column)
        return CGPoint(x: page.width - 50 + across * 2, y: page.height - 42 + Double(row) * 2)
    }

    private func pageStrokeCount(_ index: Int) -> Int {
        guard let model = notebook?.model, model.pages.indices.contains(index) else { return 0 }
        return editingLayer(model.pages[index]).layer.elements.count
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
                bench.after(0.5) { $0.preparePen() }
            }
            canvas.lastPage(nil)
        }
    }

    // MARK: Files

    private func measureKallio() {
        guard let canvas else { return finish() }
        // The pen's edits must not set off an autosave in the middle of the file timings.
        notebook?.updateChangeCount(.changeCleared)
        let folder = output.deletingLastPathComponent().appendingPathComponent("mac-bench", isDirectory: true)
        let bench = KallioBench(canvas: canvas, folder: folder)
        kallio = bench
        bench.run { [self] values in
            results.set("kallio", values)
            results.set("rss_mb_peak_with_files", Self.peakFootprintMB())
            kallio = nil
            finish()
        }
    }

    private func finish() {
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
