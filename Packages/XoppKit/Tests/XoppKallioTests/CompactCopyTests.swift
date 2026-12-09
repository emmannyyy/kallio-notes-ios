import Foundation
import KallioKit
import XCTest
import XoppCore
import XoppKallio

/// Card 106: `KallioNotebook.writeCompactCopy(to:)`, the file "Save a copy" hands out.
final class CompactCopyTests: KallioBridgeTestCase {
    func testCompactCopyAfterTwoAppends() throws {
        _ = try KallioNotebook.create(
            at: file(),
            from: try xoppDocument(layers: [strokesXml(3), strokesXml(2)]),
            notebookId: nil,
            input: input()
        )
        let notebook = try KallioNotebook.open(file())
        _ = try insertStroke(notebook.document, pageIndex: 0, stroke: testStroke())
        try save(notebook)
        _ = try insertStroke(notebook.document, pageIndex: 1, stroke: testStroke([(20, 30), (80, 60)]))
        try save(notebook)

        let grown = try KallioArchive.open(file())
        XCTAssertGreaterThan(grown.deadBytes, 0, "two appends must leave dead bytes")
        let originalBytes = try Data(contentsOf: file())

        let copy = file("copy.kallio")
        try notebook.writeCompactCopy(to: copy)

        let compacted = try KallioArchive.open(copy)
        XCTAssertEqual(compacted.deadBytes, 0)
        XCTAssertEqual(compacted.commitPoint, compacted.fileSize)
        XCTAssertEqual(compacted.entries.map(\.name), grown.entries.map(\.name), "same live entries")
        XCTAssertEqual(try Data(contentsOf: file()), originalBytes, "the notebook's own file is untouched")
        XCTAssertEqual(try Data(contentsOf: copy).prefix(4), Data([0x50, 0x4B, 0x03, 0x04]))

        // The copy holds the same notebook: every stroke of both appends, the same titles and ids.
        let reopened = try KallioNotebook.open(copy)
        loadAll(reopened.document)
        loadAll(notebook.document)
        assertClose(notebook.document, reopened.document)
        XCTAssertEqual(reopened.notebookId, notebook.notebookId)

        try assertPassesCheck(copy)
    }

    /// An import whose file already belongs to a notebook in the library becomes its own notebook.
    func testCompactCopyWithANewNotebookId() throws {
        _ = try KallioNotebook.create(at: file(), from: try xoppDocument(layers: [strokesXml(2)]), notebookId: nil, input: input())
        let notebook = try KallioNotebook.open(file())
        let old = notebook.notebookId
        let taken = Set(notebook.manifest.pages.map(\.id))
        let new = UUID().uuidString.lowercased()

        let copy = file("copy.kallio")
        try notebook.writeCompactCopy(to: copy, notebookId: new)

        let reopened = try KallioNotebook.open(copy)
        XCTAssertEqual(reopened.notebookId, new)
        XCTAssertEqual(reopened.title, notebook.title)
        XCTAssertEqual(Set(reopened.manifest.pages.map(\.id)), taken, "page ids are kept")
        XCTAssertNotEqual(reopened.notebookId, old)
        loadAll(reopened.document)
        XCTAssertEqual(reopened.document.pages.count, 1)
        try assertPassesCheck(copy)
        try assertPassesCheck(file())
    }
}
