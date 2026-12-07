import XCTest
import XoppCore
@testable import XoppFind

final class FindInkResultsTests: XCTestCase {
    private func hit(_ key: String, snippet: String, match: Range<Int>, y: Double = 100) -> InkMatch {
        InkMatch(
            pageKey: key,
            boxes: [InkBox(x: 10, y: y, width: 30, height: 20)],
            snippet: snippet,
            snippetMatch: match,
            exact: true,
            lineBox: InkBox(x: 10, y: y, width: 200, height: 20)
        )
    }

    func testHitsGoToEveryPageWithTheKey() {
        let hits = [hit("a", snippet: "momentum", match: 0..<8), hit("b", snippet: "momentum", match: 0..<8)]
        let found = InkFindResults.byPage(hits, keys: ["b", nil, "a", "c", "a"])
        XCTAssertEqual(found.keys.sorted(), [0, 2, 4])
        XCTAssertEqual(found[2]?.count, 1)
        XCTAssertEqual(found[4]?.first?.page, 4)
        XCTAssertEqual(found[0]?.first?.source, .handwriting)
        XCTAssertEqual(found[0]?.first?.boxes, [Box(minX: 10, minY: 100, maxX: 40, maxY: 120)])
        XCTAssertTrue(InkFindResults.byPage([], keys: ["a"]).isEmpty)
        XCTAssertTrue(InkFindResults.byPage(hits, keys: []).isEmpty)
    }

    func testSnippetHighlightIsInUtf16Units() {
        // Two emoji before the match: 2 characters, 4 UTF-16 units.
        let snippet = InkFindResults.snippet(hit("a", snippet: "😀😀 momentum here", match: 3..<11))
        XCTAssertEqual(snippet.highlight, NSRange(location: 5, length: 8))
        XCTAssertEqual((snippet.text as NSString).substring(with: snippet.highlight), "momentum")
    }

    func testLongLinesAreCutAndRangesAreClamped() {
        let line = String(repeating: "word ", count: 30) + "momentum " + String(repeating: "tail ", count: 30)
        let start = 150
        let snippet = InkFindResults.snippet(hit("a", snippet: line, match: start..<(start + 8)))
        XCTAssertEqual((snippet.text as NSString).substring(with: snippet.highlight), "momentum")
        XCTAssertLessThanOrEqual(snippet.text.count, FindSnippets.length + 2)
        let beyond = InkFindResults.snippet(hit("a", snippet: "short", match: 3..<99))
        XCTAssertEqual((beyond.text as NSString).substring(with: beyond.highlight), "rt")
    }

    /// A recognised page goes through matching, mapping and merging with the typed text.
    func testHandwritingMergesIntoPageOrder() throws {
        let pages = try FindFixtures.pages([(nil, [(40, 400, "momentum typed")]), (nil, [])])
        let entry = InkPageEntry(lines: [inkLine(["momentum is conserved"], y: 100)])
        let hits = InkMatcher.matches(query: "momentum", pages: [(key: "k", entry: entry)])
        let extra = InkFindResults.byPage(hits, keys: ["k", "k"])
        let all = FindMerge.matches(pages: pages, pdf: [:], query: "momentum", extra: extra)
        XCTAssertEqual(all.map(\.page), [0, 0, 1])
        XCTAssertEqual(all.map(\.source), [.handwriting, .typed, .handwriting])
        let onlyInk = FindMerge.matches(pages: pages, pdf: [:], query: "momentum", filter: .handwriting, extra: extra)
        XCTAssertEqual(onlyInk.map(\.source), [.handwriting, .handwriting])
        XCTAssertEqual(FindMerge.matches(pages: pages, pdf: [:], query: "momentum", filter: .text, extra: extra).count, 1)
    }
}

