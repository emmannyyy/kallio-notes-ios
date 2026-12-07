import XCTest
import XoppRender
@testable import XoppFind

/// Spec §8: a 100-page image-only PDF, read with real Vision.
final class ScanTimingTests: XCTestCase {
    func testReadHundredScannedPages() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        // 30 lines of 11 pt text a page, different on every page.
        let sentences = [
            "The price elasticity of demand measures how quantity responds to price.",
            "A firm maximises profit where marginal revenue equals marginal cost.",
            "Momentum is conserved in a collision when no external force acts.",
            "Photosynthesis converts light energy into stored chemical energy.",
            "Inflation reduces the purchasing power of money over a period of time.",
            "The central bank may change interest rates to manage aggregate demand.",
        ]
        let pages: [TestPage] = (0..<100).map { page in
            .scan((0..<30).map { row in
                TestLine(
                    text: row == 0 ? "Chapter \(page + 1): revision notes" : sentences[(page + row * 5) % sentences.count],
                    size: 11,
                    top: 50 + Double(row) * 25
                )
            })
        }
        let url = directory.appendingPathComponent("scan100.pdf")
        try writePdf(pages, to: url)

        let cache = directory.appendingPathComponent("cache")
        let indexer = ScanIndexer(pdfHash: "scan100", directory: cache, recognizer: VisionInkRecognizer(preferredLanguages: ["en-US"]))
        let finished = expectation(description: "read")
        var firstPage: TimeInterval?
        var longestGap: TimeInterval = 0
        let start = Date()
        indexer.onProgress = { done, total in
            if done == 1 && firstPage == nil { firstPage = Date().timeIntervalSince(start) }
            if total > 0 && done == total { finished.fulfill() }
        }
        // How long the main thread is ever held while reading runs.
        var last = Date()
        let heartbeat = Timer.scheduledTimer(withTimeInterval: 0.002, repeats: true) { _ in
            let now = Date()
            longestGap = max(longestGap, now.timeIntervalSince(last))
            last = now
        }
        indexer.start(url: url, visible: 0)
        wait(for: [finished], timeout: 600)
        let total = Date().timeIntervalSince(start)
        heartbeat.invalidate()
        // The last pages are still unsaved: what closing the notebook then costs.
        let flushStart = Date()
        indexer.flush()
        let flushTime = Date().timeIntervalSince(flushStart)
        XCTAssertEqual(indexer.scannedPages.count, 100)

        // Mean of a common word, a phrase, a rare one and a missing one.
        let queries = ["demand", "interest rates", "chapter 42", "zyzzyva"]
        var hits: [Int] = []
        let queryStart = Date()
        for query in queries {
            hits.append(indexer.text.matches(query: query).count)
        }
        let queryTime = Date().timeIntervalSince(queryStart) / Double(queries.count)
        XCTAssertGreaterThan(hits[0], 500)
        XCTAssertEqual(hits[2], 1)
        XCTAssertEqual(hits[3], 0)

        let bytes = try Data(contentsOf: cache.appendingPathComponent("scan100.json")).count
        let first = firstPage ?? total
        let perPage = (total - first) / 99
        print(String(
            format: "FIND-TIMING scan100 total=%.2fs perPage=%.3fs query=%.1fms sidecar=%.0fKB firstPage=%.2fs mainMaxGap=%.0fms flush=%.0fms",
            total, perPage, queryTime * 1000, Double(bytes) / 1024, first, longestGap * 1000, flushTime * 1000
        ))
        print("FIND-TIMING scan100 hits \(Array(zip(queries, hits)))")

        // Generous limits (5× the 0.5 s a page budget) so a busy machine does not fail the run.
        XCTAssertLessThan(perPage, 2.5)
        XCTAssertLessThan(queryTime, 0.5)
    }
}
