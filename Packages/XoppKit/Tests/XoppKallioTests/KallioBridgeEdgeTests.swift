import Foundation
import KallioKit
import XCTest
import XoppCore
import XoppKallio

/// Rules the card's 16 tests do not reach: undo across a save, compaction, repairs, other writers' values.
final class KallioBridgeEdgeTests: KallioBridgeTestCase {
    private func ids(_ page: Page) -> [UInt64?] {
        page.layers.flatMap { $0.elements.map(\.id) }
    }

    /// A page deleted without ever being loaded, saved, then undone, comes back with its ink and picture.
    func testUndoOfUnloadedDeletedPageAfterSave() throws {
        let png = try testPicture("public.png", red: 0.6)
        let document = try xoppDocument(layers: [strokesXml(2), strokesXml(4), strokesXml(1)])
        _ = try insertElements(document, pageIndex: 1, elements: [testImage(png, x: 10)])
        _ = try KallioNotebook.create(at: file(), from: document, notebookId: nil, input: input())

        let notebook = try KallioNotebook.open(file())
        // Load the other pages, so the picture's asset is known to be unused after the delete.
        notebook.document.pages[0].load()
        notebook.document.pages[2].load()
        let id = notebook.document.pages[1].id
        let step = try XCTUnwrap(deletePage(notebook.document, 1))
        XCTAssertFalse(notebook.document.pages.contains { $0.id == id })
        let removed = try save(notebook)
        XCTAssertNil(removed.archive.entry("pages/\(id).kpage"))

        step.undo(notebook.document)
        XCTAssertEqual(notebook.document.pages[1].id, id)
        try save(notebook)
        let reopened = try KallioNotebook.open(file())
        let page = reopened.document.pages[1]
        XCTAssertEqual(page.id, id)
        XCTAssertNil(page.damage)
        XCTAssertEqual(page.layers[0].elements.count, 5)
        guard case .image(let box) = page.layers[0].elements[4] else { return XCTFail("image") }
        XCTAssertEqual(box.payload.decodedData(), png)
        try assertPassesCheck(file())
    }

    func testUnusedAssetIsDroppedWhenEveryPageIsKnown() throws {
        let png = try testPicture("public.png", red: 0.8)
        let document = blankDocument()
        _ = try insertElements(document, pageIndex: 0, elements: [testImage(png, x: 10)])
        let notebook = try KallioNotebook.create(at: file(), from: document, notebookId: nil, input: input())
        XCTAssertEqual(notebook.manifest.assets.count, 1)
        let edit = try replaceElement(document, pageIndex: 0, layerIndex: 0, index: 0, next: nil)
        let result = try save(notebook)
        XCTAssertTrue(result.manifest.assets.isEmpty)
        XCTAssertFalse(result.archive.entries.contains { $0.name.hasPrefix("assets/") })

        revertEdit(document, edit)
        let back = try save(notebook)
        XCTAssertEqual(back.manifest.assets.count, 1)
        try assertPassesCheck(file())
    }

    func testCompact() throws {
        let notebook = try KallioNotebook.create(
            at: file(), from: try xoppDocument(layers: [strokesXml(50), strokesXml(50)]), notebookId: nil,
            input: input()
        )
        XCTAssertNil(notebook.planCompact(force: false))
        _ = try insertStroke(notebook.document, pageIndex: 0, stroke: testStroke())
        try save(notebook)
        XCTAssertGreaterThan(notebook.archive.deadBytes, 0)
        let plan = try XCTUnwrap(notebook.planCompact(force: true))
        notebook.didCompact(try plan.run())
        XCTAssertEqual(notebook.archive.deadBytes, 0)
        _ = try insertStroke(notebook.document, pageIndex: 1, stroke: testStroke())
        try save(notebook)
        let reopened = try KallioNotebook.open(file())
        XCTAssertEqual(reopened.document.pages.map { $0.layers[0].elements.count }, [51, 51])
        try assertPassesCheck(file())
    }

    /// Zero and repeated ids are repaired when the page loads, and the page is then saved.
    func testRepairsIdsAndMissingLayers() throws {
        let pages = ["11111111-1111-4111-8111-111111111111", "22222222-2222-4222-8222-222222222222"]
        let paper = KBackground(type: "paper", style: "plain", color: 0xFFFF_FFFF)
        let manifest = KallioManifest(
            version: 1,
            id: "6f1c0b8e-2d4a-4e47-9a51-0c3b8f2e7d10",
            created: "2026-12-08T10:15:00.000Z",
            modified: "2026-12-08T10:15:00.000Z",
            generator: "test",
            pages: pages.map {
                KPageInfo(id: $0, width: 595, height: 842, background: paper, etag: "0000000000000001")
            }
        )
        let stroke = KStroke(color: 0xFF, width: 1000, points: [0, 0, 100, 100])
        let content = KPageContent(pageId: pages[0], layers: [KLayer(id: 5, elements: [
            KElement(id: 5, body: .stroke(stroke)),
            KElement(id: 0, body: .stroke(stroke)),
        ])])
        _ = try KallioZipWriter.writeNew([
            KallioZipItem(name: "mimetype", data: Data(kallioMimetype.utf8), method: .stored),
            KallioZipItem(name: "manifest.json", data: manifest.serialized(), method: .deflate),
            KallioZipItem(name: "pages/\(pages[0]).kpage", data: KallioPageCodec.encode(content), method: .deflate),
            KallioZipItem(
                name: "pages/\(pages[1]).kpage",
                data: KallioPageCodec.encode(KPageContent(pageId: pages[1])),
                method: .deflate
            ),
        ], to: file())

        let notebook = try KallioNotebook.open(file())
        notebook.document.pages[0].load()
        XCTAssertEqual(notebook.document.pages[1].layers.count, 1)
        let first = ids(notebook.document.pages[0])
        XCTAssertEqual(Set(first + [notebook.document.pages[0].layers[0].id]).count, 3)
        XCTAssertFalse(first.contains(0))
        let result = try save(notebook)
        XCTAssertEqual(result.writtenEntries.count, 3)
        XCTAssertNil(try notebook.planSave(input("")))
        try assertPassesCheck(file())
    }

