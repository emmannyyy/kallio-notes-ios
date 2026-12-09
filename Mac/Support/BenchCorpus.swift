import AppKit
import QuartzCore
import XoppCore
import XoppKallio
import XoppRender

/// The `-kallioBenchCorpus <corpusDir> <out.json>` launch argument: the official benchmark of
/// `kallio-qa/specs/performance-targets.md`, run over the conformance corpus
/// (`specs/kallio-corpus/bench`) in a real 1440×900 window of the app.
///
/// The corpus files are copied into a temporary folder first: T6 appends a stroke to
/// `bench-500` and T11 compacts it, and the source corpus must never change. The folder (and
/// the extracted-PDF cache) is removed before the app quits.
enum BenchCorpus {
    private static var run: BenchCorpusRun?

    static func runIfRequested() {
        guard let request = LaunchArgs.benchCorpus else { return }
        let runner = BenchCorpusRun(
            corpus: URL(fileURLWithPath: request.directory, isDirectory: true),
            output: URL(fileURLWithPath: request.output)
        )
        run = runner
        runner.start()
    }
}

final class BenchCorpusRun {
    private static let watchdogSeconds = 600.0
    private static let windowSize = NSSize(width: 1440, height: 900)
    /// The scroll benches: pages scrolled down and back, at 8,000 zoom-1 points a second.
    private static let scrollPages500 = 100
    private static let scrollPagesPDF = 50
    private static let scrollSpeed = 8000.0
    private static let manifestRuns = 20
    private static let openRuns = 10
    private static let tileRuns = 3
    private static let penSamples = 2400
    private static let penRate = 240.0
    private static let penBudgetMs = 1000.0 / 240
    private static let saveRuns = 20

    private let corpus: URL
    private let output: URL
    private let results: BenchResults
    private let folder: URL

    private var windowController: EditorWindowController?
    private var activity: NSObjectProtocol?
    private var previousPdfCacheRoot: URL?

    private var canvas: CanvasViewController? {
        windowController?.editorViewController.canvasViewController
    }

    private var state: EditorState? {
        windowController?.editorViewController.state
    }

    private var big: URL { folder.appendingPathComponent("bench-500.kallio") }
    private var pdf: URL { folder.appendingPathComponent("bench-pdf-300.kallio") }
    private var dense: URL { folder.appendingPathComponent("bench-dense.kallio") }
    private var images: URL { folder.appendingPathComponent("bench-images.kallio") }
    private var small: URL { folder.appendingPathComponent("bench-5.kallio") }

    // Scroll frames, one bench at a time.
    private var deltas: [Double] = []
    private var work: [Double] = []
    private var blankFrames = 0
    private var timerFrames = 0
    private var lastTimestamp: CFTimeInterval?
    private var position = 0.0
    private var top = 0.0
    private var bottom = 0.0
    private var direction = 1.0
    private var scrollStarted: CFTimeInterval = 0

    /// The 240 Hz pen of T4a.
    private var penLocations: [NSPoint] = []
    private var penTimestamp: TimeInterval = 0
    private var penWork: [Double] = []
    private var penWait: [Double] = []

    init(corpus: URL, output: URL) {
        self.corpus = corpus
        self.output = output
        self.results = BenchResults(output: output)
        self.folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("kallio-bench-corpus-" + UUID().uuidString, isDirectory: true)
    }

    // MARK: - Setup

