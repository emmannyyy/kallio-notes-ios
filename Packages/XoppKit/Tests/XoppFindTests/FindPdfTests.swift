import PDFKit
import XCTest
import XoppCore
@testable import XoppFind

final class FindPdfTests: XCTestCase {
    private func document(_ pages: [[String]]) throws -> PDFDocument {
        try XCTUnwrap(PDFDocument(data: FindFixtures.pdf(pages)))
    }

    func testFindsTextOnEveryPageWithBoxesAndSnippets() throws {
        let pdf = try document([
            ["Chapter one", "Momentum is conserved in every collision."],
            ["Nothing here"],
            ["The momentum of a trolley"],
        ])
        let hits = FindPdf.search(pdf, query: "momentum")
        XCTAssertEqual(hits.keys.sorted(), [0, 2])
        let first = try XCTUnwrap(hits[0])
        XCTAssertEqual(first.width, 595, accuracy: 0.5)
        XCTAssertEqual(first.height, 842, accuracy: 0.5)
        XCTAssertEqual(first.hits.count, 1)
        let box = try XCTUnwrap(first.hits[0].boxes.first)
        // The second line sits at 136 pt from the top (baseline), 18 pt type.
        XCTAssertEqual(box.minX, 72, accuracy: 3)
        XCTAssertGreaterThan(box.minY, 112)
        XCTAssertLessThan(box.maxY, 148)
        XCTAssertGreaterThan(box.maxX - box.minX, 50)
        let snippet = try XCTUnwrap(first.hits[0].snippet)
        XCTAssertTrue(snippet.text.contains("Momentum is conserved"), snippet.text)
        XCTAssertEqual((snippet.text as NSString).substring(with: snippet.highlight), "Momentum")
    }

    func testOnlyTheFirstHitOfAPageCarriesASnippet() throws {
        let pdf = try document([["force and motion", "net force", "force"]])
        let hits = try XCTUnwrap(FindPdf.search(pdf, query: "force")[0]).hits
        XCTAssertEqual(hits.count, 3)
        XCTAssertEqual(hits.filter { $0.snippet != nil }.count, 1)
        let first = try XCTUnwrap(hits.first { $0.snippet != nil })
        let topmost = hits.compactMap { $0.boxes.first?.minY }.min()
        XCTAssertEqual(first.boxes.first?.minY, topmost)
    }

    func testPhraseSplitAcrossLinesHasOneBoxPerLine() throws {
        let pdf = try document([["the price elasticity", "of demand is high"]])
        let found = try XCTUnwrap(FindPdf.search(pdf, query: "elasticity of demand")[0])
        XCTAssertEqual(found.hits.count, 1)
        XCTAssertEqual(found.hits[0].boxes.count, 2)
        XCTAssertLessThan(found.hits[0].boxes[0].minY, found.hits[0].boxes[1].minY)
        let snippet = try XCTUnwrap(found.hits[0].snippet)
        XCTAssertEqual((snippet.text as NSString).substring(with: snippet.highlight), "elasticity of demand")
        // A phrase on one line is still one hit, and a wrapped single word is not invented.
        XCTAssertEqual(FindPdf.search(pdf, query: "the price elasticity")[0]?.hits.count, 1)
        XCTAssertEqual(FindPdf.search(pdf, query: "demand is high")[0]?.hits.count, 1)
        XCTAssertNil(FindPdf.search(pdf, query: "elasticityof")[0])
    }

    func testDiacriticsAndCaseAreIgnored() throws {
        let pdf = try document([["Schrödinger café"]])
        XCTAssertEqual(FindPdf.search(pdf, query: "cafe")[0]?.hits.count, 1)
        XCTAssertEqual(FindPdf.search(pdf, query: "schrodinger")[0]?.hits.count, 1)
    }

    func testRotatedPageBoxesStayInsideTheRotatedPage() throws {
        let pdf = try document([["Momentum"]])
        try XCTUnwrap(pdf.page(at: 0)).rotation = 90
        let rotated = try XCTUnwrap(PDFDocument(data: try XCTUnwrap(pdf.dataRepresentation())))
        let found = try XCTUnwrap(FindPdf.search(rotated, query: "momentum")[0])
        XCTAssertEqual(found.width, 842, accuracy: 0.5)
        XCTAssertEqual(found.height, 595, accuracy: 0.5)
        let box = try XCTUnwrap(found.hits.first?.boxes.first)
        XCTAssertGreaterThanOrEqual(box.minX, 0)
        XCTAssertGreaterThanOrEqual(box.minY, 0)
        XCTAssertLessThanOrEqual(box.maxX, found.width)
        XCTAssertLessThanOrEqual(box.maxY, found.height)
        // Turned a quarter clockwise, the word reads top to bottom near the right edge.
        XCTAssertGreaterThan(box.maxY - box.minY, box.maxX - box.minX)
        XCTAssertGreaterThan(box.minX, found.width / 2)
    }

    func testScanDetectionAndEmptyQuery() throws {
        XCTAssertTrue(FindPdf.isScan(try document([[], []])))
        XCTAssertFalse(FindPdf.isScan(try document([[], ["text"]])))
        XCTAssertTrue(FindPdf.search(try document([["text"]]), query: "").isEmpty)
    }
}
