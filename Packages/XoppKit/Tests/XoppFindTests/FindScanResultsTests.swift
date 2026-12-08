import XCTest
import XoppCore
import XoppRender
@testable import XoppFind

final class FindScanResultsTests: XCTestCase {
    private func hit(_ pdfPage: Int, size: (Double, Double), box: InkBox, text: String = "momentum here") -> ScanMatch {
        ScanMatch(
            pdfPage: pdfPage,
            pageSize: PdfPageSize(width: size.0, height: size.1),
            match: InkMatch(
                pageKey: "h#\(pdfPage)",
                boxes: [box],
                snippet: text,
                snippetMatch: 0..<8,
                exact: true,
                lineBox: box
            )
        )
    }

    func testHitsFollowThePdfPageAndStretchOntoTheModelPage() throws {
        // Model pages (595 × 842) show PDF pages 2, none, 1 and 2 again.
        let pages = try FindFixtures.pages([(2, []), (nil, []), (1, []), (2, [])])
        let half = (297.5, 421.0)
        let found = ScanFindResults.byPage(
            [hit(1, size: half, box: InkBox(x: 10, y: 20, width: 30, height: 5))],
            pages: pages
        )
        XCTAssertEqual(found.keys.sorted(), [0, 3])
        XCTAssertEqual(found[0]?.first?.boxes, [Box(minX: 20, minY: 40, maxX: 80, maxY: 50)])
        XCTAssertEqual(found[3]?.first?.page, 3)
        XCTAssertEqual(found[0]?.first?.source, .scan)
        let snippet = try XCTUnwrap(found[0]?.first?.snippet)
        XCTAssertEqual((snippet.text as NSString).substring(with: snippet.highlight), "momentum")
        XCTAssertTrue(ScanFindResults.byPage([], pages: pages).isEmpty)
    }

    func testScanHitsAreTextNotHandwriting() throws {
        let pages = try FindFixtures.pages([(1, [])])
        let extra = ScanFindResults.byPage(
            [hit(0, size: (595, 842), box: InkBox(x: 72, y: 100, width: 60, height: 18))],
            pages: pages
        )
        func count(_ filter: FindFilter) -> Int {
            FindMerge.matches(pages: pages, pdf: [:], query: "momentum", filter: filter, extra: extra).count
        }
        XCTAssertEqual(count(.all), 1)
        XCTAssertEqual(count(.text), 1)
        XCTAssertEqual(count(.handwriting), 0)
    }

    func testMeasuredRecognizerCountsPages() throws {
        final class Slow: InkRecognizer, @unchecked Sendable {
            let engine = "slow"
            let languages = ["en-US"]
            func recognize(_ raster: InkRaster) throws -> [InkLine] {
                Thread.sleep(forTimeInterval: 0.01)
                return []
            }
        }
        let measured = MeasuredRecognizer(Slow())
        XCTAssertEqual(measured.engine, "slow")
        XCTAssertEqual(measured.languages, ["en-US"])
        XCTAssertEqual(measured.measured.pages, 0)
        let raster = try XCTUnwrap(InkPageRaster.render(InkPageSnapshot(page: inkPage([inkStroke(0)]))))
        _ = try measured.recognize(raster)
        _ = try measured.recognize(raster)
        XCTAssertEqual(measured.measured.pages, 2)
        XCTAssertGreaterThanOrEqual(measured.measured.seconds, 0.02)
    }

    func testHudLines() {
        XCTAssertEqual(
            FindHUD.text(handwriting: (50, 50), scanned: (3, 100), allReadSeconds: nil,
                         millisecondsPerPage: 998.4, lastSearchMilliseconds: nil),
            "Find: handwriting 50/50, scanned 3/100\nall read in —, 998 ms a page, search —"
        )
        XCTAssertEqual(
            FindHUD.text(handwriting: (0, 0), scanned: (100, 100), allReadSeconds: 12.34,
                         millisecondsPerPage: nil, lastSearchMilliseconds: 8.6),
            "Find: handwriting 0/0, scanned 100/100\nall read in 12.3 s, — a page, search 9 ms"
        )
    }

    func testScanCacheSitsBesideTheSpaces() {
        let caches = URL(fileURLWithPath: "/tmp/Caches", isDirectory: true)
        XCTAssertEqual(FindIndexLocation(caches: caches, uiTest: false).scans.path, "/tmp/Caches/FindIndex/pdf")
        XCTAssertEqual(FindIndexLocation(caches: caches, uiTest: true).scans.path, "/tmp/Caches/FindIndex/uitest-pdf")
    }
}
