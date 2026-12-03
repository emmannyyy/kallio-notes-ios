import XCTest
@testable import XoppCore

/// PDF-08: appending PDF pages (Xournal++ "Append new PDF pages").
final class AppendPdfTests: XCTestCase {
    func testTrailingPdfPagesStartAfterTheLastShownPage() {
        let document = documentFromPdf(filename: "a.pdf", pages: [(595, 842), (595, 842)])
        XCTAssertEqual(trailingPdfPages(document, pdfPageCount: 5), 2..<5)
        XCTAssertEqual(trailingPdfPages(document, pdfPageCount: 2), 2..<2)
        XCTAssertTrue(trailingPdfPages(document, pdfPageCount: 1).isEmpty)
        let blank = blankLinedDocument()
        XCTAssertEqual(trailingPdfPages(blank, pdfPageCount: 3), 0..<3)
    }

    func testAppendIsOneUndoStepAndSavesPageNumbers() throws {
        let document = documentFromPdf(filename: "a.pdf", pages: [(595, 842)])
        let history = History()
        let pages = makePdfPages(sizes: [(612, 792), (595, 842)], firstPdfPage: 1, filename: nil)
        let step = try XCTUnwrap(appendPages(document, pages))
        history.pushStructure(step, document: document, pages: [1, 2])
        XCTAssertEqual(document.pages.count, 3)
        guard case .pdf(let index, _, _) = document.pages[2].background else { return XCTFail("pdf") }
        XCTAssertEqual(index, 2)
        XCTAssertEqual(document.pages[1].width, 612)
        let saved = xmlText(document)
        XCTAssertTrue(saved.contains("pageno=\"2\""), saved)
        XCTAssertTrue(saved.contains("pageno=\"3\""), saved)
        // Only the first PDF background names the file.
        XCTAssertEqual(saved.components(separatedBy: "filename=").count - 1, 1, saved)
        let again = try loadModel(saved)
        XCTAssertEqual(again.pages.count, 3)
        _ = history.undo(document)
        XCTAssertEqual(document.pages.count, 1)
        XCTAssertFalse(xmlText(document).contains("pageno=\"2\""))
        _ = history.redo(document)
        XCTAssertEqual(document.pages.count, 3)
        XCTAssertNil(appendPages(document, []))
    }

    func testFirstPdfPagesOfABlankNotebookNameTheFile() throws {
        let document = blankLinedDocument()
        let pages = makePdfPages(sizes: [(595, 842)], firstPdfPage: 0, filename: "sheet.pdf")
        _ = try XCTUnwrap(appendPages(document, pages))
        let saved = xmlText(document)
        XCTAssertTrue(saved.contains("domain=\"absolute\" filename=\"sheet.pdf\" pageno=\"1\""), saved)
        guard case .pdf(0, let name, _) = document.pages[1].background else { return XCTFail("pdf") }
        XCTAssertEqual(name, "sheet.pdf")
    }
}
