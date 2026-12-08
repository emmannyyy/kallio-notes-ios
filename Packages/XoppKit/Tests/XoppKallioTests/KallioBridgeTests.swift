import Foundation
import KallioKit
import XCTest
import XoppCore
import XoppKallio

/// Card 104. Tests 1–16 are the card's, in its order.
final class KallioBridgeTests: KallioBridgeTestCase {
    private let fixtures = [
        "images-v4", "images-v5", "latex-multiline", "latex-v4", "latex-v5", "layers", "links", "pages",
        "relative-paths", "strokes", "text-v4", "text-v5", "web-board",
    ]

    private func fixture(_ name: String) throws -> XoppDocument {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: name, withExtension: "xopp", subdirectory: "Fixtures"),
            name
        )
        return try read(data: Data(contentsOf: url))
    }

    private func etag(_ notebook: KallioNotebook, _ index: Int) -> String {
        notebook.manifest.pages[index].etag
    }

    private func strokeCount(_ page: Page) -> Int {
        page.layers.reduce(0) { $0 + $1.elements.count }
    }

    private var bigDocument: XoppDocument {
        get throws {
            try xoppDocument(layers: (0..<300).map { strokesXml(20, seed: $0) })
        }
    }

    func testFixturesRoundTrip() throws {
        var written: [URL] = []
        for name in fixtures {
            let original = try fixture(name)
            let first = file("\(name).kallio")
            _ = try KallioNotebook.create(at: first, from: try fixture(name), notebookId: nil, input: input(name))
            let reopened = try KallioNotebook.open(first)
            loadAll(reopened.document)
            XCTAssertTrue(reopened.document.pages.allSatisfy { $0.damage == nil }, name)
            assertClose(original, reopened.document)

            let signature = modelSignature(reopened.document)
            let second = file("\(name)-again.kallio")
            _ = try KallioNotebook.create(at: second, from: reopened.document, notebookId: nil, input: input(name))
            let again = try KallioNotebook.open(second)
            loadAll(again.document)
            XCTAssertEqual(modelSignature(again.document), signature, "\(name): not idempotent")
            written += [first, second]
        }
        for url in written { try assertPassesCheck(url) }
    }

    func testOpenIsLazy() throws {
        _ = try KallioNotebook.create(at: file(), from: try bigDocument, notebookId: nil, input: input())
        let notebook = try KallioNotebook.open(file())
        let pages = notebook.document.pages
        XCTAssertEqual(pages.count, 300)
        XCTAssertTrue(pages.allSatisfy { !$0.isLoaded })
        for page in pages {
            XCTAssertEqual(page.width, 595)
            XCTAssertEqual(page.height, 842)
            XCTAssertEqual(page.background, .solid(color: white, style: "lined", config: ""))
        }
        XCTAssertTrue(pages.allSatisfy { !$0.isLoaded })
        XCTAssertEqual(strokeCount(pages[150]), 20)
        XCTAssertEqual(pages.indices.filter { pages[$0].isLoaded }, [150])
    }

    func testAppendSavesOnePage() throws {
        _ = try KallioNotebook.create(at: file(), from: try bigDocument, notebookId: nil, input: input())
        let notebook = try KallioNotebook.open(file())
        let id = notebook.document.pages[150].id
        let before = etag(notebook, 150)
        let neighbour = etag(notebook, 149)

        _ = try insertStroke(notebook.document, pageIndex: 150, stroke: testStroke())
        let result = try save(notebook)
        XCTAssertEqual(result.writtenEntries.sorted(), ["manifest.json", "pages/\(id).kpage"])
        XCTAssertLessThan(result.bytesAppended, 200_000)

        let reopened = try KallioNotebook.open(file())
        XCTAssertEqual(strokeCount(reopened.document.pages[150]), 21)
        XCTAssertNotEqual(etag(reopened, 150), before)
        XCTAssertEqual(etag(reopened, 149), neighbour)
        try assertPassesCheck(file())
    }

    func testNothingChangedNoPlan() throws {
        _ = try KallioNotebook.create(
            at: file(),
            from: try xoppDocument(layers: [strokesXml(3), strokesXml(2)]),
            notebookId: nil,
            input: input()
        )
        let notebook = try KallioNotebook.open(file())
        XCTAssertNil(try notebook.planSave(input()))
        XCTAssertEqual(strokeCount(notebook.document.pages[0]), 3)
        XCTAssertNil(try notebook.planSave(input()))
    }

    func testPageStructureEdits() throws {
        let layers = (0..<7).map { strokesXml($0 + 1) }
        _ = try KallioNotebook.create(at: file(), from: try xoppDocument(layers: layers), notebookId: nil, input: input())
        let notebook = try KallioNotebook.open(file())
        let document = notebook.document
        var expected = document.pages.map(\.id)

        _ = try XCTUnwrap(deletePage(document, 2))
        let deleted = expected.remove(at: 2)
        _ = try XCTUnwrap(movePage(document, from: 5, to: 0))
        expected.insert(expected.remove(at: 5), at: 0)
        _ = try duplicatePage(document, 3)
        let copy = document.pages[4].id
        XCTAssertFalse(expected.contains(copy))
        XCTAssertNotEqual(copy, deleted)
        expected.insert(copy, at: 4)
        let counts = document.pages.map(strokeCount)
        try save(notebook)

        let reopened = try KallioNotebook.open(file())
        XCTAssertEqual(reopened.document.pages.map(\.id), expected)
        XCTAssertEqual(reopened.document.pages.map(strokeCount), counts)
        XCTAssertNil(reopened.archive.entry("pages/\(deleted).kpage"))
        try assertPassesCheck(file())
    }

    func testIdsStable() throws {
        _ = try KallioNotebook.create(at: file(), from: try xoppDocument(layers: [strokesXml(5)]), notebookId: nil, input: input())
        let notebook = try KallioNotebook.open(file())
        let layer = notebook.document.pages[0].layers[0]
        let ids = layer.elements.map(\.id)
        let layerId = layer.id
        let moved = translateElement(layer.elements[2], 15, 25)
        _ = try replaceElement(notebook.document, pageIndex: 0, layerIndex: 0, index: 2, next: moved)
        try save(notebook)

        let reopened = try KallioNotebook.open(file())
        let after = reopened.document.pages[0].layers[0]
        XCTAssertEqual(after.id, layerId)
        XCTAssertEqual(after.elements.map(\.id), ids)
        XCTAssertEqual(after.elements[2].stroke?.points.first?.x, moved.stroke?.points.first?.x)
        XCTAssertEqual(after.elements[2].stroke?.points.first?.y, moved.stroke?.points.first?.y)
    }

    func testUnknownsPreserved() throws {
        let first = "11111111-1111-4111-8111-111111111111"
        let second = "22222222-2222-4222-8222-222222222222"
        let paper = KBackground(type: "paper", style: "plain", color: 0xFFFF_FFFF, config: "")
        let manifest = KallioManifest(
            version: 1,
            id: "6f1c0b8e-2d4a-4e47-9a51-0c3b8f2e7d10",
            title: "Future",
            created: "2026-12-08T10:15:00.000Z",
            modified: "2026-12-08T10:15:00.000Z",
            generator: "test",
            pages: [
                KPageInfo(id: first, width: 595, height: 842, background: paper, etag: "0000000000000001",
                          extra: ["zoom": .number(2)]),
                KPageInfo(id: second, width: 595, height: 842, background: KBackground(type: "hologram"),
                          etag: "0000000000000002"),
            ],
            extra: ["future": .number(1)]
        )
        let marker = Data([0xF8, 0x06, 0x2A])
        let future = Data([0x72, 0x00])
        let content = KPageContent(pageId: first, layers: [KLayer(id: 10, elements: [
            KElement(id: 11, body: .stroke(KStroke(color: 0xFF, width: 1000, points: [0, 0, 5000, 5000], unknown: marker))),
            KElement(id: 12, unknown: future),
        ])])
        let other = KPageContent(pageId: second, layers: [KLayer(id: 20)])
        let notes = Data("keep me".utf8)
        _ = try KallioZipWriter.writeNew([
            KallioZipItem(name: "mimetype", data: Data(kallioMimetype.utf8), method: .stored),
            KallioZipItem(name: "manifest.json", data: manifest.serialized(), method: .deflate),
            KallioZipItem(name: "pages/\(first).kpage", data: KallioPageCodec.encode(content), method: .deflate),
            KallioZipItem(name: "pages/\(second).kpage", data: KallioPageCodec.encode(other), method: .deflate),
            KallioZipItem(name: "extra/notes.txt", data: notes, method: .stored),
        ], to: file())
        let untouched = try KallioArchive.open(file()).readCompressed("pages/\(second).kpage")

        let notebook = try KallioNotebook.open(file())
        XCTAssertEqual(notebook.document.pages[1].background, .solid(color: white, style: "plain", config: ""))
        // Move the stroke too: an id keeps its unknown fields.
        let stroke = notebook.document.pages[0].layers[0].elements[0]
        _ = try replaceElement(
            notebook.document, pageIndex: 0, layerIndex: 0, index: 0, next: translateElement(stroke, 1, 1)
        )
        _ = try insertStroke(notebook.document, pageIndex: 0, stroke: testStroke())
        try save(notebook)

        let archive = try KallioArchive.open(file())
        let saved = try KallioManifest.parse(archive.read("manifest.json"))
        XCTAssertEqual(saved.extra["future"], .number(1))
        XCTAssertEqual(saved.pages[0].extra["zoom"], .number(2))
        XCTAssertEqual(saved.pages[1].background.type, "hologram")
        XCTAssertEqual(saved.pages[1].etag, "0000000000000002")
        XCTAssertEqual(try archive.read("extra/notes.txt"), notes)
        XCTAssertEqual(try archive.readCompressed("pages/\(second).kpage"), untouched)
        let page = try KallioPageCodec.decode(archive.read("pages/\(first).kpage"))
        let elements = page.layers[0].elements
        XCTAssertEqual(elements.map(\.id).prefix(2), [11, 12])
        XCTAssertEqual(elements.count, 3)
        guard case .stroke(let kept) = elements[0].body else { return XCTFail("stroke") }
        XCTAssertEqual(kept.unknown, marker)
        XCTAssertEqual(kept.points, [100, 100, 5100, 5100])
        XCTAssertEqual(elements[1].body, .none)
        XCTAssertEqual(elements[1].unknown, future)
        try assertPassesCheck(file())
    }

    func testDamagedPageKept() throws {
        let layers = [strokesXml(8), strokesXml(30)]
        _ = try KallioNotebook.create(at: file(), from: try xoppDocument(layers: layers), notebookId: nil, input: input())
        let clean = try KallioArchive.open(file())
        let manifest = try KallioManifest.parse(clean.read("manifest.json"))
        let name = manifest.pages[1].entryName
        let entry = try XCTUnwrap(clean.entry(name))
        let at = Int(entry.localHeaderOffset) + 30 + name.utf8.count + Int(entry.compressedSize) / 2
        var bytes = try Data(contentsOf: file())
        bytes[at] ^= 0xFF
        try bytes.write(to: file())
        let broken = try KallioArchive.open(file()).readCompressed(name)

        let notebook = try KallioNotebook.open(file())
        XCTAssertEqual(notebook.document.pages[1].layers.count, 0)
        XCTAssertNotNil(notebook.document.pages[1].damage)
        XCTAssertEqual(strokeCount(notebook.document.pages[0]), 8)
        XCTAssertNil(notebook.document.pages[0].damage)
        _ = try insertStroke(notebook.document, pageIndex: 0, stroke: testStroke())
        let result = try save(notebook)
        XCTAssertFalse(result.writtenEntries.contains(name))

        let after = try KallioArchive.open(file())
        XCTAssertEqual(after.entry(name), entry)
        XCTAssertEqual(try after.readCompressed(name), broken)
        XCTAssertEqual(try KallioManifest.parse(after.read("manifest.json")).pages[1], manifest.pages[1])
    }

    func testBookmarksAndTitle() throws {
        let document = try xoppDocument(layers: ["", "", ""])
        let ids = document.pages.map(\.id)
        let bookmarks = [ids[0]: "Intro", ids[2]: ""]
        _ = try KallioNotebook.create(
            at: file(), from: document, notebookId: nil, input: input("Bio", bookmarks: bookmarks)
        )
        let reopened = try KallioNotebook.open(file())
        XCTAssertEqual(reopened.bookmarks, bookmarks)
        XCTAssertEqual(reopened.title, "Bio")
        XCTAssertNil(try reopened.planSave(input("Bio", bookmarks: bookmarks)))

        try save(reopened, input("Bio 2", bookmarks: [ids[1]: "Cells"]))
        let again = try KallioNotebook.open(file())
        XCTAssertEqual(again.title, "Bio 2")
        XCTAssertEqual(again.bookmarks, [ids[1]: "Cells"])
    }

    func testPdfAsset() throws {
        let pdf = file("lecture.pdf")
        try testPdf(pages: 3, to: pdf)
        let original = try Data(contentsOf: pdf)
        let document = documentFromPdf(filename: "lecture.pdf", pages: Array(repeating: (200, 300), count: 3))
        let notebook = try KallioNotebook.create(at: file(), from: document, notebookId: nil, input: input(pdf: pdf))

        XCTAssertEqual(notebook.manifest.assets.count, 1)
        let (sha, asset) = try XCTUnwrap(notebook.manifest.assets.first)
        XCTAssertEqual(asset.type, "application/pdf")
        XCTAssertEqual(asset.size, original.count)
        XCTAssertEqual(asset.name, "lecture.pdf")
        XCTAssertEqual(notebook.archive.entry(asset.path)?.method, .stored)
        XCTAssertEqual(notebook.manifest.pages.map(\.background.asset), [sha, sha, sha])
        XCTAssertEqual(notebook.manifest.pages.map(\.background.page), [0, 1, 2])

        let reopened = try KallioNotebook.open(file())
        XCTAssertEqual(reopened.pdfAsset?.sha, sha)
        XCTAssertEqual(reopened.pdfAsset?.name, "lecture.pdf")
        XCTAssertEqual(
            reopened.document.pages[2].background,
            .pdf(pageIndex: 2, filename: "lecture.pdf", domain: "absolute")
        )
        let out = file("extracted.pdf")
        try reopened.extractPdf(to: out)
        XCTAssertEqual(try Data(contentsOf: out), original)
        XCTAssertNil(try reopened.planSave(input(pdf: out)))
        // Without the file the stored reference stays.
        XCTAssertNil(try reopened.planSave(input()))

        _ = try insertStroke(reopened.document, pageIndex: 1, stroke: testStroke())
        let result = try save(reopened, input(pdf: out))
        XCTAssertFalse(result.writtenEntries.contains { $0.hasPrefix("assets/") })
        XCTAssertEqual(result.manifest.assets.keys.sorted(), [sha])
        XCTAssertEqual(result.manifest.pages.map(\.background.asset), [sha, sha, sha])
        try assertPassesCheck(file())
    }

    func testImagesAndLatex() throws {
        let png = try testPicture("public.png", red: 0.9)
        let jpeg = try testPicture("public.jpeg", red: 0.5)
        let gif = try testPicture("com.compuserve.gif", red: 0.1)
        let formula = try testPicture("public.png", red: 0.3)
        let document = blankDocument()
        _ = try insertElements(document, pageIndex: 0, elements: [
            testImage(png, x: 0),
            testImage(jpeg, x: 20),
            testImage(gif, x: 40),
            testImage(formula, x: 60, latex: "a^2 + b^2"),
            testImage(png, x: 80),
        ])
        _ = try KallioNotebook.create(at: file(), from: document, notebookId: nil, input: input())

        let reopened = try KallioNotebook.open(file())
        let boxes = reopened.document.pages[0].layers[0].elements.compactMap { element -> ImageBox? in
            if case .image(let box) = element { return box }
            return nil
        }
        XCTAssertEqual(boxes.count, 5)
        XCTAssertEqual(boxes[0].payload.decodedData(), png)
        XCTAssertEqual(boxes[1].payload.decodedData(), jpeg)
        XCTAssertEqual(boxes[2].payload.decodedData()?.prefix(4), Data([0x89, 0x50, 0x4E, 0x47]))
        XCTAssertEqual(boxes[3].kind, .teximage)
        XCTAssertEqual(boxes[3].latex, "a^2 + b^2")
        XCTAssertEqual(boxes[3].payload.decodedData(), formula)
        XCTAssertEqual(boxes[4].payload.decodedData(), png)
        XCTAssertEqual(reopened.manifest.assets.count, 4)
        XCTAssertEqual(reopened.archive.entries.filter { $0.name.hasPrefix("assets/") }.count, 4)

        // A move re-saves the page without storing any picture again.
        let moved = translateElement(reopened.document.pages[0].layers[0].elements[0], 5, 5)
        _ = try replaceElement(reopened.document, pageIndex: 0, layerIndex: 0, index: 0, next: moved)
        let result = try save(reopened)
        XCTAssertFalse(result.writtenEntries.contains { $0.hasPrefix("assets/") })
        XCTAssertEqual(result.manifest.assets.count, 4)
        try assertPassesCheck(file())
    }

    func testRecovered() throws {
        _ = try KallioNotebook.create(at: file(), from: try xoppDocument(layers: [strokesXml(4)]), notebookId: nil, input: input())
        let handle = try FileHandle(forWritingTo: file())
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(repeating: 0xAB, count: 4096))
        try handle.close()

        let notebook = try KallioNotebook.open(file())
        XCTAssertTrue(notebook.recovered)
        _ = try insertStroke(notebook.document, pageIndex: 0, stroke: testStroke())
        try save(notebook)
        let reopened = try KallioNotebook.open(file())
        XCTAssertFalse(reopened.recovered)
        XCTAssertEqual(strokeCount(reopened.document.pages[0]), 5)
        try assertPassesCheck(file())
    }

    func testTooNewAndReadOnly() throws {
        let id = "11111111-1111-4111-8111-111111111111"
        func write(version: Int, requires: [String], to url: URL) throws {
            let manifest = KallioManifest(
                version: version,
                requires: requires,
                id: "6f1c0b8e-2d4a-4e47-9a51-0c3b8f2e7d10",
                created: "2026-12-08T10:15:00.000Z",
                modified: "2026-12-08T10:15:00.000Z",
                generator: "test",
                pages: [KPageInfo(
                    id: id, width: 595, height: 842,
                    background: KBackground(type: "paper", style: "plain", color: 0xFFFF_FFFF),
                    etag: "0000000000000001"
                )]
            )
            let content = KPageContent(pageId: id, layers: [KLayer(id: 1)])
            _ = try KallioZipWriter.writeNew([
                KallioZipItem(name: "mimetype", data: Data(kallioMimetype.utf8), method: .stored),
                KallioZipItem(name: "manifest.json", data: manifest.serialized(), method: .deflate),
                KallioZipItem(name: "pages/\(id).kpage", data: KallioPageCodec.encode(content), method: .deflate),
            ], to: url)
        }
        try write(version: 2, requires: [], to: file("new.kallio"))
        XCTAssertThrowsError(try KallioNotebook.open(file("new.kallio"))) {
            XCTAssertEqual($0 as? KallioOpenError, .tooNew)
        }
        try write(version: 1, requires: ["x"], to: file("locked.kallio"))
        let locked = try KallioNotebook.open(file("locked.kallio"))
        XCTAssertTrue(locked.readOnly)
        XCTAssertNil(locked.planCompact(force: true))

        try Data("not a notebook, not even a zip file at all".utf8).write(to: file("junk.kallio"))
        XCTAssertThrowsError(try KallioNotebook.open(file("junk.kallio"))) {
            XCTAssertEqual($0 as? KallioOpenError, .notKallio)
        }
    }

    func testWhiteboard() throws {
        let document = whiteboardDocument()
        _ = try insertStroke(document, pageIndex: 0, stroke: testStroke([(5000, 3000), (5100, 3050)]))
        let size = Whiteboard.savedSize(document.pages[0], measure: XoppWriter.boardTextMeasure)
        let notebook = try KallioNotebook.create(at: file(), from: document, notebookId: nil, input: input())
        XCTAssertEqual(notebook.manifest.pages[0].width, size.width)
        XCTAssertEqual(notebook.manifest.pages[0].height, size.height)
        XCTAssertEqual(notebook.manifest.extra["whiteboard"], .bool(true))

        let reopened = try KallioNotebook.open(file())
        XCTAssertTrue(reopened.document.isWhiteboard)
        XCTAssertEqual(reopened.manifest.extra["whiteboard"], .bool(true))
        // The open board grows; that alone is not a change.
        reopened.document.pages[0].growOpenSize(width: 9000, height: 9000)
        XCTAssertNil(try reopened.planSave(input()))

        _ = try insertStroke(reopened.document, pageIndex: 0, stroke: testStroke([(7000, 100), (7100, 120)]))
        let grown = Whiteboard.savedSize(reopened.document.pages[0], measure: XoppWriter.boardTextMeasure)
        let result = try save(reopened)
        XCTAssertEqual(result.manifest.pages[0].width, grown.width)
        XCTAssertEqual(result.manifest.pages[0].height, grown.height)
        try assertPassesCheck(file())
    }

    func testExportXoppFromKallio() throws {
        let document = try xoppDocument(layers: [
            "<stroke tool=\"pen\" color=\"#102030ff\" width=\"2 1 1.5\" fill=\"90\" capStyle=\"butt\" style=\"dash\">"
                + "10 10 20.5 20 30 10</stroke>"
                + "<stroke tool=\"highlighter\" color=\"#ffff007f\" width=\"8\">10 50 200 50</stroke>"
                + "<text font=\"Serif\" size=\"14\" x=\"40\" y=\"80\" color=\"#112233ff\" wrap=\"200\">A &amp; B</text>"
                + "<link align=\"left\" font=\"Sans\" size=\"12\" matrix=\"1 0 0 1 40 120\" color=\"#0000ffff\""
                + " url=\"https://example.com\">link</link>",
            strokesXml(3),
        ])
        let png = try testPicture("public.png", red: 0.7)
        _ = try insertElements(document, pageIndex: 0, elements: [
            testImage(png, x: 10),
            testImage(png, x: 50, latex: "x_1"),
        ])
        _ = try KallioNotebook.create(at: file(), from: document, notebookId: nil, input: input())

        let notebook = try KallioNotebook.open(file())
        XCTAssertTrue(notebook.document.pages.allSatisfy { !$0.isLoaded })
        let exported = try read(data: try write(notebook.document))
        assertClose(notebook.document, exported)
        XCTAssertEqual(exported.pages[0].layers[0].elements.count, 6)
    }

    func testPlanWriteOffMain() throws {
        _ = try KallioNotebook.create(at: file(), from: try xoppDocument(layers: [strokesXml(2), ""]), notebookId: nil, input: input())
        let notebook = try KallioNotebook.open(file())
        let id = notebook.document.pages[0].id
        _ = try insertStroke(notebook.document, pageIndex: 0, stroke: testStroke())
        let plan = try XCTUnwrap(try notebook.planSave(input()))

        let done = expectation(description: "written")
        var written: Result<KallioSaveResult, Error>?
        DispatchQueue.global().async {
            written = Result { try plan.write() }
            done.fulfill()
        }
        _ = try insertStroke(notebook.document, pageIndex: 0, stroke: testStroke())
        wait(for: [done], timeout: 30)
        let result = try XCTUnwrap(written).get()
        notebook.didSave(result, plan: plan)
        let saved = try KallioNotebook.open(file())
        XCTAssertEqual(strokeCount(saved.document.pages[0]), 3)

        let next = try save(notebook, input())
        XCTAssertTrue(next.writtenEntries.contains("pages/\(id).kpage"))
        let reopened = try KallioNotebook.open(file())
        XCTAssertEqual(strokeCount(reopened.document.pages[0]), 4)
    }
}
