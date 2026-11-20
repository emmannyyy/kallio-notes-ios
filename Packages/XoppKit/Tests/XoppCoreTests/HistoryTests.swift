import XCTest
@testable import XoppCore

/// Stroke cases from `edit/history.test.ts`.
/// The two `eraseAt` cases stay unported until the eraser exists.
final class HistoryTests: XCTestCase {
    func testAppendsAStrokeAfterExistingElementsAndUndoesIt() throws {
        let (document, text) = documentWithText()
        let history = History()
        let layer = document.pages[0].layers[0]
        history.push([try insertStroke(document, pageIndex: 0, stroke: sampleStroke())])
        XCTAssertEqual(layer.elements.map(\.kind), ["text", "stroke"])
        XCTAssertTrue(layer.elements[0].text === text)
        XCTAssertEqual(document.pages[0].revision, 1)
        let node = try XCTUnwrap(layer.node.children.compactMap(\.element).first { $0.name == "stroke" })
        XCTAssertEqual(node.attrs.map(\.name), ["tool", "ts", "fn", "color", "width", "capStyle", "style"])
        XCTAssertEqual(node.value(forAttribute: "tool"), "pen")
        XCTAssertEqual(node.value(forAttribute: "style"), "dash")
        XCTAssertEqual(node.value(forAttribute: "ts"), "9")
        XCTAssertEqual(node.value(forAttribute: "fn"), "a.mp3")
        XCTAssertEqual(node.value(forAttribute: "width"), "2")
        let kept = try XCTUnwrap(textNode(in: layer))
        XCTAssertEqual(kept.text, "keep")
        let saved = String(decoding: serializeXml(document.xml), as: UTF8.self)
        XCTAssertTrue(saved.contains(">keep<"))
        XCTAssertTrue(saved.contains("tool=\"pen\""))
        XCTAssertTrue(saved.contains("style=\"dash\""))
        XCTAssertTrue(saved.contains("ts=\"9\""))
        XCTAssertTrue(saved.contains("fn=\"a.mp3\""))
        if case .stroke(let stored) = layer.elements[1] {
            XCTAssertEqual(stored.dashes, [6, 3])
            XCTAssertEqual(stored.fn, "a.mp3")
        } else {
            XCTFail("expected a stroke")
        }

        let pages = history.undo(document)
        XCTAssertEqual(pages, [0])
        XCTAssertEqual(layer.elements.count, 1)
        XCTAssertTrue(layer.elements[0].text === text)
        XCTAssertNil(layer.node.children.compactMap(\.element).first { $0.name == "stroke" })
        XCTAssertFalse(String(decoding: serializeXml(document.xml), as: UTF8.self).contains("<stroke"))
        XCTAssertEqual(document.pages[0].revision, 2)
        _ = history.redo(document)
        XCTAssertEqual(layer.elements.count, 2)
        XCTAssertEqual(document.pages[0].revision, 3)
    }

    func testCreatesALayerOnAnEmptyPageAndWritesTheStroke() throws {
        let document = documentFromPdf(filename: "notes.pdf", pages: [(width: 100, height: 80)])
        document.pages[0].layers = []
        document.pages[0].node.children.removeAll { $0.element?.name == "layer" }
        _ = try insertStroke(document, pageIndex: 0, stroke: sampleStroke())
        XCTAssertEqual(document.pages[0].layers.count, 1)
        XCTAssertEqual(document.pages[0].layers[0].elements.count, 1)
        XCTAssertNotNil(document.pages[0].layers[0].node.children.compactMap(\.element).first { $0.name == "stroke" })
    }

    func testInsertsAStrokeIntoAPdfPage() throws {
        let document = documentFromPdf(filename: "notes.pdf", pages: [(width: 100, height: 80)])
        _ = try insertStroke(document, pageIndex: 0, stroke: sampleStroke())
        XCTAssertEqual(document.pages[0].layers[0].elements.count, 1)
        let stroke = try XCTUnwrap(document.pages[0].layers[0].node.children.compactMap(\.element).first { $0.name == "stroke" })
        XCTAssertEqual(stroke.attrs.map(\.name), ["tool", "ts", "fn", "color", "width", "capStyle", "style"])
        if case .pdf(let pageIndex, let filename, let domain) = document.pages[0].background {
            XCTAssertEqual(pageIndex, 0)
            XCTAssertEqual(filename, "notes.pdf")
            XCTAssertEqual(domain, "absolute")
        } else {
            XCTFail("expected a pdf background")
        }
    }

    func testPdfPageStoresTheRoundedSize() {
        let document = documentFromPdf(filename: "notes.pdf", pages: [(width: 100.123456789, height: 80.000001)])
        XCTAssertEqual(document.pages[0].width, 100.12346)
        XCTAssertEqual(document.pages[0].height, 80)
        XCTAssertEqual(document.pages[0].node.value(forAttribute: "width"), "100.12346")
        XCTAssertEqual(document.pages[0].node.value(forAttribute: "height"), "80")
    }

    func testUndoAndRedoReportWhetherTheNextStepIsStructural() throws {
        let document = blankLinedDocument()
        let history = History()
        XCTAssertFalse(history.undoIsStructural)
        XCTAssertFalse(history.redoIsStructural)
        history.push([try insertStroke(document, pageIndex: 0, stroke: sampleStroke())])
        XCTAssertFalse(history.undoIsStructural)
        _ = history.undo(document)
        history.pushStructure(NoopStructure(), document: document, pages: [0])
        XCTAssertTrue(history.undoIsStructural)
        XCTAssertFalse(history.redoIsStructural)
        _ = history.undo(document)
        XCTAssertFalse(history.undoIsStructural)
        XCTAssertTrue(history.redoIsStructural)
        _ = history.redo(document)
        XCTAssertTrue(history.undoIsStructural)
        XCTAssertFalse(history.redoIsStructural)
    }

