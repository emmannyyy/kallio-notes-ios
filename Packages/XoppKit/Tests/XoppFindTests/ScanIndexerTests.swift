import XCTest
import XoppRender
@testable import XoppFind

/// The scan indexer's scheduling and cache, with a fake recogniser.
final class ScanIndexerTests: XCTestCase {
    private var directory: URL!
    private var url: URL!
    private var cache: URL!
    private var scheduler: FakeInkScheduler!
    private var recognizer: FakeInkRecognizer!
    private var progress: [[Int]] = []

    override func setUpWithError() throws {
        directory = try temporaryDirectory()
        cache = directory.appendingPathComponent("Caches/FindIndex/pdf")
        url = directory.appendingPathComponent("mixed.pdf")
        // Scans on pages 1, 2, 4 and 5; real text on 0 and 3.
        let text = TestPage.text(scanLines)
        let scan = TestPage.scan([])
        try writePdf([text, scan, scan, text, scan, scan], to: url)
        scheduler = FakeInkScheduler()
        recognizer = FakeInkRecognizer()
        progress = []
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func indexer(hash: String = "abc123") -> ScanIndexer {
        let indexer = ScanIndexer(pdfHash: hash, directory: cache, recognizer: recognizer, scheduler: scheduler)
        indexer.onProgress = { [weak self] done, total in
            XCTAssertTrue(Thread.isMainThread)
            self?.progress.append([done, total])
        }
        return indexer
    }

    private var store: InkIndexStore { InkIndexStore(directory: cache, notebookID: "abc123") }

    private func stored() -> [String] {
        store.load(engine: "fake-1", langs: ["en-US"]).pages.keys.sorted()
    }

    private func waitUntil(_ condition: @escaping () -> Bool, file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(10)
        while !condition() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
        XCTAssertTrue(condition(), "timed out", file: file, line: line)
    }

    private func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }

    func testReadsOnlyScannedPagesNearestFirstAndCachesThem() {
        let indexer = indexer()
        var order: [Int] = []
        indexer.onProgress = { [weak self] done, total in
            self?.progress.append([done, total])
            for page in 0..<6 where indexer.entry(forPage: page) != nil && !order.contains(page) {
                order.append(page)
            }
        }
        indexer.start(url: url, visible: 4)
        waitUntil { self.progress.last == [4, 4] }
        XCTAssertEqual(progress.first, [0, 4])
        XCTAssertEqual(indexer.scannedPages, [1, 2, 4, 5])
        XCTAssertEqual(order, [4, 5, 2, 1])
        XCTAssertEqual(recognizer.calls, 4)
        indexer.flush()
        XCTAssertEqual(stored(), ["abc123#1", "abc123#2", "abc123#4", "abc123#5"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: cache.path), ["abc123.json"])

        // Matches carry the PDF page and the size its boxes are measured in.
        let matches = indexer.text.matches(query: "fake")
        XCTAssertEqual(matches.map(\.pdfPage), [1, 2, 4, 5])
        XCTAssertEqual(matches.first?.pageSize, PdfPageSize(width: 595, height: 842))
        XCTAssertTrue(indexer.text.matches(query: "fakes words").isEmpty)
        // The snapshot can be searched off the main thread.
        let text = indexer.text
        let searched = expectation(description: "searched")
        DispatchQueue.global().async {
            XCTAssertEqual(text.matches(query: "words").count, 4)
            searched.fulfill()
        }
        wait(for: [searched], timeout: 5)

        // Another notebook with the same PDF reads nothing.
        progress = []
        let second = self.indexer()
        second.start(url: url, visible: 0)
        waitUntil { self.progress.last == [4, 4] }
        settle()
        XCTAssertEqual(progress, [[4, 4]])
        XCTAssertEqual(recognizer.calls, 4)
        XCTAssertEqual(second.text.matches(query: "words").count, 4)
    }

