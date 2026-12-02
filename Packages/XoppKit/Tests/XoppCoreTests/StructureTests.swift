import XCTest
@testable import XoppCore

/// Port of `edit/structure.test.ts`. History steps bump page revision and document generation.
final class StructureTests: XCTestCase {
    func testAddsRenamesAndSavesNameWithoutAVisibilityAttribute() throws {
        let document = try loadModel(solidDoc())
        let history = History()
        let page = document.pages[0]
        let beforeRevision = page.revision
        history.pushStructure(try addLayer(document, pageIndex: 0, placement: .above), document: document, pages: [0])
        XCTAssertEqual(page.layers.count, 2)
        XCTAssertEqual(page.activeLayer, 1)
        XCTAssertGreaterThan(page.revision, beforeRevision)
        XCTAssertEqual(document.generation, 1)
        XCTAssertTrue(history.undoIsStructural)
        let step = try XCTUnwrap(renameLayer(document, pageIndex: 0, 1, "Marks"))
        history.pushStructure(step, document: document, pages: [0])
        let saved = xmlText(document)
        XCTAssertTrue(saved.contains("<layer name=\"Marks\"/>"))
        XCTAssertFalse(saved.contains("visible"))
        XCTAssertTrue(saved.contains("name=\"Ink\""))
        XCTAssertTrue(saved.contains(">keep<"))
        page.layers[1].visible = false
        XCTAssertFalse(xmlText(document).contains("visible"))
        let revisionBeforeUndo = page.revision
        _ = history.undo(document)
        XCTAssertNil(page.layers[1].name)
        XCTAssertGreaterThan(page.revision, revisionBeforeUndo)
        _ = history.undo(document)
        XCTAssertEqual(page.layers.count, 1)
        XCTAssertFalse(xmlText(document).contains("Marks"))
        XCTAssertTrue(history.redoIsStructural)
        _ = history.redo(document)
        _ = history.redo(document)
        XCTAssertEqual(page.layers[1].name, "Marks")
        XCTAssertTrue(xmlText(document).contains("<layer name=\"Marks\"/>"))
        XCTAssertTrue(history.undoIsStructural)
    }

    func testDrawsAndErasesOnTheActiveLayerOnly() throws {
        let document = try loadModel(solidDoc())
        _ = try addLayer(document, pageIndex: 0, placement: .above)
        let page = document.pages[0]
        page.activeLayer = 0
        _ = try insertStroke(document, pageIndex: 0, stroke: pen(10))
        page.activeLayer = 1
        _ = try insertStroke(document, pageIndex: 0, stroke: pen(40))
        XCTAssertEqual(page.layers[0].elements.count, 2)
        XCTAssertEqual(page.layers[1].elements.count, 1)
        _ = eraseAt(document, pageIndex: 0, 40, 40, 6, .stroke)
        XCTAssertEqual(page.layers[1].elements.count, 0)
        XCTAssertTrue(page.layers[0].elements.contains { $0.stroke != nil })
    }

    func testReordersLayersAndRestoresTheOldOrder() throws {
        let document = try loadModel(solidDoc())
        let history = History()
        history.pushStructure(try addLayer(document, pageIndex: 0, placement: .above), document: document, pages: [0])
        _ = try renameLayer(document, pageIndex: 0, 1, "Top")
        let moved = try XCTUnwrap(moveLayer(document, pageIndex: 0, from: 1, to: 0))
        history.pushStructure(moved, document: document, pages: [0])
        XCTAssertEqual(document.pages[0].layers.map(\.name), ["Top", "Ink"] as [String?])
        XCTAssertEqual(document.pages[0].activeLayer, 0)
        let saved = xmlText(document)
        let top = try XCTUnwrap(saved.range(of: "name=\"Top\""))
        let ink = try XCTUnwrap(saved.range(of: "name=\"Ink\""))
        XCTAssertLessThan(top.lowerBound, ink.lowerBound)
        _ = history.undo(document)
        XCTAssertEqual(document.pages[0].layers.map(\.name), ["Ink", "Top"] as [String?])
    }

    func testReplacesTheLastLayerWithAnEmptyOne() throws {
        let document = try loadModel(solidDoc())
        let history = History()
        let removed = try XCTUnwrap(deleteLayer(document, pageIndex: 0, 0))
        history.pushStructure(removed, document: document, pages: [0])
        XCTAssertEqual(document.pages[0].layers.count, 1)
        XCTAssertEqual(document.pages[0].layers[0].elements.count, 0)
        XCTAssertFalse(xmlText(document).contains(">keep<"))
        XCTAssertTrue(xmlText(document).contains("<layer/>"))
        _ = history.undo(document)
        XCTAssertEqual(document.pages[0].layers[0].elements.count, 1)
        XCTAssertTrue(xmlText(document).contains(">keep<"))
        XCTAssertTrue(xmlText(document).contains("name=\"Ink\""))
    }

