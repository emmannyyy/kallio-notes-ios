import AppKit
import XCTest
import XoppCore
@testable import KallioMac

final class NotebookDocumentTests: XCTestCase {
    private func resource(_ name: String, _ ext: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: ext))
    }

    func testReadThenWriteKeepsPagesLayersAndElements() throws {
        let data = try Data(contentsOf: resource("doc", "xopp"))
        let document = NotebookDocument()
        try document.read(from: data, ofType: NotebookDocument.xoppType)
        XCTAssertGreaterThan(document.model.pages.count, 0)

        let written = try document.data(ofType: NotebookDocument.xoppType)
        let fresh = NotebookDocument()
        try fresh.read(from: written, ofType: NotebookDocument.xoppType)

        XCTAssertEqual(fresh.model.pages.count, document.model.pages.count)
        for (original, roundTripped) in zip(document.model.pages, fresh.model.pages) {
            XCTAssertEqual(roundTripped.layers.count, original.layers.count)
            for (originalLayer, roundTrippedLayer) in zip(original.layers, roundTripped.layers) {
                XCTAssertEqual(roundTrippedLayer.elements.count, originalLayer.elements.count)
            }
        }
    }

    func testImportingPDFMakesOnePagePerPDFPage() throws {
        let url = try resource("three-pages", "pdf")
        let document = try NotebookDocument(importingPDF: url)

        XCTAssertEqual(document.model.pages.count, 3)
        XCTAssertNil(document.fileURL)
        XCTAssertEqual(document.pdfSourceURL, url)
        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertEqual(document.displayName, "three-pages")
    }

    func testWriteSafelyCopiesThePDFBesideTheNotebookOnce() throws {
        let pdf = try resource("three-pages", "pdf")
        let document = try NotebookDocument(importingPDF: pdf)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let notebook = folder.appendingPathComponent("Notebook.xopp")
        let copiedPDF = folder.appendingPathComponent("three-pages.pdf")

        try document.writeSafely(to: notebook, ofType: NotebookDocument.xoppType, for: .saveAsOperation)
        XCTAssertTrue(FileManager.default.fileExists(atPath: notebook.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: copiedPDF.path))

        let date = Date(timeIntervalSince1970: 1_000_000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: copiedPDF.path)

        // A second save must not overwrite the PDF that is already beside the notebook.
        try document.writeSafely(to: notebook, ofType: NotebookDocument.xoppType, for: .saveAsOperation)
        let attributes = try FileManager.default.attributesOfItem(atPath: copiedPDF.path)
        XCTAssertEqual(attributes[.modificationDate] as? Date, date)
    }

    func testEveryInitialiserSetsTheNotebookFileType() throws {
        XCTAssertEqual(NotebookDocument().fileType, NotebookDocument.xoppType)
        XCTAssertEqual(NotebookDocument(whiteboard: ()).fileType, NotebookDocument.xoppType)
        let pdf = try resource("three-pages", "pdf")
        XCTAssertEqual(try NotebookDocument(importingPDF: pdf).fileType, NotebookDocument.xoppType)
    }

    func testReadingGarbageThrowsACorruptFileError() {
        let document = NotebookDocument()
        XCTAssertThrowsError(
            try document.read(from: Data("this is not a notebook".utf8), ofType: NotebookDocument.xoppType)
        ) { error in
            XCTAssertEqual((error as? CocoaError)?.code, .fileReadCorruptFile)
        }
    }
}
