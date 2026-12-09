import AppKit
import QuartzCore
import XoppCore
import XoppKallio

/// The `kallio` object of the benchmark (card 010 rule 11): open, save, compact and `.xopp`
/// import of a 500-page `.kallio`, through the same document calls the app makes. Its files
/// live in `folder`, which is removed afterwards. Times are milliseconds.
final class KallioBench {
    private static let pages = 500
    private static let smallPages = 5
    /// The page that gets the strokes (page 250).
    private static let strokePage = 249
    private static let openRuns = 20
    private static let tileRuns = 5
    private static let saveRuns = 200
    private static let importRuns = 3

    private let canvas: CanvasViewController
    private let folder: URL
    private var values: [String: Any] = [:]
    private var document: NotebookDocument?

    private var big: URL { folder.appendingPathComponent("bench-500.kallio") }
    private var small: URL { folder.appendingPathComponent("bench-5.kallio") }

    private var tiles: [Double] = []
    private var saves: [Double] = []
    private var saveMain: [Double] = []
    private var growth: [Double] = []

    init(canvas: CanvasViewController, folder: URL) {
        self.canvas = canvas
        self.folder = folder
    }

    /// Main thread. `completion` gets the numbers, or what failed under `error`.
    func run(_ completion: @escaping ([String: Any]) -> Void) {
        let done = { [self] in
            canvas.onTilesLanded = nil
            canvas.unload()
            document?.updateChangeCount(.changeCleared)
            document?.close()
            document?.saver.drain()
            document = nil
            try? FileManager.default.removeItem(at: folder)
            completion(values)
        }
        do {
            try prepare()
            try measureOpen()
        } catch {
            values["error"] = String(describing: error)
            return done()
        }
        measureTiles(run: 0) { [self] in
            do {
                let opened = try open(big)
                document = opened
                canvas.load(opened)
            } catch {
                values["error"] = String(describing: error)
                return done()
            }
            measureSave(run: 0) { [self] in
                recordSaves()
                measureCompaction { [self] in
                    do {
                        try measureImport()
                    } catch {
                        values["error"] = String(describing: error)
                    }
                    done()
                }
            }
        }
    }

    private func prepare() throws {
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (url, count) in [(big, Self.pages), (small, Self.smallPages)] {
            _ = try KallioNotebook.create(
                at: url,
                from: milestoneLinedDocument(pageCount: count),
                notebookId: nil,
                input: KallioSaveInput(title: url.lastPathComponent, generator: KallioSaver.generator)
            )
        }
        values["file_bytes_500"] = try size(of: big)
    }

    private func open(_ url: URL) throws -> NotebookDocument {
        try NotebookDocument(contentsOf: url, ofType: NotebookDocument.kallioType)
    }

