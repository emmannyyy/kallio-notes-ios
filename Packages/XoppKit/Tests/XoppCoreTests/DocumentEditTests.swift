import XCTest
@testable import XoppCore

/// `insertElements`, `replaceElement`, and a stroke spliced between elements.
/// The saved XML is frozen in `goldens/edits`. The child index and attribute order are in `m2b.json`.
final class DocumentEditTests: XCTestCase {
    func testInsertsAStrokeBetweenElementsAtTheWebChildIndex() throws {
        let meta = try loadMeta()
        let before = try editXML("insert-between-before")
        let after = try editXML("insert-between-after")
        let document = try model(from: try parseXml(before))
        XCTAssertEqual(serializeXml(document.xml), before)
        let stroke = sampleHistoryStroke()
        applyEdit(document, Edit(
            pageIndex: 0,
            layerIndex: 0,
            index: meta.insertBetween.contentIndex,
            removed: [],
            inserted: [Piece(model: .stroke(stroke), node: strokeToNode(stroke))]
        ))
        let layer = document.pages[0].layers[0]
        let childIndex = layer.node.children.firstIndex { node in
            guard let element = node.element, element.name == "stroke" else { return false }
            return element.value(forAttribute: "ts") == "9"
        }
        XCTAssertEqual(childIndex, meta.insertBetween.childIndex)
        XCTAssertEqual(contentChildIndex(layer, meta.insertBetween.contentIndex), meta.insertBetween.childIndex)
        let saved = serializeXml(document.xml)
        if saved != after {
            XCTFail(xmlMismatch(saved, after))
        }
        let timestamp = layer.node.children.compactMap(\.element).first { $0.name == "timestamp" }
        XCTAssertNotNil(timestamp)
        XCTAssertLessThan(try XCTUnwrap(layer.node.children.firstIndex { $0.element === timestamp }), try XCTUnwrap(childIndex))
    }

    func testReplaceTextMatchesTheWebNodeAndUndoRestoresTheXml() throws {
        let meta = try loadMeta()
        let before = try editXML("replace-text-before")
        let after = try editXML("replace-text-after")
        let document = try model(from: try parseXml(before))
        guard case .text(let box) = document.pages[0].layers[0].elements[meta.replaceText.elementIndex] else {
            return XCTFail("expected text")
        }
        var matrix = box.matrix
        matrix.x = meta.replaceText.x
        matrix.y = meta.replaceText.y
        let moved = TextBox(
            kind: box.kind,
            font: box.font,
            size: box.size,
            color: box.color,
            matrix: matrix,
            text: box.text,
            wrap: box.wrap,
            align: box.align,
            justify: box.justify,
            url: box.url,
            fn: box.fn,
            ts: box.ts
        )
        let edit = try replaceElement(
            document,
            pageIndex: 0,
            layerIndex: 0,
            index: meta.replaceText.elementIndex,
            next: .text(moved)
        )
        let node = try XCTUnwrap(document.pages[0].layers[0].node.children.compactMap(\.element).first { $0.name == "text" })
        XCTAssertEqual(node.attrs.map(\.name), meta.replaceText.attributeOrder)
        let saved = serializeXml(document.xml)
        if saved != after { XCTFail(xmlMismatch(saved, after)) }
        revertEdit(document, edit)
        let undone = serializeXml(document.xml)
        let undoXML = try editXML("replace-text-undo")
        if undone != undoXML { XCTFail(xmlMismatch(undone, undoXML)) }
        XCTAssertTrue(document.pages[0].layers[0].elements[0].textBox === box)
    }

    func testInsertElementsAppendsInOrderAndUndoRemovesBoth() throws {
        let before = try editXML("insert-pair-before")
        let after = try editXML("insert-pair-after")
        let document = try model(from: try parseXml(before))
        let original = try XCTUnwrap(document.pages[0].layers[0].elements[0].textBox)
        let history = History()
        history.push([try insertElements(document, pageIndex: 0, elements: [
            .stroke(sampleHistoryStroke()),
            .text(addedHistoryText()),
        ])])
        XCTAssertEqual(document.pages[0].layers[0].elements.map(\.kind), ["text", "stroke", "text"])
        XCTAssertTrue(document.pages[0].layers[0].elements[0].textBox === original)
        let saved = serializeXml(document.xml)
        if saved != after { XCTFail(xmlMismatch(saved, after)) }
        _ = history.undo(document)
        XCTAssertEqual(serializeXml(document.xml), before)
        XCTAssertEqual(document.pages[0].layers[0].elements.count, 1)
    }

    func testReplaceWithNilRemovesTheElementAndUndoPutsTheSameNodeBack() throws {
        let meta = try loadMeta()
        let before = try editXML("remove-text-before")
        let after = try editXML("remove-text-after")
        let document = try model(from: try parseXml(before))
        let node = try contentNode(document.pages[0].layers[0], meta.removeText.elementIndex)
        let edit = try replaceElement(
            document,
            pageIndex: 0,
            layerIndex: 0,
            index: meta.removeText.elementIndex,
            next: nil
        )
        XCTAssertTrue(document.pages[0].layers[0].elements.isEmpty)
        let saved = serializeXml(document.xml)
        if saved != after { XCTFail(xmlMismatch(saved, after)) }
        revertEdit(document, edit)
        XCTAssertTrue(document.pages[0].layers[0].node.children.contains { $0.element === node })
        let undone = serializeXml(document.xml)
        let undoXML = try editXML("remove-text-undo")
        if undone != undoXML { XCTFail(xmlMismatch(undone, undoXML)) }
    }

    func testInsertElementsRejectsAnEmptyListAndAMissingPage() {
        let document = blankLinedDocument()
        XCTAssertThrowsError(try insertElements(document, pageIndex: 0, elements: [])) { error in
            XCTAssertEqual(error as? EditError, .emptyInsert)
        }
        XCTAssertThrowsError(try insertElements(document, pageIndex: 3, elements: [.stroke(sampleHistoryStroke())])) { error in
            XCTAssertEqual(error as? EditError, .missingPage(3))
        }
    }

    func testReplaceElementRejectsAMissingIndex() {
        let document = blankLinedDocument()
        XCTAssertThrowsError(try replaceElement(document, pageIndex: 0, layerIndex: 0, index: 0, next: nil)) { error in
            XCTAssertEqual(error as? EditError, .missingElement(0))
        }
    }

    private func editXML(_ name: String) throws -> Data {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: name, withExtension: "xml", subdirectory: "Fixtures/goldens/edits")
        )
        return try Data(contentsOf: url)
    }

    private func loadMeta() throws -> M2bMeta {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "m2b", withExtension: "json", subdirectory: "Fixtures/goldens")
        )
        return try JSONDecoder().decode(M2bMeta.self, from: Data(contentsOf: url))
    }
}

private struct M2bMeta: Decodable {
    var insertBetween: InsertBetween
    var replaceText: ReplaceText
    var removeText: RemoveText

    struct InsertBetween: Decodable {
        var contentIndex: Int
        var childIndex: Int
    }

    struct ReplaceText: Decodable {
        var elementIndex: Int
        var x: Double
        var y: Double
        var attributeOrder: [String]
    }

    struct RemoveText: Decodable {
        var elementIndex: Int
    }
}

private extension Element {
    var textBox: TextBox? {
        if case .text(let box) = self { return box }
        return nil
    }
}
