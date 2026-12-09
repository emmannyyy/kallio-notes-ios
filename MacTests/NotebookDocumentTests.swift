import AppKit
import XCTest
import XoppCore
@testable import KallioMac

final class NotebookDocumentTests: XCTestCase {
    private func resource(_ name: String, _ ext: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: ext))
    }

    func testImportingAXoppThenSavingKeepsPagesLayersAndElements() throws {
        let document = try NotebookDocument(importingXopp: resource("doc", "xopp"))
        XCTAssertGreaterThan(document.model.pages.count, 0)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent("doc.kallio")
        try document.writeSafely(to: target, ofType: NotebookDocument.kallioType, for: .saveAsOperation)
        let fresh = try NotebookDocument(contentsOf: target, ofType: NotebookDocument.kallioType)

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

    func testEveryInitialiserSetsTheNotebookFileType() throws {
        XCTAssertEqual(NotebookDocument().fileType, NotebookDocument.kallioType)
        XCTAssertEqual(NotebookDocument(whiteboard: ()).fileType, NotebookDocument.kallioType)
        let pdf = try resource("three-pages", "pdf")
        XCTAssertEqual(try NotebookDocument(importingPDF: pdf).fileType, NotebookDocument.kallioType)
        let xopp = try resource("doc", "xopp")
        XCTAssertEqual(try NotebookDocument(importingXopp: xopp).fileType, NotebookDocument.kallioType)
    }

    func testImportingGarbageThrowsACorruptFileError() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).xopp")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        try Data("this is not a notebook".utf8).write(to: url)
        XCTAssertThrowsError(try NotebookDocument(importingXopp: url)) { error in
            XCTAssertEqual((error as? CocoaError)?.code, .fileReadCorruptFile)
        }
    }
}
