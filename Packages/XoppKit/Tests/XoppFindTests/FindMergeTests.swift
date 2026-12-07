import XCTest
import XoppCore
@testable import XoppFind

final class FindMergeTests: XCTestCase {
    private func box(_ x: Double, _ y: Double, _ width: Double = 60, _ height: Double = 14) -> Box {
        Box(minX: x, minY: y, maxX: x + width, maxY: y + height)
    }

    private func match(_ source: FindSource, _ box: Box, page: Int = 0) -> FindMatch {
        FindMatch(page: page, boxes: [box], source: source)
    }

    func testTypedMatchingFindsVisibleBoxesWithSnippets() throws {
        var pages = try FindFixtures.pages([(nil, [(40, 60, "Kinetic ENERGY of a ball"), (40, 200, "potential")])])
        let found = FindTyped.matches(on: pages[0], index: 3, query: "energy")
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found[0].page, 3)
        XCTAssertEqual(found[0].source, .typed)
        XCTAssertEqual(found[0].boxes.first?.minX ?? -1, 40, accuracy: 1)
        let snippet = try XCTUnwrap(found[0].snippet)
        XCTAssertEqual((snippet.text as NSString).substring(with: snippet.highlight), "ENERGY")
        // Words split by a line break in the box still match the normalized query.
        let broken = try FindFixtures.pages([(nil, [(10, 10, "kinetic\nenergy")])])
        XCTAssertEqual(FindTyped.matches(on: broken[0], index: 0, query: "kinetic energy").count, 1)
        XCTAssertTrue(FindTyped.matches(on: pages[0], index: 0, query: "").isEmpty)
        pages[0].layers[0].visible = false
        XCTAssertTrue(FindTyped.matches(on: pages[0], index: 0, query: "energy").isEmpty)
    }

    func testReadingOrderIsTopToBottomThenLeftToRight() {
        // The right-hand word of line one sits a point higher than the left-hand one.
        let boxes = [[box(300, 99)], [box(40, 300)], [box(40, 100)], [box(500, 101)]]
        XCTAssertEqual(FindMerge.readingOrder(boxes), [2, 0, 3, 1])
        XCTAssertEqual(FindMerge.readingOrder([]), [])
    }

    func testOverlappingSourcesAreOneHit() {
        let kept = FindMerge.deduplicate([
            match(.handwriting, box(40, 100)),
            match(.typed, box(42, 101)),
        ])
        XCTAssertEqual(kept.map(\.source), [.typed])
        // 50% overlap stays two hits.
        XCTAssertEqual(FindMerge.deduplicate([match(.pdf, box(40, 100)), match(.typed, box(70, 100))]).count, 2)
        // The same source is never merged with itself.
        XCTAssertEqual(FindMerge.deduplicate([match(.pdf, box(40, 100)), match(.pdf, box(40, 100))]).count, 2)
    }

    func testALargeTextBoxDoesNotSwallowEveryWordUnderIt() {
        let kept = FindMerge.deduplicate([
            match(.pdf, box(40, 100)),
            match(.pdf, box(40, 140)),
            match(.typed, box(20, 80, 300, 100)),
        ])
        XCTAssertEqual(kept.map(\.source), [.pdf, .pdf])
    }

    func testMergeOrdersPagesAndSourcesTogether() throws {
        // Page 0 is PDF page 2 (the file was reordered), page 1 is PDF page 1.
        let pages = try FindFixtures.pages([(2, [(72, 400, "momentum note")]), (1, [])])
        let pdf: [Int: FindPdf.PageHits] = [
            0: FindPdf.PageHits(hits: [FindPdf.Hit(boxes: [box(72, 100)])], width: 595, height: 842),
            1: FindPdf.PageHits(hits: [
                FindPdf.Hit(boxes: [box(72, 700)]),
                FindPdf.Hit(boxes: [box(72, 50)], snippet: FindSnippet(text: "momentum", highlight: NSRange(location: 0, length: 8))),
            ], width: 595, height: 842),
        ]
        let found = FindMerge.matches(pages: pages, pdf: pdf, query: "momentum")
        XCTAssertEqual(found.map(\.page), [0, 0, 0, 1])
        XCTAssertEqual(found.map(\.source), [.pdf, .typed, .pdf, .pdf])
        XCTAssertEqual(found.map { $0.boxes[0].minY }.prefix(3).map { Int($0) }, [50, 400, 700])
        XCTAssertTrue(FindMerge.matches(pages: pages, pdf: pdf, query: "").isEmpty)
    }

    func testPdfBoxesAreStretchedOntoTheModelPage() throws {
        let pages = try FindFixtures.pages([(1, [])])
        let pdf = [0: FindPdf.PageHits(hits: [FindPdf.Hit(boxes: [box(10, 20, 30, 40)])], width: 297.5, height: 421)]
        let found = FindMerge.matches(pages: pages, pdf: pdf, query: "x")
        XCTAssertEqual(found.first?.boxes.first, Box(minX: 20, minY: 40, maxX: 80, maxY: 120))
    }

    func testRowsGroupOnePerPage() {
        let snippet = FindSnippet(text: "a b", highlight: NSRange(location: 0, length: 1))
        let rows = FindMerge.rows([
            FindMatch(page: 0, boxes: [box(0, 0)], source: .pdf, snippet: snippet),
            match(.typed, box(0, 40)),
            match(.typed, box(0, 80), page: 4),
            match(.pdf, box(0, 120), page: 4),
            match(.pdf, box(0, 160), page: 4),
        ])
        XCTAssertEqual(rows.map(\.page), [0, 4])
        XCTAssertEqual(rows.map(\.count), [2, 3])
        XCTAssertEqual(rows.map(\.firstMatch), [0, 2])
        XCTAssertEqual(rows.map(\.source), [.pdf, .typed])
        XCTAssertEqual(rows[0].snippet, snippet)
        XCTAssertTrue(FindMerge.rows([]).isEmpty)
    }

    func testSourceFilter() throws {
        XCTAssertTrue(FindSource.allCases.allSatisfy(FindFilter.all.allows))
        XCTAssertEqual(FindSource.allCases.filter(FindFilter.text.allows), [.pdf, .typed, .scan])
        XCTAssertEqual(FindSource.allCases.filter(FindFilter.handwriting.allows), [.handwriting])

        let pages = try FindFixtures.pages([(1, [(72, 400, "momentum")])])
        let pdf = [0: FindPdf.PageHits(hits: [FindPdf.Hit(boxes: [box(72, 100)])], width: 595, height: 842)]
        let ink = [0: [match(.handwriting, box(72, 600)), match(.handwriting, box(72, 100))]]
        func sources(_ filter: FindFilter) -> [FindSource] {
            FindMerge.matches(pages: pages, pdf: pdf, query: "momentum", filter: filter, extra: ink).map(\.source)
        }
        // Under All, the ink lying on the PDF word is the same hit.
        XCTAssertEqual(sources(.all), [.pdf, .typed, .handwriting])
        XCTAssertEqual(sources(.text), [.pdf, .typed])
        // Filtering comes first: with PDF off, both ink words are hits again.
        XCTAssertEqual(sources(.handwriting), [.handwriting, .handwriting])
    }
}
