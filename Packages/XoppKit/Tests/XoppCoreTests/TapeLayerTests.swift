import XCTest
@testable import XoppCore

/// TLS-02 after the tool's removal: Select and Eraser reach strips on a "Tape" layer.
final class TapeLayerTests: XCTestCase {
    private let measure: TextMeasure = { element in
        TextSize(width: Double(element.text.count) * 10, height: 12)
    }

    private func line(_ y: Double, width: Double = 2, from: Double = 100, to: Double = 300) -> Element {
        .stroke(shapeStroke(.line, Pt(x: from, y: y), Pt(x: to, y: y), Rgba(r: 0, g: 0, b: 0), width))
    }

    /// A reopened old notebook: ink at y 100 and 500; strips at y 100 (over the ink) and 300; no layer chosen.
    private func notebook() throws -> XoppDocument {
        let xml = """
        <?xml version="1.0" standalone="no"?>
        <xournal creator="t" fileversion="4"><title>t</title>
        <page width="600" height="800"><background type="solid" color="#ffffffff" style="plain"/><layer/></page>
        </xournal>
        """
        let document = try loadModel(xml)
        _ = try insertElements(document, pageIndex: 0, elements: [line(100), line(500)])
        let tape = namedLayer(document.pages[0], tapeLayerName)
        _ = try insertElements(document, pageIndex: 0, elements: [line(100, width: 16), line(300, width: 16)], preferredLayer: tape)
        document.pages[0].activeLayer = nil
        return document
    }

    private func drag(_ document: XoppDocument, _ area: SelectionArea, start: Pt) -> Selection? {
        dragSelection(document.pages[0], pageIndex: 0, area: area, start: start, slop: 4, measure: measure)
    }

    private func tap(_ document: XoppDocument, _ x: Double, _ y: Double) -> Selection? {
        tapSelection(document.pages[0], pageIndex: 0, at: Pt(x: x, y: y), slop: 4, measure: measure)
    }

    private func counts(_ document: XoppDocument) -> [Int] {
        document.pages[0].layers.map(\.elements.count)
    }

    private func picked(_ layer: Int, _ indexes: [Int]) -> Selection {
        Selection(pageIndex: 0, layerIndex: layer, indexes: indexes)
    }

    func testAReopenedNotebookEditsUnderTheTape() throws {
        let document = try notebook()
        XCTAssertEqual(editingLayer(document.pages[0]).index, 0)
        XCTAssertEqual(tapeLayerIndex(document.pages[0]), 1)
        // A layer the user chose is respected, the Tape layer included.
        document.pages[0].activeLayer = 1
        XCTAssertEqual(editingLayer(document.pages[0]).index, 1)
        XCTAssertNil(tapeLayerIndex(document.pages[0]))
    }

    func testRectPicksTheEditingLayerFirstThenTape() throws {
        let document = try notebook()
        let aroundBoth = SelectionArea.rect(Box(minX: 50, minY: 50, maxX: 350, maxY: 150))
        XCTAssertEqual(drag(document, aroundBoth, start: Pt(x: 50, y: 50)), picked(0, [0]))
        let aroundStrip = SelectionArea.rect(Box(minX: 50, minY: 260, maxX: 350, maxY: 340))
        XCTAssertEqual(drag(document, aroundStrip, start: Pt(x: 50, y: 260)), picked(1, [1]))
    }

    func testLassoFallsBackToTape() throws {
        let document = try notebook()
        let loop = [Pt(x: 50, y: 260), Pt(x: 350, y: 260), Pt(x: 350, y: 340), Pt(x: 50, y: 340)]
        XCTAssertEqual(drag(document, .lasso(loop), start: loop[0]), picked(1, [1]))
    }

    func testTapPrefersTheStripThatHidesTheInk() throws {
        let document = try notebook()
        XCTAssertEqual(tap(document, 200, 100), picked(1, [0]))
        XCTAssertEqual(tap(document, 200, 306), picked(1, [1]))
        XCTAssertEqual(tap(document, 200, 500), picked(0, [1]))
    }

    func testNothingOnEitherLayer() throws {
        let document = try notebook()
        let empty = SelectionArea.rect(Box(minX: 400, minY: 600, maxX: 500, maxY: 700))
        XCTAssertNil(drag(document, empty, start: Pt(x: 400, y: 600)))
        XCTAssertNil(tap(document, 450, 650))
    }

    func testAHiddenTapeLayerIsIgnored() throws {
        let document = try notebook()
        document.pages[0].layers[1].visible = false
        XCTAssertNil(tapeLayerIndex(document.pages[0]))
        XCTAssertNil(tap(document, 200, 300))
        XCTAssertEqual(tap(document, 200, 100), picked(0, [0]))
        XCTAssertTrue(eraseTapeAt(document, pageIndex: 0, 200, 300, 4).isEmpty)
    }

    func testDeletingAPickedStripIsOneUndoStep() throws {
        let document = try notebook()
        let history = History()
        let strip = try XCTUnwrap(tap(document, 200, 100))
        history.push(try deleteSelection(document, strip))
        XCTAssertEqual(counts(document), [2, 1])
        _ = history.undo(document)
        XCTAssertEqual(counts(document), [2, 2])
    }

    func testEraserTakesTheStripAndLeavesTheInkUnderIt() throws {
        let document = try notebook()
        var startedOnTape: Bool?
        // On the strip's edge, 7 pt off its centre line, then along it over the hidden ink.
        var edits = eraseSample(document, pageIndex: 0, 200, 107, 1, .stroke, startedOnTape: &startedOnTape)
        edits += eraseSample(document, pageIndex: 0, 210, 100, 4, .stroke, startedOnTape: &startedOnTape)
        XCTAssertEqual(startedOnTape, true)
        XCTAssertEqual(counts(document), [2, 1])
        let history = History()
        history.push(edits)
        _ = history.undo(document)
        XCTAssertEqual(counts(document), [2, 2])
    }

    func testEraserDragFromBlankPaperTakesInkAndTapeInOneStep() throws {
        let document = try notebook()
        var startedOnTape: Bool?
        var edits: [Edit] = []
        for y in [600.0, 500.0, 300.0] {
            edits += eraseSample(document, pageIndex: 0, 200, y, 4, .stroke, startedOnTape: &startedOnTape)
        }
        XCTAssertEqual(counts(document), [1, 1])
        let history = History()
        history.push(edits)
        _ = history.undo(document)
        XCTAssertEqual(counts(document), [2, 2])
    }

    func testStandardEraserRemovesAStripWhole() throws {
        let document = try notebook()
        var startedOnTape: Bool?
        _ = eraseSample(document, pageIndex: 0, 200, 300, 4, .standard, startedOnTape: &startedOnTape)
        XCTAssertEqual(counts(document), [2, 1])
    }

    func testHighlighterOnlyEraserLeavesTape() throws {
        let document = try notebook()
        var startedOnTape: Bool?
        let edits = eraseSample(
            document, pageIndex: 0, 200, 300, 4, .stroke, onlyTool: "highlighter", startedOnTape: &startedOnTape
        )
        XCTAssertTrue(edits.isEmpty)
        XCTAssertEqual(counts(document), [2, 2])
    }
}