final class FindThrottleTests: XCTestCase {
    func testRunsAtOnceThenAtMostTwiceASecondWithTheLatestWork() {
        let scheduler = FakeInkScheduler()
        let throttle = FindThrottle(interval: 0.5, scheduler: scheduler)
        var ran: [Int] = []
        throttle.call { ran.append(1) }
        XCTAssertEqual(ran, [1])
        // A burst of progress inside the interval: one trailing run, with the last closure.
        for value in 2...9 {
            scheduler.advance(0.01)
            throttle.call { ran.append(value) }
        }
        XCTAssertEqual(ran, [1])
        scheduler.advance(0.5)
        XCTAssertEqual(ran, [1, 9])
        // Quiet for longer than the interval: at once again.
        scheduler.advance(1)
        throttle.call { ran.append(10) }
        XCTAssertEqual(ran, [1, 9, 10])
    }

    func testSteadyCallsRunNoMoreThanTwiceASecond() {
        let scheduler = FakeInkScheduler()
        let throttle = FindThrottle(interval: 0.5, scheduler: scheduler)
        var runs = 0
        for _ in 0..<100 {
            throttle.call { runs += 1 }
            scheduler.advance(0.05)
        }
        // 5 seconds: the first run, then one per half second.
        XCTAssertGreaterThanOrEqual(runs, 9)
        XCTAssertLessThanOrEqual(runs, 11)
    }

    func testCancelDropsTheWaitingRun() {
        let scheduler = FakeInkScheduler()
        let throttle = FindThrottle(interval: 0.5, scheduler: scheduler)
        var runs = 0
        throttle.call { runs += 1 }
        throttle.call { runs += 1 }
        throttle.cancel()
        scheduler.advance(2)
        XCTAssertEqual(runs, 1)
    }

    func testOnlyTheNewestTicketForTheQueryIsAccepted() {
        var tickets = FindTickets()
        let first = tickets.issue("mom")
        let second = tickets.issue("momentum")
        XCTAssertFalse(tickets.accepts(first))
        XCTAssertTrue(tickets.accepts(second))
        // The same query searched again (new pages were read) replaces the older search.
        let again = tickets.issue("momentum")
        XCTAssertFalse(tickets.accepts(second))
        XCTAssertTrue(tickets.accepts(again))
        tickets.void()
        XCTAssertFalse(tickets.accepts(again))
    }
}

final class FindIndexLocationTests: XCTestCase {
    func testPathsPerSpaceAndNotebook() {
        let caches = URL(fileURLWithPath: "/tmp/Caches", isDirectory: true)
        let real = FindIndexLocation(caches: caches, uiTest: false)
        XCTAssertEqual(real.store(space: "local", notebookID: "nb").fileURL.path, "/tmp/Caches/FindIndex/local/nb.json")
        XCTAssertEqual(real.directory(space: "../x").lastPathComponent, ".._x")
        // Never the shared scan cache or the root.
        XCTAssertNotEqual(real.directory(space: "pdf").lastPathComponent, "pdf")
        XCTAssertNotEqual(real.directory(space: "..").path, "/tmp/Caches")
        let test = FindIndexLocation(caches: caches, uiTest: true)
        XCTAssertEqual(test.directory(space: "local").lastPathComponent, "uitest-local")
    }

    func testRemovingTestSpacesLeavesRealOnes() throws {
        let caches = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: caches) }
        let real = FindIndexLocation(caches: caches, uiTest: false)
        let test = FindIndexLocation(caches: caches, uiTest: true)
        let index = InkIndex(engine: "e", langs: ["en-US"])
        try real.store(space: "local", notebookID: "a").save(index)
        try test.store(space: "local", notebookID: "a").save(index)
        real.removeTestSpaces()
        XCTAssertTrue(FileManager.default.fileExists(atPath: test.store(space: "local", notebookID: "a").fileURL.path))
        test.removeTestSpaces()
        XCTAssertFalse(FileManager.default.fileExists(atPath: test.directory(space: "local").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: real.store(space: "local", notebookID: "a").fileURL.path))
        real.removeSpace("local")
        XCTAssertFalse(FileManager.default.fileExists(atPath: real.directory(space: "local").path))
    }
}