    func testAppendKeepsEarlierNodeIdentity() throws {
        let document = blankLinedDocument()
        let layer = document.pages[0].layers[0]
        let stamp = XmlText("stamp")
        layer.node.children.append(.text(stamp))
        _ = try insertStroke(document, pageIndex: 0, stroke: sampleStroke())
        XCTAssertTrue(layer.node.children.contains { node in
            if case .text(let text) = node { return text === stamp }
            return false
        })
        XCTAssertEqual(layer.elements.count, 1)
        let kept = layer.node.children
        let edit = Edit(
            pageIndex: 0,
            layerIndex: 0,
            index: 0,
            removed: [],
            inserted: [Piece(model: .stroke(sampleStroke()), node: strokeToNode(sampleStroke()))]
        )
        applyEdit(document, edit)
        XCTAssertEqual(layer.elements.count, 2)
        XCTAssertTrue(layer.node.children[0].element === kept[0].element || layer.node.children.contains { node in
            if case .text(let text) = node { return text === stamp }
            return false
        })
    }

    func testBlankDocumentIsALinedA4Page() {
        let document = blankLinedDocument()
        XCTAssertEqual(document.creator, "xournal-ios")
        XCTAssertEqual(document.fileversion, 4)
        XCTAssertEqual(document.pages.count, 1)
        XCTAssertEqual(document.pages[0].width, a4Width)
        XCTAssertEqual(document.pages[0].height, a4Height)
        XCTAssertEqual(document.pages[0].layers.count, 1)
        XCTAssertTrue(document.pages[0].layers[0].elements.isEmpty)
        if case .solid(let color, let style, let config) = document.pages[0].background {
            XCTAssertEqual(color, white)
            XCTAssertEqual(style, "lined")
            XCTAssertEqual(config, "")
        } else {
            XCTFail("expected lined paper")
        }
    }

    func testGenerationCountsEditsAndStructure() throws {
        let document = blankLinedDocument()
        let history = History()
        XCTAssertEqual(document.generation, 0)
        history.push([try insertStroke(document, pageIndex: 0, stroke: sampleStroke())])
        XCTAssertEqual(document.generation, 1)
        _ = history.undo(document)
        XCTAssertEqual(document.generation, 2)
        history.pushStructure(NoopStructure(), document: document, pages: [0])
        XCTAssertEqual(document.generation, 3)
        _ = history.undo(document)
        XCTAssertEqual(document.generation, 4)
        _ = history.redo(document)
        XCTAssertEqual(document.generation, 5)
    }
}

private final class NoopStructure: StructureStep {
    func undo(_ document: XoppDocument) {}
    func redo(_ document: XoppDocument) {}
}

private extension Element {
    var text: TextBox? {
        if case .text(let box) = self { return box }
        return nil
    }
}

private func sampleStroke() -> Stroke {
    Stroke(
        tool: "pen",
        color: Rgba(r: 255, g: 0, b: 0),
        width: 2,
        points: [
            StrokePoint(x: 0, y: 10, z: -1),
            StrokePoint(x: 100, y: 10, z: -1),
        ],
        fill: -1,
        cap: .round,
        dashes: [6, 3],
        fn: "a.mp3",
        ts: "9"
    )
}

private func documentWithText() -> (XoppDocument, TextBox) {
    let text = TextBox(
        kind: .text,
        font: "Sans",
        size: 12,
        color: black,
        matrix: .translation(x: 1, y: 2),
        text: "keep"
    )
    let textNode = XmlText("keep")
    let textElement = XmlElement(
        name: "text",
        attrs: [
            XmlAttr(name: "font", value: "Sans"),
            XmlAttr(name: "size", value: "12"),
            XmlAttr(name: "x", value: "1"),
            XmlAttr(name: "y", value: "2"),
        ],
        children: [.text(textNode)]
    )
    let layerNode = XmlElement(name: "layer", children: [.element(textElement)])
    let layer = Layer(name: nil, elements: [.text(text)], node: layerNode)
    let pageNode = XmlElement(
        name: "page",
        attrs: [
            XmlAttr(name: "width", value: "200"),
            XmlAttr(name: "height", value: "100"),
        ],
        children: [
            .element(XmlElement(
                name: "background",
                attrs: [
                    XmlAttr(name: "type", value: "solid"),
                    XmlAttr(name: "color", value: "#ffffffff"),
                    XmlAttr(name: "style", value: "plain"),
                ]
            )),
            .element(layerNode),
        ]
    )
    let page = Page(
        width: 200,
        height: 100,
        background: .solid(color: white, style: "plain", config: ""),
        layers: [layer],
        node: pageNode
    )
    let root = XmlElement(
        name: "xournal",
        attrs: [
            XmlAttr(name: "creator", value: "test"),
            XmlAttr(name: "fileversion", value: "4"),
        ],
        children: [
            .element(XmlElement(name: "title", children: [.text(XmlText("T"))])),
            .element(pageNode),
        ]
    )
    let document = XoppDocument(
        creator: "test",
        fileversion: 4,
        title: "T",
        pages: [page],
        xml: XmlDocument(declaration: xoppDeclaration, root: root)
    )
    return (document, text)
}

private func textNode(in layer: Layer) -> XmlText? {
    for node in layer.node.children {
        guard let element = node.element, element.name == "text" else { continue }
        for child in element.children {
            if case .text(let text) = child { return text }
        }
    }
    return nil
}