    private func size(of url: URL) throws -> Int {
        (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    }

    // MARK: Open (T1, T1a, T1b)

    private func measureOpen() throws {
        var manifest: [Double] = []
        for _ in 0..<Self.openRuns {
            let started = CACurrentMediaTime()
            _ = try KallioNotebook.open(big)
            manifest.append(since(started))
        }
        set("manifest_ms", manifest)

        // Open plus the canvas laying the notebook out. Alternating, so both files see the same
        // warm-up.
        var large: [Double] = []
        var few: [Double] = []
        for _ in 0..<Self.openRuns {
            for url in [small, big] {
                canvas.unload()
                let started = CACurrentMediaTime()
                canvas.load(try open(url))
                if url == big { large.append(since(started)) } else { few.append(since(started)) }
            }
        }
        set("open_ms", large)
        set("open_5_pages_ms", few)
        let base = Self.percentile(few, 0.5)
        if base > 0 { values["open_ratio_500_to_5"] = Self.round2(Self.percentile(large, 0.5) / base) }
    }

    // MARK: First tiles (T2)

    private func measureTiles(run: Int, _ completion: @escaping () -> Void) {
        guard run < Self.tileRuns else {
            set("first_tiles_ms", tiles)
            return completion()
        }
        canvas.unload()
        let started = CACurrentMediaTime()
        canvas.onTilesLanded = { [weak self] in
            guard let self,
                  let first = self.canvas.mount.pages(intersecting: self.canvas.visibleRect).first,
                  self.canvas.tilesReady(page: first) else { return }
            self.canvas.onTilesLanded = nil
            self.tiles.append(self.since(started))
            DispatchQueue.main.async { self.measureTiles(run: run + 1, completion) }
        }
        do {
            canvas.load(try open(big))
        } catch {
            values["error"] = String(describing: error)
            canvas.onTilesLanded = nil
            completion()
        }
    }

    // MARK: Save (T6, T6a, T6b)

    private func addStroke(_ number: Int) throws {
        guard let document else { return }
        let y = 40 + Double(number % 140) * 5
        let points = (0..<40).map { step in
            StrokePoint(x: 40 + Double(step) * 12, y: y + Double(step % 5), z: -1)
        }
        let stroke = Stroke(tool: "pen", color: Rgba(r: 20, g: 40, b: 120), width: 1.41, points: points)
        let edit = try insertElements(document.model, pageIndex: Self.strokePage, elements: [.stroke(stroke)])
        document.history.push([edit])
        document.noteEdit()
    }

    private func measureSave(run: Int, _ completion: @escaping () -> Void) {
        guard run < Self.saveRuns, let document else { return completion() }
        do {
            try addStroke(run)
            let before = try size(of: big)
            let started = CACurrentMediaTime()
            var returned = 0.0
            document.save(to: big, ofType: NotebookDocument.kallioType, for: .saveOperation) { [self] error in
                let total = since(started)
                // After the save's own main-thread work has finished.
                DispatchQueue.main.async { [self] in
                    if let error {
                        values["error"] = String(describing: error)
                        return completion()
                    }
                    saves.append(total)
                    saveMain.append(returned + document.saver.lastRecordSeconds * 1000)
                    growth.append(Double(((try? size(of: big)) ?? before) - before))
                    measureSave(run: run + 1, completion)
                }
            }
            // The call returns once the plan is made and the write is queued.
            returned = since(started)
        } catch {
            values["error"] = String(describing: error)
            completion()
        }
    }

    private func recordSaves() {
        values["saves"] = saves.count
        set("save_after_stroke_ms", saves)
        set("save_main_ms", saveMain)
        values["save_bytes_first"] = Int(growth.first ?? 0)
        values["save_bytes_p95"] = Int(Self.percentile(growth, 0.95))
        values["save_bytes_max"] = Int(growth.max() ?? 0)
    }

    // MARK: Compaction (T11)

    /// Compacts the file the saves grew, with a save asked for straight away.
    private func measureCompaction(_ completion: @escaping () -> Void) {
        guard let document else { return completion() }
        do {
            values["bytes_before_compaction"] = try size(of: big)
            var waiting = 2
            let step = { [self] in
                waiting -= 1
                guard waiting == 0 else { return }
                values["compact_ms"] = Self.round2(document.saver.lastCompactSeconds * 1000)
                values["bytes_after_compaction"] = (try? size(of: big)) ?? 0
                completion()
            }
            document.compact(force: true) { [self] compacted in
                values["compacted"] = compacted
                step()
            }
            try addStroke(Self.saveRuns)
            let started = CACurrentMediaTime()
            document.save(to: big, ofType: NotebookDocument.kallioType, for: .saveOperation) { [self] error in
                if let error { values["error"] = String(describing: error) }
                values["save_during_compaction_ms"] = Self.round2(since(started))
                DispatchQueue.main.async { step() }
            }
        } catch {
            values["error"] = String(describing: error)
            completion()
        }
    }

    // MARK: Import (T10)

    private func measureImport() throws {
        let xopp = folder.appendingPathComponent("import.xopp")
        try XoppCore.write(milestoneLinedDocument(pageCount: Self.pages)).write(to: xopp)
        var times: [Double] = []
        for run in 0..<Self.importRuns {
            canvas.unload()
            let target = folder.appendingPathComponent("imported-\(run).kallio")
            let started = CACurrentMediaTime()
            let imported = try NotebookDocument(importingXopp: xopp)
            try imported.writeSafely(to: target, ofType: NotebookDocument.kallioType, for: .saveAsOperation)
            canvas.load(try open(target))
            times.append(since(started))
        }
        set("import_xopp_500_ms", times)
    }

    // MARK: Numbers

    private func since(_ started: CFTimeInterval) -> Double {
        (CACurrentMediaTime() - started) * 1000
    }

    /// `<key>` is the 95th percentile, `<key>_p50` the median.
    private func set(_ key: String, _ samples: [Double]) {
        values[key] = Self.round2(Self.percentile(samples, 0.95))
        values["\(key)_p50"] = Self.round2(Self.percentile(samples, 0.5))
    }

    private static func percentile(_ values: [Double], _ fraction: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[Int((Double(sorted.count - 1) * fraction).rounded())]
    }

    private static func round2(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }
}