    /// Tool names and enum numbers outside the schema survive, and foreign XML keeps its id.
    func testOtherWritersValuesSurvive() throws {
        let document = try xoppDocument(layers: [
            "<stroke tool=\"marker\" color=\"#000000ff\" width=\"1\">0 0 10 10</stroke>"
                + "<widget kind=\"clock\"><face>12</face></widget>",
        ])
        _ = try KallioNotebook.create(at: file(), from: document, notebookId: nil, input: input())
        let notebook = try KallioNotebook.open(file())
        let elements = notebook.document.pages[0].layers[0].elements
        XCTAssertEqual(elements[0].stroke?.tool, "marker")
        XCTAssertEqual(elements[1].kind, "unknown")
        let archive = notebook.archive
        let name = notebook.manifest.pages[0].entryName
        let before = try KallioPageCodec.decode(archive.read(name))

        // Rewrite the page with a tool and a cap number from the future.
        var changed = before
        changed.layers[0].elements.append(KElement(
            id: 99,
            body: .stroke(KStroke(tool: 7, color: 0xFF, width: 1000, points: [0, 0, 100, 100], cap: 9))
        ))
        _ = try KallioZipWriter.append(
            to: file(),
            base: archive,
            changed: [KallioZipItem(name: name, data: KallioPageCodec.encode(changed), method: .deflate)],
            removed: [],
            order: []
        )
        let other = try KallioNotebook.open(file())
        _ = try insertStroke(other.document, pageIndex: 0, stroke: testStroke())
        try save(other)

        let after = try KallioPageCodec.decode(KallioArchive.open(file()).read(name))
        XCTAssertEqual(Array(after.layers[0].elements.prefix(3)), changed.layers[0].elements)
    }

    /// A copy of an element this app cannot draw gets its own id.
    func testDuplicatedOpaquePageGetsNewIds() throws {
        let pageId = "11111111-1111-4111-8111-111111111111"
        let manifest = KallioManifest(
            version: 1,
            id: "6f1c0b8e-2d4a-4e47-9a51-0c3b8f2e7d10",
            created: "2026-12-08T10:15:00.000Z",
            modified: "2026-12-08T10:15:00.000Z",
            generator: "test",
            pages: [KPageInfo(
                id: pageId, width: 595, height: 842,
                background: KBackground(type: "paper", style: "plain", color: 0xFFFF_FFFF),
                etag: "0000000000000001"
            )]
        )
        let content = KPageContent(pageId: pageId, layers: [KLayer(id: 1, elements: [
            KElement(id: 2, unknown: Data([0x72, 0x00])),
        ])])
        _ = try KallioZipWriter.writeNew([
            KallioZipItem(name: "mimetype", data: Data(kallioMimetype.utf8), method: .stored),
            KallioZipItem(name: "manifest.json", data: manifest.serialized(), method: .deflate),
            KallioZipItem(name: "pages/\(pageId).kpage", data: KallioPageCodec.encode(content), method: .deflate),
        ], to: file())

        let notebook = try KallioNotebook.open(file())
        _ = try duplicatePage(notebook.document, 0)
        try save(notebook)
        let archive = try KallioArchive.open(file())
        let saved = try KallioManifest.parse(archive.read("manifest.json"))
        let elements = try saved.pages.map {
            try KallioPageCodec.decode(archive.read($0.entryName)).layers[0].elements[0]
        }
        XCTAssertEqual(elements[0].id, 2)
        XCTAssertNotEqual(elements[1].id, 2)
        XCTAssertEqual(elements.map(\.unknown), [Data([0x72, 0x00]), Data([0x72, 0x00])])
        try assertPassesCheck(file())
    }

    func testCoverAndPrefetch() throws {
        let png = try testPicture("public.png", red: 0.2)
        let document = try xoppDocument(layers: [strokesXml(3), strokesXml(3)])
        _ = try KallioNotebook.create(
            at: file(), from: document, notebookId: "6F1C0B8E-2D4A-4E47-9A51-0C3B8F2E7D10",
            input: input(cover: (png, 0))
        )
        let notebook = try KallioNotebook.open(file())
        XCTAssertEqual(notebook.notebookId, "6f1c0b8e-2d4a-4e47-9a51-0c3b8f2e7d10")
        XCTAssertEqual(notebook.manifest.cover?.path, "thumbs/cover.png")
        XCTAssertEqual(notebook.manifest.cover?.etag, notebook.manifest.pages[0].etag)
        XCTAssertNil(try notebook.planSave(input(cover: (png, 0))))
        notebook.prefetch(pageIndexes: [0, 1, 7])
        XCTAssertEqual(notebook.document.pages[1].layers[0].elements.count, 3)
        XCTAssertEqual(notebook.document.pages[0].layers[0].elements.count, 3)
        try assertPassesCheck(file())
    }
}
