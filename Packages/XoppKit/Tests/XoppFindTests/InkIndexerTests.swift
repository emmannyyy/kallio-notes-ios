import XCTest
import XoppCore
@testable import XoppFind

final class InkIndexerTests: XCTestCase {
    private var directory: URL!
    private var scheduler: FakeInkScheduler!
    private var recognizer: FakeInkRecognizer!
    private var progress: [[Int]] = []

    override func setUpWithError() throws {
        directory = try temporaryDirectory()
        scheduler = FakeInkScheduler()
        recognizer = FakeInkRecognizer()
        progress = []
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var store: InkIndexStore { InkIndexStore(directory: directory, notebookID: "nb") }

    private func indexer() -> InkIndexer {
        let indexer = InkIndexer(recognizer: recognizer, store: store, scheduler: scheduler)
        indexer.onProgress = { [weak self] done, total in
            XCTAssertTrue(Thread.isMainThread)
            self?.progress.append([done, total])
        }
        return indexer
    }

    private func list(_ pages: [Page]) -> [(index: Int, key: String, page: Page)] {
        pages.enumerated().map { (index: $0.offset, key: InkContentKey.key(for: $0.element), page: $0.element) }
    }

    private func pages(_ count: Int) -> [Page] {
        (0..<count).map { inkPage([inkStroke(Double($0) * 10)]) }
    }

    /// Runs the main queue until `condition`, which the worker's results arrive on.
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

    func testReadsEveryPageWithInkAndCountsProgress() {
        let all = pages(3) + [inkPage([]), inkPage([inkStroke(0)])]  // blank, and a copy of page 0
        let indexer = indexer()
        indexer.setPages(list(all), visible: 0)
        waitUntil { self.progress.last == [4, 4] }
        settle()
        XCTAssertEqual(recognizer.calls, 3)
        XCTAssertEqual(progress.first, [0, 4])
        XCTAssertEqual(progress.map { $0[0] }, progress.map { $0[0] }.sorted())
        for page in all.prefix(3) {
            XCTAssertNotNil(indexer.entry(for: InkContentKey.key(for: page)))
        }
        XCTAssertNil(indexer.entry(for: InkContentKey.key(for: all[3])))
    }

    func testNearestToTheVisiblePageFirst() {
        let all = pages(5)
        let indexer = indexer()
        var order: [Int] = []
        let keys = all.map { InkContentKey.key(for: $0) }
        indexer.onProgress = { _, _ in
            for (i, key) in keys.enumerated() where indexer.entry(for: key) != nil && !order.contains(i) {
                order.append(i)
            }
        }
        indexer.setPages(list(all), visible: 3)
        waitUntil { order.count == 5 }
        XCTAssertEqual(order, [3, 2, 4, 1, 0])
    }

    func testEditIsDebouncedAndOnlyThatPageIsReadAgain() {
        let all = pages(3)
        let indexer = indexer()
        indexer.setPages(list(all), visible: 0)
        waitUntil { self.progress.last == [3, 3] }
        XCTAssertEqual(recognizer.calls, 3)
        let oldKey = InkContentKey.key(for: all[1])

        all[1].layers[0].elements.append(.stroke(inkStroke(300)))
        indexer.pageEdited(index: 1)
        scheduler.advance(1.0)
        indexer.pageEdited(index: 1)  // still writing: the wait starts again
        scheduler.advance(1.4)
        settle()
        XCTAssertEqual(recognizer.calls, 3)
        XCTAssertEqual(indexer.key(forPage: 1), oldKey)

        scheduler.advance(0.1)
        let newKey = InkContentKey.key(for: all[1])
        XCTAssertEqual(indexer.key(forPage: 1), newKey)
        waitUntil { indexer.entry(for: newKey) != nil }
        XCTAssertEqual(recognizer.calls, 4)
        XCTAssertEqual(progress.suffix(2), [[2, 3], [3, 3]])

        // Undo: the old entry is still there, nothing is read.
        all[1].layers[0].elements.removeLast()
        indexer.pageEdited(index: 1)
        scheduler.advance(1.5)
        settle()
        XCTAssertEqual(indexer.key(forPage: 1), oldKey)
        XCTAssertEqual(recognizer.calls, 4)

        // A change that is not ink leaves the key, so nothing is read.
        all[2].layers[0].elements.append(.stroke(inkStroke(5, tool: "highlighter")))
        indexer.pageEdited(index: 2)
        scheduler.advance(1.5)
        settle()
        XCTAssertEqual(recognizer.calls, 4)
    }

    func testDebounceIsPerPage() {
        let all = pages(2)
        let indexer = indexer()
        indexer.setPages(list(all), visible: 0)
        waitUntil { self.recognizer.calls == 2 && self.progress.last == [2, 2] }
        all[0].layers[0].elements.append(.stroke(inkStroke(301)))
        indexer.pageEdited(index: 0)
        scheduler.advance(1.0)
        all[1].layers[0].elements.append(.stroke(inkStroke(302)))
        indexer.pageEdited(index: 1)
        scheduler.advance(0.5)
        waitUntil { self.recognizer.calls == 3 }
        settle()
        XCTAssertEqual(recognizer.calls, 3)
        scheduler.advance(1.0)
        waitUntil { self.recognizer.calls == 4 }
    }

    func testPauseAndResume() {
        let indexer = indexer()
        indexer.pause()
        indexer.setPages(list(pages(3)), visible: 0)
        settle()
        XCTAssertEqual(recognizer.calls, 0)
        XCTAssertEqual(progress, [[0, 3]])
        indexer.resume()
        indexer.pause()  // the page being read finishes, no other starts
        waitUntil { self.progress.last == [1, 3] }
        settle()
        XCTAssertEqual(recognizer.calls, 1)
        indexer.resume()
        waitUntil { self.progress.last == [3, 3] }
        XCTAssertEqual(recognizer.calls, 3)
    }

    func testCancelDropsQueuedAndPendingEdits() {
        let all = pages(4)
        let indexer = indexer()
        indexer.setPages(list(all), visible: 0)
        indexer.pageEdited(index: 3)
        indexer.cancel()
        all[3].layers[0].elements.append(.stroke(inkStroke(400)))
        scheduler.advance(5)
        settle()
        XCTAssertLessThanOrEqual(recognizer.calls, 1)
        XCTAssertNil(indexer.entry(for: InkContentKey.key(for: all[0])))
        // The indexer still works afterwards.
        indexer.setPages(list(all), visible: 0)
        waitUntil { self.progress.last == [4, 4] }
    }

    func testFailedPageDoesNotBlockOrLoop() {
        recognizer.fails = true
        let indexer = indexer()
        indexer.setPages(list(pages(2)), visible: 0)
        waitUntil { self.progress.last == [2, 2] }
        settle()
        XCTAssertEqual(recognizer.calls, 2)
        XCTAssertNil(indexer.entry(for: InkContentKey.key(for: pages(1)[0])))
    }

    func testSavesAtMostEveryFiveSecondsAndOnFlush() {
        let all = pages(3)
        let indexer = indexer()
        func stored() -> Int { store.load(engine: "fake-1", langs: ["en-US"]).pages.count }

        indexer.pause()
        indexer.setPages(list(all), visible: 0)
        indexer.resume()
        indexer.pause()
        waitUntil { self.progress.last == [1, 3] }
        waitUntil { stored() == 1 }  // the first page is written at once

        indexer.resume()
        waitUntil { self.progress.last == [3, 3] }
        settle()
        XCTAssertEqual(stored(), 1)  // the clock has not moved
        scheduler.advance(5)
        waitUntil { stored() == 3 }

        all[0].layers[0].elements.append(.stroke(inkStroke(500)))
        indexer.pageEdited(index: 0)
        scheduler.advance(1.5)
        waitUntil { indexer.entry(for: InkContentKey.key(for: all[0])) != nil }
        XCTAssertEqual(stored(), 3)
        indexer.flush()
        XCTAssertEqual(stored(), 4)
    }

    func testStoredIndexIsReusedAndDiscardedForAnotherEngine() {
        let all = pages(3)
        let first = indexer()
        first.setPages(list(all), visible: 0)
        waitUntil { self.progress.last == [3, 3] }
        first.flush()

        progress = []
        let second = indexer()
        second.setPages(list(Array(all.reversed())), visible: 0)  // moved pages are not read again
        settle()
        XCTAssertEqual(recognizer.calls, 3)
        XCTAssertEqual(progress, [[3, 3]])

        recognizer = FakeInkRecognizer(engine: "fake-2")
        progress = []
        let third = indexer()
        third.setPages(list(all), visible: 0)
        waitUntil { self.progress.last == [3, 3] }
        XCTAssertEqual(recognizer.calls, 3)
    }
}

extension InkIndexerTests {
    /// The app reads the sidecar off the main thread and hands it over.
    func testPreloadedIndexAndReindexCallback() {
        let scheduler = FakeInkScheduler()
        let recognizer = FakeInkRecognizer()
        let page = inkPage([inkStroke(0)])
        let key = InkContentKey.key(for: page)
        var stored = InkIndex(engine: recognizer.engine, langs: recognizer.languages)
        stored.insert([inkLine(["already read"])], for: key)
        let indexer = InkIndexer(recognizer: recognizer, store: nil, preloaded: stored, scheduler: scheduler)
        var reindexed: [Int] = []
        indexer.onPageReindexed = { reindexed.append($0) }
        indexer.setPages([(index: 0, key: key, page: page)], visible: 0)
        XCTAssertEqual(indexer.entry(for: key)?.lines.count, 1)
        // Nothing changed: no callback.
        indexer.pageEdited(index: 0)
        scheduler.advance(2)
        XCTAssertTrue(reindexed.isEmpty)
        page.layers[0].elements.append(.stroke(inkStroke(40)))
        indexer.pageEdited(index: 0)
        scheduler.advance(2)
        XCTAssertEqual(reindexed, [0])
        XCTAssertNotEqual(indexer.key(forPage: 0), key)
        // Another engine's file is not used.
        let other = FakeInkRecognizer(engine: "other")
        let fresh = InkIndexer(recognizer: other, store: nil, preloaded: stored, scheduler: scheduler)
        XCTAssertNil(fresh.entry(for: key))
    }
}
