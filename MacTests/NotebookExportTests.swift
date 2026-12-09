import AppKit
import CoreGraphics
import XCTest
import XoppCore
@testable import KallioMac

final class NotebookExportTests: XCTestCase {
    private func resource(_ name: String, _ ext: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: ext))
    }

    private func importedPDF() throws -> NotebookDocument {
        let url = try resource("three-pages", "pdf")
        return try NotebookDocument(importingPDF: url)
    }

    private func pdf(_ data: Data) -> CGPDFDocument? {
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGPDFDocument(provider)
    }

    private func pageCount(_ data: Data) -> Int {
        pdf(data)?.numberOfPages ?? 0
    }

    // MARK: - PDF

    func testExportOfANotebookIsAPDFWithTheSamePages() throws {
        let document = try NotebookDocument(importingXopp: resource("doc", "xopp"))

        let snapshot = try NotebookExport.snapshot(document.model)
        let data = try NotebookExport.makePDF(snapshot: snapshot, pdfURL: document.backgroundPDFURL)

        XCTAssertEqual(data.prefix(4), Data("%PDF".utf8))
        XCTAssertEqual(pageCount(data), document.model.pages.count)
    }

    func testExportOfAPDFNotebookKeepsTheSourcePageSize() throws {
        let source = try resource("three-pages", "pdf")
        let document = try NotebookDocument(importingPDF: source)

        let snapshot = try NotebookExport.snapshot(document.model)
        let data = try NotebookExport.makePDF(snapshot: snapshot, pdfURL: document.backgroundPDFURL)

        XCTAssertEqual(pageCount(data), 3)
        let sourcePage = try XCTUnwrap(pdf(try Data(contentsOf: source))?.page(at: 1))
        let exportedPage = try XCTUnwrap(pdf(data)?.page(at: 1))
        let sourceBox = sourcePage.getBoxRect(.mediaBox)
        let exportedBox = exportedPage.getBoxRect(.mediaBox)
        XCTAssertEqual(exportedBox.width, sourceBox.width, accuracy: 0.5)
        XCTAssertEqual(exportedBox.height, sourceBox.height, accuracy: 0.5)
    }

    func testOnPageReportsEveryPageInOrder() throws {
        let document = try importedPDF()
        let snapshot = try NotebookExport.snapshot(document.model)

        var pages: [(page: Int, total: Int)] = []
        _ = try NotebookExport.makePDF(snapshot: snapshot, pdfURL: document.backgroundPDFURL) { page, total in
            pages.append((page, total))
        }

        XCTAssertEqual(pages.map(\.page), [1, 2, 3])
        XCTAssertEqual(pages.map(\.total), [3, 3, 3])
    }

    func testSnapshotIsFrozenWhenItIsTaken() throws {
        let document = try importedPDF()
        let pdfURL = document.backgroundPDFURL
        let snapshot = try NotebookExport.snapshot(document.model)

        document.model.pages.removeAll()

        let data = try NotebookExport.makePDF(snapshot: snapshot, pdfURL: pdfURL)
        XCTAssertEqual(pageCount(data), 3)
    }

    func testAnEmptySnapshotThrows() {
        XCTAssertThrowsError(try NotebookExport.makePDF(snapshot: Data(), pdfURL: nil)) { error in
            XCTAssertEqual((error as? CocoaError)?.code, .fileWriteUnknown)
        }
    }

    // MARK: - Export for Xournal++

    func testExportForXournalMakesABareXoppWithoutAPDF() throws {
        let snapshot = try NotebookExport.snapshot(NotebookDocument().model)

        let file = try NotebookExport.xournalFile(snapshot: snapshot, title: "Lecture 3", pdfURL: nil)

        XCTAssertTrue(file.name.hasSuffix(".xopp"), file.name)
        XCTAssertEqual(file.data.prefix(2), Data([0x1F, 0x8B]))
    }

    func testExportForXournalZipsANotebookThatDrawsOnAPDF() throws {
        let document = try importedPDF()
        let snapshot = try NotebookExport.snapshot(document.model)

        let file = try NotebookExport.xournalFile(
            snapshot: snapshot,
            title: "Lecture 3",
            pdfURL: try resource("three-pages", "pdf")
        )

        XCTAssertTrue(file.name.hasSuffix(".zip"), file.name)
        XCTAssertEqual(file.data.prefix(2), Data("PK".utf8))
    }

    // MARK: - Names

    func testPDFFileNameDropsANotebookExtension() {
        XCTAssertEqual(NotebookExport.pdfFileName(title: "Lecture 3"), "Lecture 3.pdf")
        XCTAssertEqual(NotebookExport.pdfFileName(title: "Lecture 3.xopp"), "Lecture 3.pdf")
        XCTAssertEqual(NotebookExport.pdfFileName(title: "Lecture 3.kallio"), "Lecture 3.pdf")
    }

    // MARK: - Print

    func testPrintOperationCarriesThePagesTheTitleAndTheSettings() throws {
        let document = try importedPDF()

        let operation = try document.printOperation(withSettings: [.copies: 2])

        XCTAssertNotNil(operation.view)
        XCTAssertEqual(operation.jobTitle, document.displayName)
        XCTAssertEqual(operation.printInfo.dictionary()[NSPrintInfo.AttributeKey.copies.rawValue] as? Int, 2)
    }
}