    func testInsertsACopyOfASolidBackgroundAndUndoesIt() throws {
        let document = try loadModel(solidDoc(style: "graph", extra: " config=\"r1=14\""))
        let history = History()
        let before = document.pages.count
        history.pushStructure(try insertBlankPage(document, 1, like: 0), document: document, pages: [0, 1])
        XCTAssertEqual(document.pages.count, before + 1)
        let page = document.pages[1]
        expectClose(page.width, 200.5)
        XCTAssertEqual(page.height, 100)
        XCTAssertEqual(
            page.background,
            .solid(color: Rgba(r: 255, g: 255, b: 0), style: "graph", config: "r1=14")
        )
        XCTAssertEqual(page.layers.count, 1)
        XCTAssertEqual(page.layers[0].elements.count, 0)
        let saved = xmlText(document)
        XCTAssertTrue(saved.contains("style=\"graph\""))
        XCTAssertTrue(saved.contains("config=\"r1=14\""))
        XCTAssertEqual(saved.components(separatedBy: "<page ").count - 1, 2)
        _ = history.undo(document)
        XCTAssertEqual(document.pages.count, 1)
        XCTAssertEqual(xmlText(document).components(separatedBy: "<page ").count - 1, 1)
        _ = history.redo(document)
        XCTAssertEqual(document.pages.count, 2)
    }

    func testInsertsALinedBlankAtThePdfPageSize() throws {
        let document = documentFromPdf(filename: "notes.pdf", pages: [(width: 300, height: 400), (width: 300, height: 400)])
        let page = try makeInsertedPage(document.pages[0])
        XCTAssertEqual(page.width, 300)
        XCTAssertEqual(page.height, 400)
        guard case .solid(let color, let style, _) = page.background else { return XCTFail("solid") }
        XCTAssertEqual(style, "lined")
        XCTAssertEqual(color, Rgba(r: 255, g: 255, b: 255))
        _ = try insertBlankPage(document, 1, like: 0)
        let saved = xmlText(document)
        XCTAssertTrue(saved.contains("<background type=\"solid\" color=\"#ffffffff\" style=\"lined\"/>"))
        XCTAssertEqual(saved.components(separatedBy: "type=\"pdf\"").count - 1, 2)
        XCTAssertEqual(saved.components(separatedBy: "<page ").count - 1, 3)
    }

    func testInsertsBeforeDuplicatesMovesAndDeletesWithUndo() throws {
        let document = try loadModel(solidDoc())
        let history = History()
        history.pushStructure(try insertBlankPage(document, 0, like: 0), document: document, pages: [0, 1])
        _ = try insertStroke(document, pageIndex: 1, stroke: pen(12))
        history.pushStructure(try duplicatePage(document, 1), document: document, pages: [0, 1, 2])
        XCTAssertEqual(document.pages.count, 3)
        func strokes(_ index: Int) -> Int {
            document.pages[index].layers[0].elements.filter { $0.stroke != nil }.count
        }
        XCTAssertEqual(strokes(2), 1)
        XCTAssertEqual(strokes(0), 0)
        let moved = try XCTUnwrap(movePage(document, from: 2, to: 0))
        history.pushStructure(moved, document: document, pages: [0, 1, 2])
        XCTAssertEqual(strokes(0), 1)
        XCTAssertEqual(xmlText(document).components(separatedBy: "<stroke ").count - 1, 2)
        let removed = try XCTUnwrap(deletePage(document, 0))
        history.pushStructure(removed, document: document, pages: [0, 1, 2])
        XCTAssertEqual(document.pages.count, 2)
        XCTAssertEqual(strokes(1), 1)
        XCTAssertEqual(strokes(0), 0)
        _ = history.undo(document)
        XCTAssertEqual(document.pages.count, 3)
        XCTAssertEqual(strokes(0), 1)
        _ = history.undo(document)
        XCTAssertEqual(strokes(2), 1)
        XCTAssertEqual(strokes(0), 0)
    }

