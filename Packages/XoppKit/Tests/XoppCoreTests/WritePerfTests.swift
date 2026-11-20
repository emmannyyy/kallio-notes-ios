import Foundation
import XCTest
@testable import XoppCore

/// Release-mode check: write the same 20 MB document the parser test builds, then save again
/// after one stroke. The second save must reuse every page that was not edited.
final class WritePerfTests: XCTestCase {
    func testLargeDocumentWritesAndReusesCachedPages() throws {
        let data = largeDocument()
        let document = try read(data: data)
        document.saver.verifiesCache = false
        guard case .image(let image) = document.pages[0].layers[0].elements[0] else {
            return XCTFail("expected the image")
        }
        let payload = try XCTUnwrap(image.payload.textNode)
        XCTAssertTrue(payload.holdsSourceRange)

        let clock = ContinuousClock()
        let started = clock.now
        let saved = try write(document)
        let elapsed = clock.now - started
        let firstSeconds = durationSeconds(elapsed)
        let xmlCount = try decodeXopp(saved).count
        print(String(format: "m2b perf write %.3f s (%d xml bytes, %d gzip bytes)", firstSeconds, xmlCount, saved.count))
        XCTAssertEqual(document.saver.lastPageWrites, 100)
        XCTAssertEqual(document.saver.lastPageCacheHits, 0)
        XCTAssertTrue(payload.holdsSourceRange)
        XCTAssertEqual(payload.sourceByteCount, 5_000_000)

        let again = try read(data: saved)
        XCTAssertEqual(again.pages.count, 100)
        XCTAssertEqual(again.pages[0].layers[0].elements.count, 501)
        guard case .image(let reloaded) = again.pages[0].layers[0].elements[0] else {
            return XCTFail("expected the image after reload")
        }
        XCTAssertEqual(reloaded.payload.textNode?.sourceByteCount, 5_000_000)

        let edit = try insertStroke(document, pageIndex: 99, stroke: Stroke(
            tool: "pen",
            color: Rgba(r: 255, g: 0, b: 0),
            width: 1,
            points: [StrokePoint(x: 1, y: 2, z: -1), StrokePoint(x: 3, y: 4, z: -1)]
        ))
        let secondStarted = clock.now
        _ = try write(document)
        let secondSeconds = durationSeconds(clock.now - secondStarted)
        print(String(
            format: "m2b perf second save %.3f s (writes %d, cache hits %d)",
            secondSeconds,
            document.saver.lastPageWrites,
            document.saver.lastPageCacheHits
        ))
        XCTAssertEqual(document.saver.lastPageWrites, 1)
        XCTAssertEqual(document.saver.lastPageCacheHits, 99)
        XCTAssertTrue(payload.holdsSourceRange)
        XCTAssertEqual(document.saver.xml(document), serializeXml(document.xml))

        revertEdit(document, edit)
        let restored = try decodeXopp(try write(document))
        XCTAssertEqual(restored, try decodeXopp(saved))
        XCTAssertEqual(document.saver.lastPageWrites, 1)
        XCTAssertEqual(document.saver.lastPageCacheHits, 99)

        #if DEBUG
        let limit = Duration.seconds(60)
        #else
        let limit = Duration.seconds(3)
        #endif
        XCTAssertLessThan(elapsed, limit, String(format: "wrote in %.3f s", firstSeconds))
    }

    /// A 100-page notebook: the second save rewrites only the page that changed.
    func testHundredPagesReserialiseOnlyTheEditedPage() throws {
        let document = milestoneLinedDocument(pageCount: 100)
        document.saver.verifiesCache = false
        _ = document.saver.xml(document)
        XCTAssertEqual(document.saver.lastPageWrites, 100)
        XCTAssertEqual(document.saver.lastPageCacheHits, 0)
        _ = try insertStroke(document, pageIndex: 40, stroke: Stroke(
            tool: "pen",
            color: black,
            width: 1,
            points: [
                StrokePoint(x: 12, y: 12, z: -1),
                StrokePoint(x: 40, y: 18, z: -1),
            ]
        ))
        _ = document.saver.xml(document)
        XCTAssertEqual(document.saver.lastPageWrites, 1)
        XCTAssertEqual(document.saver.lastPageCacheHits, 99)
    }

    /// The main-thread piece of a local autosave: page-cache snapshot only. Gzip stays off this thread.
    func testTwentyPageSnapshotStaysOffThePenPath() throws {
        let document = milestoneLinedDocument(pageCount: 20)
        document.saver.verifiesCache = false
        for page in 0..<20 {
            for row in 0..<8 {
                let points = (0..<30).map { i in
                    StrokePoint(x: 24 + Double(i) * 6, y: 48 + Double(row) * 22, z: -1)
                }
                _ = try insertStroke(document, pageIndex: page, stroke: Stroke(
                    tool: "pen",
                    color: Rgba(r: 0, g: 0, b: 0),
                    width: 1.4,
                    points: points
                ))
            }
        }
        _ = document.saver.xml(document)
        _ = try insertStroke(document, pageIndex: 7, stroke: Stroke(
            tool: "pen",
            color: Rgba(r: 200, g: 0, b: 0),
            width: 1.4,
            points: [
                StrokePoint(x: 40, y: 40, z: -1),
                StrokePoint(x: 80, y: 60, z: -1),
            ]
        ))
        let clock = ContinuousClock()
        let started = clock.now
        _ = document.saver.xml(document)
        let milliseconds = durationSeconds(clock.now - started) * 1000
        print(String(
            format: "local save main-thread xml %.3f ms (writes %d, cache hits %d)",
            milliseconds,
            document.saver.lastPageWrites,
            document.saver.lastPageCacheHits
        ))
        XCTAssertEqual(document.saver.lastPageWrites, 1)
        XCTAssertEqual(document.saver.lastPageCacheHits, 19)
        XCTAssertLessThan(milliseconds, 4, String(format: "main-thread snapshot %.3f ms", milliseconds))
    }

    private func durationSeconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
