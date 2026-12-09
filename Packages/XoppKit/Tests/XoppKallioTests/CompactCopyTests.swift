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

    func testCompactCopyUpdatesIdAndTitle() throws {
        _ = try KallioNotebook.create(
            at: file(),
            from: try xoppDocument(layers: [strokesXml(2)]),
            notebookId: nil,
            input: input("Original Title")
        )
        let notebook = try KallioNotebook.open(file())
        let new = UUID().uuidString.lowercased()
        let copy = file("renamed.kallio")

        try notebook.writeCompactCopy(to: copy, notebookId: new, title: "Copied Title")

        let reopened = try KallioNotebook.open(copy)
        XCTAssertEqual(reopened.notebookId, new)
        XCTAssertEqual(reopened.title, "Copied Title")
        XCTAssertEqual(notebook.title, "Original Title")
        try assertPassesCheck(copy)
    }

    func testCompactCopyPreservesDamagedPageBytes() throws {
        _ = try KallioNotebook.create(
            at: file(),
            from: try xoppDocument(layers: [strokesXml(3), strokesXml(2)]),
            notebookId: nil,
            input: input()
        )
        let damagedURL = file("damaged.kallio")
        var bytes = try Data(contentsOf: file())
        let archive = try KallioArchive.open(file())
        let openedClean = try KallioNotebook.open(file())
        let secondId = openedClean.manifest.pages[1].id
        let entryName = "pages/\(secondId).kpage"
        let entry = try XCTUnwrap(archive.entry(entryName), "missing \(entryName)")
        let headerOffset = Int(entry.localHeaderOffset)
        let nameLen = Int(bytes[headerOffset + 26]) | (Int(bytes[headerOffset + 27]) << 8)
        let extraLen = Int(bytes[headerOffset + 28]) | (Int(bytes[headerOffset + 29]) << 8)
        let payloadOffset = headerOffset + 30 + nameLen + extraLen
        bytes[payloadOffset] ^= 0xFF
        try bytes.write(to: damagedURL)

        let damaged = try KallioNotebook.open(damagedURL)
        let copy = file("damaged-copy.kallio")
        try damaged.writeCompactCopy(to: copy)

        let copyArchive = try KallioArchive.open(copy)
        XCTAssertNotNil(copyArchive.entry(entryName), "damaged page raw bytes must remain in the copy")

        let reopened = try KallioNotebook.open(copy)
        loadAll(reopened.document)
        XCTAssertNil(reopened.document.pages[0].damage)
        XCTAssertEqual(reopened.document.pages[0].layers.first?.elements.count, 3)
        XCTAssertNotNil(reopened.document.pages[1].damage)
    }
}