    func testDeletePageBumpsStructureGenerationAndLeavesRevisions() throws {
        let document = try loadModel(solidDoc())
        _ = insertPage(document, 1, try makeInsertedPage(document.pages[0]))
        _ = insertPage(document, 2, try makeInsertedPage(document.pages[0]))
        XCTAssertEqual(document.pages.count, 3)
        let before = document.structureGeneration
        let kept = document.pages.dropFirst().map(\.revision)
        let step = try XCTUnwrap(deletePage(document, 0))
        XCTAssertGreaterThan(document.structureGeneration, before)
        XCTAssertEqual(document.pages.map(\.revision), kept)
        let history = History()
        history.pushStructure(step, document: document, pages: [0, 1])
        let afterDelete = document.structureGeneration
        _ = history.undo(document)
        XCTAssertGreaterThan(document.structureGeneration, afterDelete)
        XCTAssertEqual(document.pages.count, 3)
        let afterUndo = document.structureGeneration
        _ = history.redo(document)
        XCTAssertGreaterThan(document.structureGeneration, afterUndo)
        XCTAssertEqual(document.pages.count, 2)
        let moved = try XCTUnwrap(movePage(document, from: 1, to: 0))
        XCTAssertGreaterThan(document.structureGeneration, afterUndo)
        history.pushStructure(moved, document: document, pages: [0, 1])
        let afterMove = document.structureGeneration
        _ = history.undo(document)
        XCTAssertGreaterThan(document.structureGeneration, afterMove)
    }

    func testHidingALayerBumpsRevisionAndNotGeneration() throws {
        let document = try loadModel(solidDoc())
        let page = document.pages[0]
        let revision = page.revision
        let generation = document.generation
        setLayerVisible(page, 0, false)
        XCTAssertFalse(page.layers[0].visible)
        XCTAssertGreaterThan(page.revision, revision)
        XCTAssertEqual(document.generation, generation)
        let again = page.revision
        setLayerVisible(page, 0, false)
        XCTAssertEqual(page.revision, again)
        setLayerVisible(page, 0, true)
        XCTAssertTrue(page.layers[0].visible)
        XCTAssertGreaterThan(page.revision, again)
        XCTAssertEqual(document.generation, generation)
    }

    func testRefusesToDeleteTheOnlyPage() throws {
        let document = try loadModel(solidDoc())
        XCTAssertNil(deletePage(document, 0))
        XCTAssertEqual(document.pages.count, 1)
    }

    func testMovePagesAndDeletePagesUndoAsOneStep() throws {
        let document = try loadModel(solidDoc())
        let history = History()
        history.pushStructure(try insertBlankPage(document, 1, like: 0), document: document, pages: [0, 1])
        history.pushStructure(try insertBlankPage(document, 2, like: 0), document: document, pages: [0, 1, 2])
        let original = document.pages
        let revisions = original.map(\.revision)
        let before = document.structureGeneration
        let moved = try XCTUnwrap(movePages(document, [2], to: 0))
        XCTAssertEqual(moved.at, 0)
        XCTAssertEqual(document.structureGeneration, before + 1)
        XCTAssertTrue(document.pages[0] === original[2])
        XCTAssertTrue(document.pages[1] === original[0])
        XCTAssertTrue(document.pages[2] === original[1])
        XCTAssertEqual(document.pages.map(\.revision), [revisions[2], revisions[0], revisions[1]])
        history.pushStructure(moved.step, document: document, pages: [0, 1, 2])
        _ = history.undo(document)
        XCTAssertTrue(document.pages.elementsEqual(original, by: { $0 === $1 }))
        XCTAssertGreaterThan(document.structureGeneration, before + 1)
        _ = history.redo(document)
        XCTAssertTrue(document.pages[0] === original[2])

        let block = try XCTUnwrap(movePages(document, [2, 0], to: 1))
        history.pushStructure(block.step, document: document, pages: [0, 1, 2])
        XCTAssertTrue(document.pages[0] === original[2])
        XCTAssertTrue(document.pages[1] === original[1])
        XCTAssertTrue(document.pages[2] === original[0])
        _ = history.undo(document)
        XCTAssertTrue(document.pages[0] === original[2])

        let kept = document.pages[1]
        let removed = try XCTUnwrap(deletePages(document, [0, 2]))
        history.pushStructure(removed, document: document, pages: [0, 1, 2])
        XCTAssertEqual(document.pages.count, 1)
        XCTAssertTrue(document.pages[0] === kept)
        XCTAssertEqual(document.pages[0].revision, kept.revision)
        _ = history.undo(document)
        XCTAssertEqual(document.pages.count, 3)
        XCTAssertTrue(document.pages[0] === original[2])
        XCTAssertNil(deletePages(document, [0, 1, 2]))
        XCTAssertEqual(document.pages.count, 3)
        XCTAssertNil(movePages(document, [0], to: 0))
    }