    func testPauseResumeAndMovingTheVisiblePage() {
        let indexer = indexer()
        indexer.pause()
        indexer.start(url: url, visible: 1)
        waitUntil { self.progress.last == [0, 4] }
        settle()
        XCTAssertEqual(recognizer.calls, 0)
        indexer.setVisible(5)
        indexer.resume()
        indexer.pause()  // one page, then nothing
        waitUntil { self.progress.last == [1, 4] }
        settle()
        XCTAssertNotNil(indexer.entry(forPage: 5))
        XCTAssertEqual(recognizer.calls, 1)
        indexer.resume()
        waitUntil { self.progress.last == [4, 4] }
    }

    func testCancelBeforeDetectionFinishesDoesNothing() {
        let indexer = indexer()
        indexer.start(url: url, visible: 0)
        indexer.cancel()
        settle()
        XCTAssertEqual(recognizer.calls, 0)
        XCTAssertEqual(progress, [])
        XCTAssertEqual(indexer.scannedPages, [])
        indexer.start(url: url, visible: 0)
        waitUntil { self.progress.last == [4, 4] }
    }

    func testFailedPagesAreNotCached() {
        recognizer.fails = true
        let indexer = indexer()
        indexer.start(url: url, visible: 0)
        waitUntil { self.progress.last == [4, 4] }
        indexer.flush()
        XCTAssertEqual(stored(), [])
        XCTAssertEqual(recognizer.calls, 4)
    }

    func testTextOnlyOrUnreadablePdfReportsNothingToRead() throws {
        let typed = directory.appendingPathComponent("typed.pdf")
        try writePdf([.text(scanLines)], to: typed)
        for (number, file) in [typed, directory.appendingPathComponent("missing.pdf")].enumerated() {
            progress = []
            let indexer = indexer(hash: "h\(number)")
            indexer.start(url: file, visible: 0)
            waitUntil { self.progress.last == [0, 0] }
            XCTAssertEqual(indexer.scannedPages, [])
        }
        XCTAssertEqual(recognizer.calls, 0)
    }

    /// Spec §6.2: one page at a time, also with the handwriting and scan indexers both running.
    func testHandwritingAndScanIndexersTakeTurns() {
        let slow = SlowRecognizer()
        let scans = ScanIndexer(pdfHash: "turns", directory: nil, recognizer: slow)
        let ink = InkIndexer(recognizer: slow, store: nil)
        var done = [false, false]
        scans.onProgress = { done[0] = $1 > 0 && $0 == $1 }
        ink.onProgress = { done[1] = $0 == $1 }
        let pages = (0..<4).map { inkPage([inkStroke(Double($0) * 10)]) }
        ink.setPages(pages.enumerated().map { (index: $0.offset, key: InkContentKey.key(for: $0.element), page: $0.element) }, visible: 0)
        scans.start(url: url, visible: 0)
        waitUntil { done == [true, true] }
        XCTAssertEqual(slow.calls, 8)
        XCTAssertEqual(slow.mostAtOnce, 1)
    }

    func testSavingKeepsWhatAnotherNotebookWroteAndNeverPrunes() throws {
        // Far more cached pages than the ink index would keep unused.
        var other = InkIndex(engine: "fake-1", langs: ["en-US"])
        for page in 100..<400 {
            other.insert([], for: ScanIndexer.key(pdfHash: "abc123", pageIndex: page))
        }
        let indexer = indexer()
        indexer.pause()
        indexer.start(url: url, visible: 1)
        waitUntil { self.progress.last == [0, 4] }
        // Written after this indexer read the cache.
        try store.save(other)
        indexer.resume()
        waitUntil { self.progress.last == [4, 4] }
        scheduler.advance(5)
        indexer.flush()
        XCTAssertEqual(stored().count, 304)
    }
}

/// Takes long enough that overlapping reads would be seen.
private final class SlowRecognizer: InkRecognizer, @unchecked Sendable {
    let engine = "slow-1"
    let languages = ["en-US"]
    private let lock = NSLock()
    private var running = 0
    private(set) var calls = 0
    private(set) var mostAtOnce = 0

    func recognize(_ raster: InkRaster) throws -> [InkLine] {
        lock.lock()
        running += 1
        calls += 1
        mostAtOnce = max(mostAtOnce, running)
        lock.unlock()
        Thread.sleep(forTimeInterval: 0.02)
        lock.lock()
        running -= 1
        lock.unlock()
        return []
    }
}
