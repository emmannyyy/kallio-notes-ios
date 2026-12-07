import XCTest
import XoppCore
@testable import XoppFind

/// Spec §8: a 50-page handwritten notebook, indexed with real Vision. Run it alone
/// (`--filter InkTimingTests`) for a cold first page that includes the model load.
final class InkTimingTests: XCTestCase {
    func testIndexFiftyPages() throws {
        let source = try handwritingDocument()
        // The two fixture pages, shifted a little each time so every page has its own key.
        let pages: [Page] = (0..<50).map { i in
            let page = source.pages[i % 2]
            let dx = Double(i / 2) * 0.4
            let dy = Double(i / 2) * 0.3
            let strokes = InkPageSnapshot(page: page).strokes.map { stroke in
                Stroke(
                    tool: stroke.tool, color: stroke.color, width: stroke.width,
                    points: stroke.points.map { StrokePoint(x: $0.x + dx, y: $0.y + dy, z: $0.z) }
                )
            }
            return inkPage(strokes)
        }
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var start = Date()
        let list = pages.enumerated().map { (index: $0.offset, key: InkContentKey.key(for: $0.element), page: $0.element) }
        let keyTime = Date().timeIntervalSince(start)
        XCTAssertEqual(Set(list.map(\.key)).count, 50)

        let store = InkIndexStore(directory: directory, notebookID: "fifty")
        let indexer = InkIndexer(recognizer: VisionInkRecognizer(preferredLanguages: ["en-US"]), store: store)
        let finished = expectation(description: "indexed")
        var firstPage: TimeInterval?
        var longestGap: TimeInterval = 0
        start = Date()
        indexer.onProgress = { done, total in
            if done == 1 && firstPage == nil { firstPage = Date().timeIntervalSince(start) }
            if done == total { finished.fulfill() }
        }
        // How long the main thread is ever held while indexing runs.
        var last = Date()
        let heartbeat = Timer.scheduledTimer(withTimeInterval: 0.002, repeats: true) { _ in
            let now = Date()
            longestGap = max(longestGap, now.timeIntervalSince(last))
            last = now
        }
        indexer.setPages(list, visible: 0)
        wait(for: [finished], timeout: 180)
        let total = Date().timeIntervalSince(start)
        heartbeat.invalidate()
        indexer.flush()

        let entries = list.compactMap { item in indexer.entry(for: item.key).map { (key: item.key, entry: $0) } }
        XCTAssertEqual(entries.count, 50)

        // Mean of an exact, a multi-word, a near and a missing query.
        let queries = ["elasticity", "brown fox", "mamentum", "zyzzyva"]
        start = Date()
        var hits: [Int] = []
        for query in queries {
            hits.append(InkMatcher.matches(query: query, pages: entries).count)
        }
        let queryTime = Date().timeIntervalSince(start) / Double(queries.count)
        XCTAssertGreaterThan(hits[0], 25)
        XCTAssertEqual(hits[3], 0)

        let bytes = try Data(contentsOf: store.fileURL).count
        let first = firstPage ?? total
        let perPage = (total - first) / 49
        print(String(
            format: "FIND-TIMING ink50 total=%.2fs perPage=%.3fs firstPage(model load)=%.2fs query=%.1fms sidecar=%.0fKB keys50=%.0fms mainMaxGap=%.0fms",
            total, perPage, first, queryTime * 1000, Double(bytes) / 1024, keyTime * 1000, longestGap * 1000
        ))
        print("FIND-TIMING ink50 hits \(Array(zip(queries, hits)))")

        // Generous limits (5× the spec budgets) so a busy machine does not fail the run.
        XCTAssertLessThan(perPage, 1.5)
        XCTAssertLessThan(queryTime, 0.1)
        XCTAssertLessThan(bytes, 1_500_000)
    }
}
