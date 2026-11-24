import Foundation
import XCTest
import XoppCore
@testable import XoppRender

final class XournalImportMatchTests: XCTestCase {
    func testPickFilesHandlesXoppXojMultipleAndPdfOnly() {
        let a = URL(fileURLWithPath: "/tmp/first.xopp")
        let b = URL(fileURLWithPath: "/tmp/second.xoj")
        let p1 = URL(fileURLWithPath: "/tmp/one.pdf")
        let p2 = URL(fileURLWithPath: "/tmp/two.PDF")

        let both = PdfLookup.pickFiles([a, p1, b, p2])
        XCTAssertEqual(both.notebook, b)
        XCTAssertEqual(both.pdfs, [p1, p2])

        let pdfsOnly = PdfLookup.pickFiles([p1, p2])
        XCTAssertNil(pdfsOnly.notebook)
        XCTAssertEqual(pdfsOnly.pdfs, [p1, p2])
    }

    func testMatchingRulesFollowNotebookFlowsSpec() {
        let blank = blankLinedDocument()
        let p1 = URL(fileURLWithPath: "/tmp/Worksheet.pdf")
        let p2 = URL(fileURLWithPath: "/tmp/WORKSHEET.PDF")
        let p3 = URL(fileURLWithPath: "/tmp/Worksheet (1).pdf")
        let pOther = URL(fileURLWithPath: "/tmp/other.pdf")

        // Rule 1: blank paper ignores any picked PDF.
        XCTAssertEqual(PdfLookup.matchPickedPdf(for: blank, pickedPdfs: [p1]), .noneNeeded)

        let pdfDoc = documentFromPdf(
            filename: "/Users/sam/Downloads/Worksheet.pdf",
            pages: [(width: 595, height: 842), (width: 595, height: 842), (width: 595, height: 842)]
        )

        // Rule 3: exact basename match wins even among multiple PDFs.
        XCTAssertEqual(
            PdfLookup.matchPickedPdf(for: pdfDoc, pickedPdfs: [pOther, p1]),
            .matched(url: p1, expectedName: "Worksheet.pdf")
        )

        // Rule 4: case-insensitive match when exact is absent.
        XCTAssertEqual(
            PdfLookup.matchPickedPdf(for: pdfDoc, pickedPdfs: [pOther, p2]),
            .matched(url: p2, expectedName: "Worksheet.pdf")
        )

        // Rule 5: single picked PDF matches even under another name.
        XCTAssertEqual(
            PdfLookup.matchPickedPdf(for: pdfDoc, pickedPdfs: [p3]),
            .matched(url: p3, expectedName: "Worksheet.pdf")
        )

        // Rule 6: no PDF or multiple unmatched PDFs -> missing.
        XCTAssertEqual(
            PdfLookup.matchPickedPdf(for: pdfDoc, pickedPdfs: []),
            .missing(expectedName: "Worksheet.pdf")
        )
        XCTAssertEqual(
            PdfLookup.matchPickedPdf(for: pdfDoc, pickedPdfs: [pOther, p3]),
            .missing(expectedName: "Worksheet.pdf")
        )
    }

    func testExpectedPdfPageCountAndMismatchCopy() {
        let doc = documentFromPdf(
            filename: "Quiz.pdf",
            pages: [(width: 595, height: 842), (width: 595, height: 842), (width: 595, height: 842)]
        )
        XCTAssertEqual(PdfLookup.expectedPdfPageCount(doc), 3)
        XCTAssertEqual(PdfLookup.expectedPdfPageCount(blankLinedDocument()), 0)

        XCTAssertEqual(
            PdfLookup.pageCountMismatchMessage(notebookPages: 1, pdfPages: 3),
            "This notebook was written on a PDF with 1 page. The one you chose has 3 pages, so your writing may not line up with the right pages."
        )
        XCTAssertEqual(
            PdfLookup.pageCountMismatchMessage(notebookPages: 4, pdfPages: 1),
            "This notebook was written on a PDF with 4 pages. The one you chose has 1 page, so your writing may not line up with the right pages."
        )
    }
}