    func testTemplateBackgroundRoundTrips() throws {
        let document = try loadModel(solidDoc(style: "graph", extra: " config=\"r1=14\""))
        let history = History()
        let cases: [(PageTemplate, String, String)] = [
            (.paper(style: "plain", color: "white"), "plain", "#ffffffff"),
            (.paper(style: "lined", color: "yellow"), "lined", "#ffff80ff"),
            (.paper(style: "ruled", color: "white"), "ruled", "#ffffffff"),
            (.paper(style: "graph", color: "yellow"), "graph", "#ffff80ff"),
            (.paper(style: "dotted", color: "white"), "dotted", "#ffffffff"),
            (.same, "graph", "#ffff00ff"),
        ]
        for (template, style, color) in cases {
            let step = try insertTemplatePage(document, 1, like: 0, template)
            let page = document.pages[1]
            guard case .solid(let rgba, let gotStyle, _) = page.background else {
                return XCTFail(style)
            }
            XCTAssertEqual(gotStyle, style)
            XCTAssertEqual(formatXoppColor(rgba, alpha: 255), color)
            let saved = xmlText(document)
            XCTAssertTrue(saved.contains("style=\"\(style)\""), saved)
            XCTAssertTrue(saved.contains("color=\"\(color)\""), saved)
            let again = try loadModel(saved)
            guard case .solid(_, let roundStyle, _) = again.pages[1].background else {
                return XCTFail("round trip")
            }
            XCTAssertEqual(roundStyle, style)
            XCTAssertEqual(again.pages[1].width, document.pages[0].width)
            history.pushStructure(step, document: document, pages: [0, 1])
            _ = history.undo(document)
            XCTAssertEqual(document.pages.count, 1)
        }
        XCTAssertEqual(templateKey(.paper(style: "graph", color: "white")), "paper:graph:white")
        XCTAssertEqual(storedTemplate("paper:dotted:yellow"), .paper(style: "dotted", color: "yellow"))
        XCTAssertEqual(storedTemplate("nope"), .same)
        XCTAssertEqual(templateKey(.same), "same")
    }

    func testChangePagePaperKeepsInkAndUndoes() throws {
        let document = try loadModel(solidDoc(style: "lined", extra: " config=\"r1=14\""))
        let history = History()
        let original = document.pages[0]
        let step = try XCTUnwrap(changePagePaper(document, 0, style: "graph", color: "white", size: (612, 792)))
        history.pushStructure(step, document: document, pages: [0])
        let page = document.pages[0]
        guard case .solid(let rgba, let style, _) = page.background else { return XCTFail("solid") }
        XCTAssertEqual(style, "graph")
        XCTAssertEqual(formatXoppColor(rgba, alpha: 255), "#ffffffff")
        XCTAssertEqual(page.width, 612)
        XCTAssertEqual(page.height, 792)
        XCTAssertEqual(page.layers.first?.name, "Ink")
        let saved = xmlText(document)
        XCTAssertTrue(saved.contains(">keep<"), saved)
        XCTAssertTrue(saved.contains("width=\"612\" height=\"792\""), saved)
        XCTAssertTrue(saved.contains("style=\"graph\""), saved)
        let again = try loadModel(saved)
        XCTAssertEqual(again.pages[0].width, 612)

        _ = history.undo(document)
        XCTAssertTrue(document.pages[0] === original)
        XCTAssertTrue(xmlText(document).contains("style=\"lined\""))
        XCTAssertTrue(xmlText(document).contains("width=\"200.5\""))
        _ = history.redo(document)
        XCTAssertTrue(xmlText(document).contains("style=\"graph\""))

        // Same paper and size: nothing to do.
        XCTAssertNil(try changePagePaper(document, 0, style: "graph", color: "white", size: (612, 792)))
    }
}

private func pen(_ y: Double) -> Stroke {
    Stroke(
        tool: "pen",
        color: Rgba(r: 255, g: 0, b: 0),
        width: 2,
        points: [StrokePoint(x: 10, y: y, z: -1), StrokePoint(x: 80, y: y, z: -1)]
    )
}

private func solidDoc(style: String = "plain", extra: String = "") -> String {
    """
    <?xml version="1.0" standalone="no"?>
    <xournal creator="test" fileversion="4">
    <title>T</title>
    <page width="200.5" height="100">
    <background type="solid" color="#ffff00ff" style="\(style)"\(extra)/>
    <layer name="Ink">
    <text font="Sans" size="12" x="1" y="2">keep</text>
    </layer>
    </page>
    </xournal>
    """
}
