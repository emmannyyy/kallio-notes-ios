import XCTest
@testable import XoppCore

/// Ports of `ink/erase.test.ts`, `edit/eraseCost.test.ts`, and the eraser cases in `edit/history.test.ts`.
final class EraseTests: XCTestCase {
    func testDeletesAWholeStrokeWhoseCentrelineMeetsTheSquare() {
        let horizontal = line([(0, 0), (100, 0)])
        XCTAssertTrue(strokeHitsEraser(horizontal, 50, 0, 5))
        XCTAssertFalse(strokeHitsEraser(horizontal, 50, 30, 5))
    }

    func testSplitsAStrokeOnThePaddedBoxAndKeepsPressureWidths() throws {
        let pressured = Stroke(
            tool: "pen",
            color: Rgba(r: 255, g: 0, b: 0),
            width: 2,
            points: [
                StrokePoint(x: 0, y: 0, z: 1.2),
                StrokePoint(x: 50, y: 0, z: 1.8),
                StrokePoint(x: 100, y: 0, z: -1),
            ]
        )
        let pieces = try XCTUnwrap(splitStroke(pressured, 50, 0, 5))
        XCTAssertEqual(pieces.count, 2)
        let left = pieces[0]
        let right = pieces[1]
        expectClose(left.points[0].x, 0, digits: 5)
        expectClose(left.points[left.points.count - 1].x, 44.2, digits: 5)
        expectClose(right.points[0].x, 55.8, digits: 5)
        expectClose(right.points[right.points.count - 1].x, 100, digits: 5)
        XCTAssertEqual(left.points[left.points.count - 1].z, -1)
        XCTAssertEqual(right.points[right.points.count - 1].z, -1)
        expectClose(left.points[0].z, 1.2, digits: 5)
        XCTAssertEqual(left.width, 2)
        XCTAssertEqual(left.color, pressured.color)
    }

    func testRemovesAStrokeThatSitsEntirelyInsideTheEraser() {
        let short = line([(48, 0), (52, 0)])
        XCTAssertEqual(splitStroke(short, 50, 0, 5)?.isEmpty, true as Bool?)
    }

    func testLeavesAMissUntouched() {
        XCTAssertNil(splitStroke(line([(0, 0), (100, 0)]), 50, 40, 5))
    }

    func testSerialisesThePiecesSoTheLastWidthIsNoPressure() throws {
        let parts = try XCTUnwrap(splitStroke(line([(0, 0), (100, 0)]), 50, 0, 5))
        for part in parts {
            let node = strokeToNode(part)
            let again = try parseElement(node)
            guard case .stroke(let stroke) = again else { return XCTFail("expected a stroke") }
            XCTAssertEqual(stroke.points[stroke.points.count - 1].z, -1)
            XCTAssertGreaterThanOrEqual(stroke.points.count, 2)
        }
    }

    func testAMissOverTwoThousandStrokesReadsNoPoints() throws {
        let document = try loadModel(blankPage())
        for i in 0..<2000 {
            let x = Double((i % 40) * 40 + 10)
            let y = Double((i / 40) * 30 + 10)
            _ = try insertStroke(document, pageIndex: 0, stroke: gridLine(x, y, x + 25, y + 8))
        }
        XCTAssertTrue(eraseAt(document, pageIndex: 0, 1900, 1900, 5, .standard).isEmpty)
        #if DEBUG
        erasePointWalks = 0
        #endif
        XCTAssertTrue(eraseAt(document, pageIndex: 0, 1900, 1900, 5, .standard).isEmpty)
        XCTAssertTrue(eraseAt(document, pageIndex: 0, 1900, 1900, 5, .stroke).isEmpty)
        XCTAssertTrue(eraseAt(document, pageIndex: 0, 45, 33, 2, .standard).isEmpty)
        #if DEBUG
        XCTAssertEqual(erasePointWalks, 0)
        #endif
    }

    func testErasesHighIndexFirstAndRedoReplaysTheSameXml() throws {
        let document = try loadModel(blankPage("<timestamp fn=\"a\" ts=\"1\"/>"))
        _ = try insertStroke(document, pageIndex: 0, stroke: gridLine(0, 100, 200, 100))
        document.pages[0].layers[0].node.children.append(
            .element(XmlElement(name: "timestamp", attrs: [XmlAttr(name: "ts", value: "2")]))
        )
        _ = try insertStroke(document, pageIndex: 0, stroke: gridLine(0, 110, 200, 110))
        _ = try insertStroke(document, pageIndex: 0, stroke: gridLine(500, 500, 600, 500))
        let history = History()
        let edits = eraseAt(document, pageIndex: 0, 100, 105, 8, .standard)
        XCTAssertEqual(edits.map(\.index), [1, 0])
        history.push(edits)
        let layer = document.pages[0].layers[0]
        XCTAssertEqual(layer.elements.count, 5)
        let erased = xmlText(document)
        _ = history.undo(document)
        XCTAssertEqual(layer.elements.count, 3)
        _ = history.redo(document)
        XCTAssertEqual(xmlText(document), erased)
    }

