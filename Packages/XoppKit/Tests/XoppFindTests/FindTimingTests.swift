import PDFKit
import XCTest
import XoppCore
@testable import XoppFind

/// Spec §8: a 100-page text PDF and typed text on 100 pages. Prints `FIND-TIMING`; the asserts
/// are at five times the budget so a busy machine does not fail them.
final class FindTimingTests: XCTestCase {
    private static let words = [
        "price", "elasticity", "demand", "supply", "market", "firm", "cost", "revenue", "profit", "output",
        "labour", "capital", "welfare", "policy", "growth", "trade", "money", "bank", "rate", "tax",
    ]

    private func line(_ seed: Int) -> String {
        (0..<10).map { Self.words[(seed * 7 + $0 * 3) % Self.words.count] }.joined(separator: " ")
    }

    private func seconds(_ work: () -> Void) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        work()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000
    }

    func testHundredPagePdfAndTypedText() throws {
        // 100 pages × 30 lines × 10 words, with one rarer word on each page.
        let pages = (0..<100).map { page in
            (0..<30).map { row in row == 14 ? "momentum is conserved " + line(page + row) : line(page * 31 + row) }
        }
        let data = FindFixtures.pdf(pages, fontSize: 9, top: 40, leading: 25)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("find-timing-\(UUID().uuidString).pdf")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        var document: PDFDocument?
        var hits: [Int: FindPdf.PageHits] = [:]
        // The first query includes opening the file and the scan check, as in the app.
        let first = seconds {
            document = PDFDocument(url: url)
            if let document {
                _ = FindPdf.isScan(document)
                hits = FindPdf.search(document, query: "momentum")
            }
        }
        XCTAssertEqual(hits.count, 100)
        let opened = try XCTUnwrap(document)
        var again: [Int: FindPdf.PageHits] = [:]
        let second = seconds { again = FindPdf.search(opened, query: "conserved") }
        XCTAssertEqual(again.count, 100)
        var common: [Int: FindPdf.PageHits] = [:]
        let frequent = seconds { common = FindPdf.search(opened, query: "elasticity") }
        let commonCount = common.values.reduce(0) { $0 + $1.hits.count }
        XCTAssertGreaterThan(commonCount, 1000)

        let typedPages = try FindFixtures.pages((0..<100).map { page in
            (nil, (0..<5).map { box in (40.0, 60.0 + Double(box) * 120, "\(line(page + box))\n\(line(box))") })
        })
        // Five keystrokes of one word, on the main-thread path (matching, de-duplication, order).
        var found: [FindMatch] = []
        let typed = seconds {
            for query in ["mar", "mark", "marke", "market", "market "] {
                found = FindMerge.matches(pages: typedPages, pdf: [:], query: FindQuery.normalize(query))
            }
        } / 5
        XCTAssertFalse(found.isEmpty)
        let none = seconds { found = FindMerge.matches(pages: typedPages, pdf: [:], query: "zebra") }
        XCTAssertTrue(found.isEmpty)

        let everything = FindMerge.matches(pages: try FindFixtures.pages((1...100).map { ($0, []) }), pdf: common, query: "elasticity")
        let merge = seconds { _ = FindMerge.rows(everything) }

        print(String(
            format: "FIND-TIMING pdf100 first=%.3fs second=%.3fs typed100=%.1fms",
            first, second, typed * 1000
        ))
        print(String(
            format: "FIND-TIMING pdf100 common=%.3fs (%d matches) typed100-nomatch=%.1fms rows=%.2fms",
            frequent, commonCount, none * 1000, merge * 1000
        ))
        XCTAssertLessThan(first, 5.0)
        XCTAssertLessThan(second, 1.5)
        XCTAssertLessThan(typed, 0.080)
    }
}