    func start() {
        // App Nap would slow the timers of an app that is not in front.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .latencyCritical],
            reason: "Kallio corpus benchmark"
        )
        // Off the main thread, so a stuck main thread still ends the run and writes the numbers.
        let results = self.results
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + Self.watchdogSeconds) {
            results.set("watchdog", true)
            results.write()
            exit(0)
        }
        guard prepare() else { return finish() }
        describe()
        guard startWindow() else { return finish() }
        after(0.5) { $0.measureManifestOpen() }
    }

    private func prepare() -> Bool {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let bench = corpus.appendingPathComponent("bench", isDirectory: true)
            for name in ["bench-500", "bench-pdf-300", "bench-dense", "bench-images"] {
                let source = bench.appendingPathComponent("\(name).kallio")
                guard FileManager.default.fileExists(atPath: source.path) else {
                    results.set("error", "missing \(source.path)")
                    return false
                }
                try FileManager.default.copyItem(at: source, to: folder.appendingPathComponent("\(name).kallio"))
            }
            // T1b's control: the same shape in five pages, made by the app's own writer.
            _ = try KallioNotebook.create(
                at: small,
                from: milestoneLinedDocument(pageCount: 5),
                notebookId: nil,
                input: KallioSaveInput(title: "Benchmark 5", generator: KallioSaver.generator)
            )
            // The extracted PDFs of the copy belong beside it, not in the user's caches.
            previousPdfCacheRoot = NotebookDocument.pdfCacheRoot
            NotebookDocument.pdfCacheRoot = folder.appendingPathComponent("pdf-cache", isDirectory: true)
            // Warm the extraction cache once, as opening the notebook a second time would.
            if let document = try? openDocument(pdf) {
                _ = try? document.requiredPDFURL()
                document.updateChangeCount(.changeCleared)
                document.close()
            }
            results.set("corpus", [
                "bench-500": fileSize(big),
                "bench-pdf-300": fileSize(pdf),
                "bench-dense": fileSize(dense),
                "bench-images": fileSize(images),
            ] as [String: Any])
            return true
        } catch {
            results.set("error", String(describing: error))
            return false
        }
    }

    private func describe() {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var model = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &model, &size, nil, 0)
        results.set("model", String(cString: model))
        results.set("os", ProcessInfo.processInfo.operatingSystemVersionString)
        #if DEBUG
        results.set("configuration", "Debug")
        #else
        results.set("configuration", "Release")
        #endif
    }

    private func startWindow() -> Bool {
        let controller = EditorWindowController()
        windowController = controller
        guard let window = controller.window else { return false }
        window.setFrameAutosaveName("")
        window.tabbingMode = .disallowed
        controller.notesItem.isCollapsed = true
        let origin = NSScreen.main?.visibleFrame.origin ?? .zero
        window.setFrame(
            NSRect(x: origin.x, y: origin.y, width: Self.windowSize.width, height: Self.windowSize.height),
            display: true
        )
        NSApp.setActivationPolicy(.regular)
        window.orderFrontRegardless()
        window.layoutIfNeeded()
        results.set("backing_scale", Double(window.backingScaleFactor))
        results.set("refresh_hz", window.screen?.maximumFramesPerSecond ?? 0)
        let view = canvas?.scrollView.frame.size ?? .zero
        results.set("viewport", "\(Int(view.width))x\(Int(view.height))")
        return true
    }

    private func after(_ seconds: Double, _ body: @escaping (BenchCorpusRun) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [self] in body(self) }
    }

    // MARK: - T1, T1a, T1b

    private func measureManifestOpen() {
        var samples: [Double] = []
        for _ in 0..<Self.manifestRuns {
            let started = CACurrentMediaTime()
            _ = try? KallioNotebook.open(big)
            samples.append(since(started))
        }
        results.set("T1a", [
            "manifest_open_ms_p50": Self.round2(Self.percentile(samples, 0.5)),
            "manifest_open_ms_p95": Self.round2(Self.percentile(samples, 0.95)),
            "samples": samples.count,
        ] as [String: Any])
        measureAppOpen()
    }

    /// Opening the document and laying its pages out, the way a tap in the library does.
    private func measureAppOpen() {
        var large: [Double] = []
        var few: [Double] = []
        for _ in 0..<Self.openRuns {
            for (url, isBig) in [(small, false), (big, true)] {
                guard let canvas else { return finish() }
                canvas.unload()
                let started = CACurrentMediaTime()
                guard let document = try? openDocument(url) else { continue }
                canvas.load(document)
                let elapsed = since(started)
                closeDocument(document)
                if isBig { large.append(elapsed) } else { few.append(elapsed) }
            }
        }
        let largeP50 = Self.percentile(large, 0.5)
        let fewP50 = Self.percentile(few, 0.5)
        results.set("T1", [
            "open_ms_p50": Self.round2(largeP50),
            "open_ms_p95": Self.round2(Self.percentile(large, 0.95)),
            "open_5_pages_ms_p50": Self.round2(fewP50),
            "target_ms": 250,
        ] as [String: Any])
        results.set("T1b", [
            "ratio": Self.round2(largeP50 / max(fewP50, 0.001)),
            "target": 1.3,
        ] as [String: Any])
        measureFirstTiles()
    }

    // MARK: - T2

    private var tileBenchQueue: [(key: String, url: URL, waitForPDF: Bool)] = []
    private var tileBenchIndex = 0
    private var tileBenchRun = 0
    private var tileBenchSamples: [Double] = []
    private var tileBenchValues: [String: Any] = [:]

    private func measureFirstTiles() {
        tileBenchQueue = [("bench-500", big, false), ("bench-pdf-300", pdf, true)]
        tileBenchIndex = 0
        tileBenchValues = [:]
        startTileBench()
    }

    private func startTileBench() {
        guard tileBenchIndex < tileBenchQueue.count else {
            results.set("T2", tileBenchValues)
            measureScrollBench(url: big, pages: Self.scrollPages500, key: "bench-500", waitForPDF: false) {
                $0.measureScrollBench(
                    url: $0.pdf, pages: Self.scrollPagesPDF, key: "bench-pdf-300", waitForPDF: true
                ) { $0.measurePen() }
            }
            return
        }
        tileBenchRun = 0
        tileBenchSamples = []
        runTileBench()
    }

    /// Opens the notebook and times it to the first frame whose visible tiles of page 1 are final.
    /// A PDF notebook must also have its embedded PDF, or its tiles are sharp white paper.
    private func runTileBench() {
        let item = tileBenchQueue[tileBenchIndex]
        guard tileBenchRun < Self.tileRuns else {
            tileBenchValues[item.key] = [
                "first_tiles_ms_p50": Self.round2(Self.percentile(tileBenchSamples, 0.5)),
                "first_tiles_ms_p95": Self.round2(Self.percentile(tileBenchSamples, 0.95)),
                "samples": tileBenchSamples.count,
                "target_ms": 400,
            ] as [String: Any]
            print("CORPUS_BENCH T2 \(item.key) p50=\(Self.round2(Self.percentile(tileBenchSamples, 0.5)))ms")
            fflush(stdout)
            tileBenchIndex += 1
            startTileBench()
            return
        }
        tileBenchRun += 1
        guard let document = loadDocument(item.url, waitForPDF: item.waitForPDF) else {
            results.set("T2_error", "could not open \(item.url.lastPathComponent)")
            print("CORPUS_BENCH T2 open failed \(item.url.lastPathComponent)")
            fflush(stdout)
            DispatchQueue.main.async { [weak self] in self?.runTileBench() }
            return
        }
        let opened = CACurrentMediaTime()
        awaitFirstTiles(waitForPDF: item.waitForPDF, deadline: opened + 30) { [self] ready in
            if ready {
                tileBenchSamples.append(since(opened))
            } else {
                results.set("T2_error", "\(item.key) page 1 never sharp")
                print("CORPUS_BENCH T2 timeout \(item.key)")
                fflush(stdout)
            }
            closeDocument(document)
            DispatchQueue.main.async { [weak self] in self?.runTileBench() }
        }
    }

    /// T2: the page's visible tiles only. Previews and margin tiles are not part of "page 1 sharp".
    private func awaitFirstTiles(
        waitForPDF: Bool,
        deadline: CFTimeInterval,
        _ body: @escaping (Bool) -> Void
    ) {
        if firstPageSharp(waitForPDF: waitForPDF) {
            body(true)
            return
        }
        guard CACurrentMediaTime() < deadline else {
            body(false)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.002) { [weak self] in
            self?.awaitFirstTiles(waitForPDF: waitForPDF, deadline: deadline, body)
        }
    }

    private func firstPageSharp(waitForPDF: Bool) -> Bool {
        guard let canvas, let notebook = canvas.notebook, !notebook.model.pages.isEmpty else { return false }
        if waitForPDF, canvas.rasterizer.pdfDocument == nil { return false }
        let first = canvas.mount.pages(intersecting: canvas.visibleRect).first ?? 0
        return canvas.tilesReady(page: first)
    }

    private func pageTilesReady(waitForPDF: Bool) -> Bool {
        guard let canvas, let notebook = canvas.notebook, !notebook.model.pages.isEmpty else { return false }
        if waitForPDF, canvas.rasterizer.pdfDocument == nil { return false }
        let first = canvas.mount.pages(intersecting: canvas.visibleRect).first ?? 0
        return canvas.tilesReady(page: first)
    }

    // MARK: - T3 scroll

    private func measureScrollBench(
        url: URL,
        pages: Int,
        key: String,
        waitForPDF: Bool,
        _ completion: @escaping (BenchCorpusRun) -> Void
    ) {
        guard let canvas, let document = loadDocument(url, waitForPDF: waitForPDF) else {
            return completion(self)
        }
        awaitTiles(waitForPDF: waitForPDF, deadline: CACurrentMediaTime() + 30) { [self] ready in
            guard ready, canvas.mount.placements.count > pages else {
                results.set("T3_error", "\(key) did not settle")
                closeDocument(document)
                return completion(self)
            }
            canvas.firstPage(nil)
            top = Double(canvas.visibleRect.minY)
            position = top
            bottom = top + canvas.mount.placements[pages].y - canvas.mount.placements[0].y
            direction = 1
            deltas = []
            work = []
            blankFrames = 0
            timerFrames = 0
            lastTimestamp = nil
            scrollStarted = CACurrentMediaTime()
            canvas.onFrameStart = { [weak self] timestamp in self?.scrollStep(timestamp) }
            canvas.onFrameEnd = { [weak self] _, seconds in self?.frameDone(seconds, key: key, document: document, completion: completion) }
            canvas.ticker.start()
        }
    }

    /// The first frame whose visible page-1 tiles are final: no margin tiles, no idle wait.
    private func awaitFirstPage(
        waitForPDF: Bool,
        deadline: CFTimeInterval,
        _ body: @escaping (Bool) -> Void
    ) {
        if pageTilesReady(waitForPDF: waitForPDF) {
            body(true)
            return
        }
        guard CACurrentMediaTime() < deadline else {
            body(false)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.005) { [weak self] in
            self?.awaitFirstPage(waitForPDF: waitForPDF, deadline: deadline, body)
        }
    }

    private func awaitTiles(
        waitForPDF: Bool,
        deadline: CFTimeInterval,
        _ body: @escaping (Bool) -> Void
    ) {
        if pageTilesReady(waitForPDF: waitForPDF), canvas?.rasterizer.isIdle == true {
            body(true)
            return
        }
        guard CACurrentMediaTime() < deadline else {
            body(false)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
            self?.awaitTiles(waitForPDF: waitForPDF, deadline: deadline, body)
        }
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

    private func frameDone(
        _ seconds: Double,
        key: String,
        document: NotebookDocument,
        completion: @escaping (BenchCorpusRun) -> Void
    ) {
        guard let canvas else { return }
        work.append(seconds * 1000)
        if canvas.blankVisiblePageCount() > 0 { blankFrames += 1 }
        guard direction == 0 else { return }
        canvas.onFrameStart = nil
        canvas.onFrameEnd = nil
        canvas.ticker.stop()
        let values: [String: Any] = [
            "frames": work.count,
            "seconds": Self.round2(CACurrentMediaTime() - scrollStarted),
            "work_p50_ms": Self.round2(Self.percentile(work, 0.5)),
            "work_p95_ms": Self.round2(Self.percentile(work, 0.95)),
            "work_max_ms": Self.round2(work.max() ?? 0),
            "frame_delta_p95_ms": Self.round2(Self.percentile(deltas, 0.95)),
            "hitches_over_16_7": deltas.filter { $0 > 16.7 }.count,
            "frames_over_100_ms": deltas.filter { $0 > 100 }.count,
            "blank_page_frames": blankFrames,
            "timer_frames": timerFrames,
        ]
        mergeScroll(key: key, values: values)
        print("CORPUS_BENCH T3 \(key) frame_p95=\(Self.round2(Self.percentile(deltas, 0.95)))ms frames>100=\(deltas.filter { $0 > 100 }.count)")
        fflush(stdout)
        closeDocument(document)
        completion(self)
    }

    private var scrollValues: [String: Any] = [:]

    private func mergeScroll(key: String, values: [String: Any]) {
        scrollValues[key] = values
        results.set("T3", scrollValues)
    }

    // MARK: - T4a pen

    private func measurePen() {
        guard let canvas, let document = loadDocument(dense, waitForPDF: false) else { return measureErase() }
        awaitTiles(waitForPDF: false, deadline: CACurrentMediaTime() + 30) { [self] ready in
            guard ready, canvas.ink != nil, canvas.wetView != nil else {
                results.set("T4a_error", "bench-dense did not settle")
                closeDocument(document)
                return measureErase()
            }
            state?.tool = .pen
            let frame = canvas.pageFrame(0)
            penLocations = (0..<Self.penSamples).map { index in
                let t = Double(index) / Double(Self.penSamples - 1)
                let point = NSPoint(
                    x: frame.minX + 80 + 380 * t,
                    y: frame.minY + 140 + 260 * t + 50 * sin(2 * .pi * t)
                )
                return canvas.documentView.convert(point, to: nil)
            }
            penWork = []
            penWait = []
            penWork.reserveCapacity(Self.penSamples)
            penWait.reserveCapacity(Self.penSamples)
            penTimestamp = ProcessInfo.processInfo.systemUptime
            let first = CACurrentMediaTime() + 0.1
            DispatchQueue.global(qos: .userInteractive).async { [self] in
                for index in 0..<Self.penSamples {
                    let due = first + Double(index) / Self.penRate
                    let early = due - CACurrentMediaTime()
                    if early > 0 { Thread.sleep(forTimeInterval: early) }
                    DispatchQueue.main.async { self.penEvent(index, due: due) }
                }
            }
        }
    }

    private func penEvent(_ index: Int, due: CFTimeInterval) {
        guard let canvas, let ink = canvas.ink, let wet = canvas.wetView else { return }
        let last = index == Self.penSamples - 1
        let began = CACurrentMediaTime()
        _ = ink.feed(
            locationInWindow: penLocations[index],
            timestamp: penTimestamp + Double(index) / Self.penRate,
            pointer: .pen,
            pressure: last ? 0 : 0.6,
            phase: index == 0 ? .down : (last ? .up : .move)
        )
        wet.displayIfNeeded()
        let ended = CACurrentMediaTime()
        let wait = max(0, (began - due) * 1000)
        penWait.append(wait)
        if last {
            // The up event commits the stroke; its own time is not a sample.
            awaitPenCommit(deadline: CACurrentMediaTime() + 20)
            return
        }
        penWork.append((ended - began) * 1000)
    }

    /// Waits for the stroke's tiles and the wet layer to clear, then writes T4a.
    private func awaitPenCommit(deadline: CFTimeInterval) {
        guard let canvas, let wet = canvas.wetView else { return }
        if (!wet.hasInk && canvas.tilesReady(page: 0)) || CACurrentMediaTime() >= deadline {
            let overBudget = zip(penWork, penWait.prefix(penWork.count))
                .filter { $0.0 > Self.penBudgetMs || $0.1 > Self.penBudgetMs }
                .count
            results.set("T4a", [
                "samples": Self.penSamples,
                "dropped": overBudget,
                "event_p50_ms": Self.round2(Self.percentile(penWork, 0.5)),
                "event_p99_ms": Self.round2(Self.percentile(penWork, 0.99)),
                "event_max_ms": Self.round2(penWork.max() ?? 0),
                "delivery_wait_p95_ms": Self.round2(Self.percentile(Array(penWait.dropLast()), 0.95)),
                "budget_ms": Self.round2(Self.penBudgetMs),
            ] as [String: Any])
            print("CORPUS_BENCH T4a events=\(Self.penSamples) dropped=\(overBudget) p99=\(Self.round2(Self.percentile(penWork, 0.99)))ms")
            fflush(stdout)
            if let document = canvas.notebook { closeDocument(document) }
            measureErase()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in
            self?.awaitPenCommit(deadline: deadline)
        }
    }

    // MARK: - T5 erase

    private func measureErase() {
        guard let canvas, canvas.eraser != nil, let state,
              let document = loadDocument(dense, waitForPDF: false) else {
            results.set("T5_error", "no eraser")
            return measureExport()
        }
        awaitTiles(waitForPDF: false, deadline: CACurrentMediaTime() + 30) { [self] ready in
            guard ready, let model = canvas.notebook?.model else {
                results.set("T5_error", "bench-dense did not settle")
                closeDocument(document)
                return measureExport()
            }
            let page = model.pages[0]
            page.load()
            let savedMode = state.eraserMode
            let scrub = (0..<600).map { erasePoint($0, page: page) }
            let corner = cornerPoints(in: page)
            var values: [String: Any] = ["moves": 600, "corner_moves": corner.count]
            var all: [Double] = []
            var changed: [Int] = []

            state.eraserMode = .stroke
            let whole = eraseRun(page: 0, points: scrub)
            values["stroke_p95_ms"] = Self.round2(Self.percentile(whole.times, 0.95))
            values["stroke_changed"] = whole.changed
            changed.append(whole.changed)
            all.append(contentsOf: whole.times)
            canvas.ink?.undo()

            state.eraserMode = .standard
            let split = eraseRun(page: 0, points: scrub)
            values["standard_p95_ms"] = Self.round2(Self.percentile(split.times, 0.95))
            values["standard_changed"] = split.changed
            changed.append(split.changed)
            all.append(contentsOf: split.times)
            canvas.ink?.undo()

            let quiet = eraseRun(page: 0, points: corner)
            values["corner_p95_ms"] = Self.round2(Self.percentile(quiet.times, 0.95))
            values["corner_changed"] = quiet.changed
            all.append(contentsOf: quiet.times)
            values["max_ms"] = Self.round2(all.max() ?? 0)
            if changed.contains(0) { values["error"] = "a run erased nothing" }
            state.eraserMode = savedMode
            results.set("T5", values)
            print("CORPUS_BENCH T5 stroke_p95=\(values["stroke_p95_ms"] ?? 0) standard_p95=\(values["standard_p95_ms"] ?? 0) corner_p95=\(values["corner_p95_ms"] ?? 0)")
            fflush(stdout)
            closeDocument(document)
            measureExport()
        }
    }

    private func eraseRun(page: Int, points: [CGPoint]) -> (times: [Double], changed: Int) {
        guard let eraser = canvas?.eraser, let first = points.first,
              let model = canvas?.notebook?.model, model.pages.indices.contains(page) else {
            return ([], 0)
        }
        let before = strokeCount(model.pages[page])
        var times: [Double] = []
        times.reserveCapacity(points.count)
        _ = eraser.feed(page: page, points: [first], phase: .down, pointer: .eraser)
        for point in points.dropFirst() {
            let started = CACurrentMediaTime()
            _ = eraser.feed(page: page, points: [point], phase: .move, pointer: .eraser)
            times.append(since(started))
        }
        _ = eraser.feed(page: page, points: [], phase: .up, pointer: .eraser)
        return (times, abs(strokeCount(model.pages[page]) - before))
    }

    private func strokeCount(_ page: Page) -> Int {
        page.layers.reduce(0) { count, layer in count + layer.elements.count }
    }

    /// The scrub path: 2 pt apart, sweeping the page and coming back.
    private func erasePoint(_ index: Int, page: Page) -> CGPoint {
        let perPass = 300
        let step = Double(index % perPass) / Double(perPass - 1)
        let forward = (index / perPass) % 2 == 0
        let left = 40.0
        let right = page.width - 40
        let x = forward ? left + step * (right - left) : right - step * (right - left)
        return CGPoint(x: x, y: 120 + Double(index % 140))
    }

    /// A verified ink-free corner: the eraser's spatial index must reject it before any point.
    private func cornerPoints(in page: Page) -> [CGPoint] {
        var boxes: [PointBounds] = []
        for layer in page.layers {
            for case .stroke(let stroke) in layer.elements {
                if let box = strokePointBounds(stroke) { boxes.append(box) }
            }
        }
        func clear(_ x: Double, _ y: Double) -> Bool {
            !boxes.contains { box in
                x >= box.minX - 32 && x <= box.maxX + 32 && y >= box.minY - 32 && y <= box.maxY + 32
            }
        }
        let corners = [
            (8.0, 8.0),
            (page.width - 8, 8.0),
            (8.0, page.height - 8),
            (page.width - 8, page.height - 8),
        ]
        var origin = corners.first { clear($0.0, $0.1) }
        if origin == nil {
            origin = (
                (boxes.map(\.maxX).max() ?? 0) + 64,
                (boxes.map(\.maxY).max() ?? 0) + 64
            )
        }
        let (x, y) = origin ?? (8.0, 8.0)
        return (0..<100).map { index in
            CGPoint(x: x + Double(index % 10) * 2, y: y + Double(index / 10) * 2)
        }
    }

    // MARK: - T7 PDF export

    private func measureExport() {
        guard let document = try? openDocument(pdf) else {
            results.set("T7_error", "bench-pdf-300 did not open")
            return measureSaves()
        }
        let model = document.model
        guard let pdfURL = try? document.requiredPDFURL(),
              let handle = try? PdfDocumentHandle(url: pdfURL) else {
            results.set("T7_error", "no PDF for bench-pdf-300")
            closeDocument(document)
            return measureSaves()
        }
        let pages = Array(model.pages.prefix(100))
        let slice = XoppDocument(
            creator: model.creator,
            fileversion: model.fileversion,
            title: model.title,
            pages: pages,
            xml: model.xml
        )
        let started = CACurrentMediaTime()
        let data = PdfExporter.makePDF(
            document: slice,
            pdf: handle,
            cache: ImageCache(),
            assets: PdfAssetBag()
        )
        let seconds = since(started) / 1000
        results.set("T7", [
            "export_100_pages_s": Self.round2(seconds),
            "bytes": data.count,
            "target_s": 8,
        ] as [String: Any])
        print("CORPUS_BENCH T7 export_100=\(Self.round2(seconds))s bytes=\(data.count)")
        fflush(stdout)
        closeDocument(document)
        measureSaves()
    }

    // MARK: - T6, T11 saves and compaction

    private func measureSaves() {
        guard let canvas, let document = try? openDocument(big),
              let notebook = document.kallioNotebook else {
            results.set("T6_error", "bench-500 did not open")
            return measureMemory()
        }
        canvas.unload()
        canvas.load(document)
        let input = KallioSaveInput(
            title: notebook.title,
            bookmarks: notebook.bookmarks,
            generator: KallioSaver.generator
        )
        var planTimes: [Double] = []
        var totals: [Double] = []
        var bytes: [Double] = []
        let strokePage = 250
        for run in 0..<Self.saveRuns {
            let y = 60 + Double(run % 20) * 12
            let stroke = Stroke(
                tool: "pen",
                color: Rgba(r: 0x1f, g: 0x2a, b: 0x44),
                width: 1.4,
                points: [
                    StrokePoint(x: 60 + Double(run) * 2, y: y, z: noPressure),
                    StrokePoint(x: 84 + Double(run) * 2, y: y + 8, z: noPressure),
                ]
            )
            guard let edit = try? insertStroke(document.model, pageIndex: strokePage, stroke: stroke) else { continue }
            document.history.push([edit])
            document.noteEdit()
            let before = fileSize(big)
            let planned = CACurrentMediaTime()
            guard let plan = try? notebook.planSave(input) else { continue }
            let planMs = since(planned)
            let writeStarted = CACurrentMediaTime()
            guard let result = try? plan.write() else { continue }
            let total = planMs + since(writeStarted)
            notebook.didSave(result, plan: plan)
            planTimes.append(planMs)
            totals.append(total)
            bytes.append(Double(fileSize(big) - before))
        }
        results.set("T6", [
            "saves": totals.count,
            "save_after_stroke_ms_p50": Self.round2(Self.percentile(totals, 0.5)),
            "save_after_stroke_ms_p95": Self.round2(Self.percentile(totals, 0.95)),
            "target_ms": 50,
        ] as [String: Any])
        results.set("T6a", [
            "save_main_ms_p50": Self.round2(Self.percentile(planTimes, 0.5)),
            "save_main_ms_p95": Self.round2(Self.percentile(planTimes, 0.95)),
            "target_ms": 4,
        ] as [String: Any])
        results.set("T6b", [
            "bytes_p50": Int(Self.percentile(bytes, 0.5)),
            "bytes_max": Int(bytes.max() ?? 0),
            "target_bytes": 262_144,
        ] as [String: Any])
        print("CORPUS_BENCH T6 p95=\(Self.round2(Self.percentile(totals, 0.95)))ms main_p95=\(Self.round2(Self.percentile(planTimes, 0.95)))ms bytes_max=\(Int(bytes.max() ?? 0))")
        fflush(stdout)
        measureCompaction(document: document, completion: { [self] in
            measureMemory()
        })
    }

    /// T11: a save asked for while the 500-page file is being compacted in the background.
    private func measureCompaction(document: NotebookDocument, completion: @escaping () -> Void) {
        var values: [String: Any] = [:]
        values["bytes_before_compaction"] = fileSize(big)
        var waiting = 2
        let step = { [self] in
            waiting -= 1
            guard waiting == 0 else { return }
            values["bytes_after_compaction"] = fileSize(big)
            results.set("T11", values)
            print("CORPUS_BENCH T11 compact_ms=\(values["compact_ms"] ?? 0) save_during=\(values["save_during_compaction_ms"] ?? 0)")
            fflush(stdout)
            closeDocument(document)
            completion()
        }
        document.compact(force: true) { [self] compacted in
            values["compacted"] = compacted
            values["compact_ms"] = Self.round2(document.saver.lastCompactSeconds * 1000)
            DispatchQueue.main.async { step() }
        }
        // A save milliseconds after the compaction is asked for is a save during it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [self] in
            let stroke = Stroke(
                tool: "pen",
                color: Rgba(r: 0x1f, g: 0x2a, b: 0x44),
                width: 1.4,
                points: [
                    StrokePoint(x: 70, y: 300, z: noPressure),
                    StrokePoint(x: 94, y: 308, z: noPressure),
                ]
            )
            if let edit = try? insertStroke(document.model, pageIndex: 250, stroke: stroke) {
                document.history.push([edit])
                document.noteEdit()
            }
            let started = CACurrentMediaTime()
            document.save(to: big, ofType: NotebookDocument.kallioType, for: .saveOperation) { [self] error in
                if let error { values["error"] = String(describing: error) }
                values["save_during_compaction_ms"] = Self.round2(since(started))
                DispatchQueue.main.async { step() }
            }
        }
    }

    // MARK: - T8 memory

    private func measureMemory() {
        var values: [String: Any] = [:]
        values["after_scroll_500_mb"] = Self.peakFootprintMB()
        guard let canvas, let document = try? openDocument(images) else {
            values["rss_mb_peak"] = Self.peakFootprintMB()
            results.set("T8", values)
            return finalize()
        }
        canvas.unload()
        canvas.load(document)
        awaitTiles(waitForPDF: false, deadline: CACurrentMediaTime() + 30) { [self] ready in
            values["images_open"] = ready
            values["rss_mb_peak"] = Self.peakFootprintMB()
            values["target_mb"] = 700
            results.set("T8", values)
            print("CORPUS_BENCH T8 peak=\(values["rss_mb_peak"] ?? 0)MB")
            fflush(stdout)
            closeDocument(document)
            finalize()
        }
    }

    // MARK: - Finish

    private func finalize() {
        if let canvas { results.set("tile_renders", canvas.counters.snapshot.tileRenders) }
        results.write()
        cleanUp()
        fflush(stdout)
        exit(0)
    }

    private func finish() {
        results.write()
        cleanUp()
        fflush(stdout)
        exit(0)
    }

    private func cleanUp() {
        for document in NSDocumentController.shared.documents {
            document.updateChangeCount(.changeCleared)
            document.close()
        }
        if let previousPdfCacheRoot { NotebookDocument.pdfCacheRoot = previousPdfCacheRoot }
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - Helpers

    private func openDocument(_ url: URL) throws -> NotebookDocument {
        try NotebookDocument(contentsOf: url, ofType: NotebookDocument.kallioType)
    }

    /// Opens a notebook (embedded PDF included) and shows it. A document without a window
    /// controller is not told when its PDF finishes extracting, so a PDF notebook is extracted
    /// here (from the run's cache) and the canvas is told before the tiles are planned.
    private func loadDocument(_ url: URL, waitForPDF: Bool) -> NotebookDocument? {
        guard let canvas, let document = try? openDocument(url) else { return nil }
        if waitForPDF { _ = try? document.requiredPDFURL() }
        canvas.load(document)
        if waitForPDF { canvas.pdfDidChange() }
        return document
    }

    private func closeDocument(_ document: NotebookDocument) {
        canvas?.unload()
        document.updateChangeCount(.changeCleared)
        document.close()
    }

    private func fileSize(_ url: URL) -> Int {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    }

    private func since(_ started: CFTimeInterval) -> Double {
        (CACurrentMediaTime() - started) * 1000
    }

    private static func percentile(_ values: [Double], _ fraction: Double) -> Double {
        let finite = values.filter(\.isFinite)
        guard !finite.isEmpty else { return 0 }
        let sorted = finite.sorted()
        return sorted[Int((Double(sorted.count - 1) * fraction).rounded())]
    }

    private static func round2(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    private static func peakFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return 0 }
        return round2(Double(info.ledger_phys_footprint_peak) / 1_048_576)
    }
}