    func testCachesAStrokePointBox() {
        let stroke = gridLine(0, 0, 10, 5)
        let box = strokePointBounds(stroke)
        XCTAssertEqual(box, PointBounds(minX: 0, minY: 0, maxX: 10, maxY: 5))
        XCTAssertEqual(strokePointBounds(stroke), box)
    }

    func testWholeStrokeModeSkipsByBoxButHitsNearTheEnds() throws {
        let document = try loadModel(blankPage())
        _ = try insertStroke(document, pageIndex: 0, stroke: gridLine(100, 100, 200, 100))
        XCTAssertTrue(eraseAt(document, pageIndex: 0, 100, 140, 5, .stroke).isEmpty)
        XCTAssertEqual(eraseAt(document, pageIndex: 0, 203, 101, 5, .stroke).count, 1)
    }

    func testSplitsWithTheStandardEraserAndRestoresTheOriginalNode() throws {
        let document = try loadModel(historyDoc())
        let history = History()
        history.push([try insertStroke(document, pageIndex: 0, stroke: sampleHistoryStroke())])
        let layer = document.pages[0].layers[0]
        let original = layer.node.children.compactMap(\.element).first { $0.name == "stroke" }
        let edits = eraseAt(document, pageIndex: 0, 50, 10, 5, .standard)
        history.push(edits)
        let strokes = layer.elements.compactMap(\.stroke)
        XCTAssertEqual(strokes.count, 2)
        XCTAssertLessThan(strokes[0].points[strokes[0].points.count - 1].x, 50)
        XCTAssertGreaterThan(strokes[1].points[0].x, 50)
        XCTAssertEqual(strokes[0].dashes, [6, 3])
        _ = history.undo(document)
        let restored = layer.node.children.compactMap(\.element).first { $0.name == "stroke" }
        XCTAssertTrue(restored === original)
        XCTAssertEqual(layer.elements.compactMap(\.stroke).count, 1)
    }

    func testDeletesAWholeStrokeAndCanRedo() throws {
        let document = try loadModel(historyDoc())
        let history = History()
        history.push([try insertStroke(document, pageIndex: 0, stroke: sampleHistoryStroke())])
        history.push(eraseAt(document, pageIndex: 0, 40, 10, 8, .stroke))
        XCTAssertFalse(document.pages[0].layers[0].elements.contains { $0.stroke != nil })
        _ = history.undo(document)
        XCTAssertTrue(document.pages[0].layers[0].elements.contains { $0.stroke != nil })
        _ = history.redo(document)
        XCTAssertFalse(document.pages[0].layers[0].elements.contains { $0.stroke != nil })
    }

    func testCreatesALayerOnAPdfPageAndWritesTheStroke() throws {
        let document = documentFromPdf(filename: "notes.pdf", pages: [(width: 100, height: 80)])
        _ = try insertStroke(document, pageIndex: 0, stroke: sampleHistoryStroke())
        XCTAssertTrue(xmlText(document).contains("<stroke "))
        XCTAssertEqual(document.pages[0].layers[0].elements.count, 1)
    }
}

private func line(_ points: [(Double, Double)]) -> Stroke {
    Stroke(
        tool: "pen",
        color: Rgba(r: 255, g: 0, b: 0),
        width: 2,
        points: points.map { StrokePoint(x: $0.0, y: $0.1, z: -1) }
    )
}

private func gridLine(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> Stroke {
    var points: [StrokePoint] = []
    for i in 0...20 {
        let t = Double(i) / 20
        points.append(StrokePoint(x: x0 + (x1 - x0) * t, y: y0 + (y1 - y0) * t, z: -1))
    }
    return Stroke(
        tool: "pen",
        color: Rgba(r: 0, g: 0, b: 0),
        width: 1.4,
        points: points
    )
}

private func blankPage(_ layer: String = "") -> String {
    """
    <?xml version="1.0" standalone="no"?>
    <xournal creator="test" fileversion="4">
    <title>T</title>
    <page width="2000" height="2000">
    <background type="solid" color="#ffffffff" style="plain"/>
    <layer>\(layer)</layer>
    </page>
    </xournal>
    """
}

private func historyDoc() -> String {
    """
    <?xml version="1.0" standalone="no"?>
    <xournal creator="test" fileversion="4">
    <title>T</title>
    <page width="200" height="100">
    <background type="solid" color="#ffffffff" style="plain"/>
    <layer>
    <text font="Sans" size="12" x="1" y="2">keep</text>
    </layer>
    </page>
    </xournal>
    """
}
