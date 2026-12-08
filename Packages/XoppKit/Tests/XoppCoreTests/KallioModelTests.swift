import Foundation
import XCTest
@testable import XoppCore

/// Card 103: stable ids, lazy pages and deferred XML nodes. Tests 1–14 are the card's; the ones
/// after them cover rules 5, 6 and 8.
final class KallioModelTests: XCTestCase {
    // MARK: Helpers

    private func stroke(_ points: [(Double, Double)] = [(0, 0), (50, 0), (100, 0)], id: UInt64? = nil) -> Stroke {
        Stroke(
            tool: "pen",
            color: black,
            width: 2,
            points: points.map { StrokePoint(x: $0.0, y: $0.1, z: -1) },
            id: id ?? newElementId()
        )
    }

    private func textBox(_ text: String = "hello", wrap: Double? = nil) -> TextBox {
        TextBox(kind: .text, font: "Sans", size: 12, color: black, matrix: .identity, text: text, wrap: wrap)
    }

    private func imageElement(_ payload: PayloadRef = PayloadRef(XmlText("AQID"))) -> Element {
        .image(ImageBox(kind: .image, matrix: .identity, legacy: nil, payload: payload))
    }

    private func layer(_ elements: [Element]) -> Layer {
        let node = XmlElement(name: "layer", children: elements.map { .element(elementToNode($0)) })
        return Layer(name: nil, elements: elements, node: node)
    }

    private func background() -> XmlElement {
        XmlElement(name: "background", attrs: [
            XmlAttr(name: "type", value: "solid"),
            XmlAttr(name: "color", value: "#ffffffff"),
            XmlAttr(name: "style", value: "lined"),
        ])
    }

    private final class Loader: PageContentLoader {
        struct Broken: Error {}

        var calls = 0
        let layers: [Layer]
        let fails: Bool

        init(layers: [Layer] = [], fails: Bool = false) {
            self.layers = layers
            self.fails = fails
        }

        func loadLayers(for page: Page) throws -> [Layer] {
            calls += 1
            if fails { throw Broken() }
            return layers
        }
    }

    private func lazyPage(_ loader: Loader, width: Double = 595.27559, height: Double = 841.88976) -> Page {
        Page(
            lazyId: newPageId(),
            width: width,
            height: height,
            background: .solid(color: white, style: "lined", config: ""),
            backgroundNode: background(),
            loader: loader
        )
    }

    private func document(_ pages: [Page]) -> XoppDocument {
        let root = XmlElement(name: "xournal", children: pages.map { .element($0.node) })
        return XoppDocument(
            creator: "test",
            fileversion: 4,
            title: xoppTitle,
            pages: pages,
            xml: XmlDocument(declaration: xoppDeclaration, root: root)
        )
    }

    private func eagerDocument(_ layers: [[Element]]) throws -> XoppDocument {
        let node = XmlElement(name: "page", attrs: [
            XmlAttr(name: "width", value: "595"),
            XmlAttr(name: "height", value: "842"),
        ], children: [.element(background())] + layers.map { .element(layer($0).node) })
        return document([try parsePage(node)])
    }

    // MARK: Card tests

    func testNewIds() throws {
        let ids = (0..<1000).map { _ in newElementId() }
        XCTAssertFalse(ids.contains(0))
        XCTAssertEqual(Set(ids).count, 1000)
        let pattern = "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$"
        XCTAssertNotNil(newPageId().range(of: pattern, options: .regularExpression))
    }

    func testStrokeEqualityIgnoresId() {
        let a = stroke(id: 1)
        let b = stroke(id: 2)
        XCTAssertNotEqual(a.id, b.id)
        XCTAssertTrue(a == b)
    }

    func testTransformsKeepIds() throws {
        let s = Element.stroke(stroke())
        let t = Element.text(textBox())
        let i = imageElement()
        for e in [s, t, i] {
            XCTAssertEqual(translateElement(e, 5, 5).id, e.id)
            XCTAssertEqual(try XCTUnwrap(transformElement(e, scaleAbout(0, 0, 2))).id, e.id)
            XCTAssertEqual(try XCTUnwrap(rotateElement(e, 0, 0, 0.5)).id, e.id)
            XCTAssertNotEqual(cloneElement(e).id, e.id)
            XCTAssertEqual(e.withId(7).id, 7)
        }
        // Scaling an image needs a size, so it gets one from a frame.
        for e in [s, t] {
            XCTAssertEqual(try XCTUnwrap(scaleElement(e, 2, 3, 0, 0)).id, e.id)
            XCTAssertEqual(try XCTUnwrap(recolorElement(e, white)).id, e.id)
        }
        let framed = Element.image(ImageBox(
            kind: .image,
            matrix: nil,
            legacy: LegacyFrame(left: 0, top: 0, right: 10, bottom: 10, naturalWidth: 10, naturalHeight: 10),
            payload: PayloadRef(XmlText("AQID"))
        ))
        XCTAssertEqual(try XCTUnwrap(scaleElement(framed, 2, 2, 0, 0)).id, framed.id)
        XCTAssertEqual(try XCTUnwrap(resizeImage(framed, Box(minX: 0, minY: 0, maxX: 5, maxY: 5))).id, framed.id)

        XCTAssertEqual(try XCTUnwrap(setStrokeWidth(s, 4)).id, s.id)
        XCTAssertEqual(try XCTUnwrap(setTextSize(t, 20)).id, t.id)
        guard case .text(let box) = t else { return XCTFail("text") }
        XCTAssertEqual(try XCTUnwrap(revisedText(box, text: "new", font: "Serif", size: 9, color: black)).id, t.id)
        XCTAssertEqual(
            try XCTUnwrap(revisedText(box, text: "new", font: "Serif", size: 9, color: black, wrap: 80)).id,
            t.id
        )
        XCTAssertNil(Element.unknown(name: "x", node: XmlElement(name: "x")).id)
    }

    func testShapeEditKeepsId() {
        let line = stroke([(0, 0), (200, 0)])
        let edited = strokeWithShape(line, .line(a: Pt(x: 0, y: 0), b: Pt(x: 100, y: 40)))
        XCTAssertEqual(edited.id, line.id)
    }

    func testEraserPiecesGetNewIds() throws {
        let original = stroke()
        let pieces = try XCTUnwrap(splitStroke(original, 50, 0, 5))
        XCTAssertEqual(pieces.count, 2)
        let ids = pieces.map(\.id)
        XCTAssertFalse(ids.contains(original.id))
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testChangePagePaperKeepsIds() throws {
        let doc = try eagerDocument([
            [.stroke(stroke()), .stroke(stroke([(0, 10), (10, 10)]))],
            [.stroke(stroke([(0, 20), (10, 20)]))],
        ])
        let page = doc.pages[0]
        let layerIds = page.layers.map(\.id)
        let elementIds = page.layers.map { $0.elements.map(\.id) }

        XCTAssertNotNil(try changePagePaper(doc, 0, style: "graph", color: "yellow"))

        let next = doc.pages[0]
        XCTAssertFalse(next === page)
        XCTAssertEqual(next.id, page.id)
        XCTAssertEqual(next.layers.map(\.id), layerIds)
        XCTAssertEqual(next.layers.map { $0.elements.map(\.id) }, elementIds)
    }

    func testDuplicatePageNewIds() throws {
        let doc = try eagerDocument([[.stroke(stroke()), .text(textBox())], [imageElement()]])
        let page = doc.pages[0]
        let copy = try duplicatePageModel(page)
        func ids(_ page: Page) -> Set<UInt64> {
            Set(page.layers.map(\.id) + page.layers.flatMap { $0.elements.compactMap(\.id) })
        }
        XCTAssertNotEqual(copy.id, page.id)
        XCTAssertEqual(ids(copy).count, 5)
        XCTAssertTrue(ids(copy).isDisjoint(with: ids(page)))
    }

    func testDeferredElementFillsOnce() {
        let eager = strokeToNode(stroke())
        var count = 0
        let deferred = XmlElement(name: "stroke", deferred: {
            count += 1
            return (attrs: eager.attrs, children: eager.children)
        })
        XCTAssertEqual(count, 0)
        XCTAssertFalse(deferred.isFilled)
        _ = deferred.attrs
        _ = deferred.attrs
        _ = deferred.children
        XCTAssertEqual(count, 1)
        XCTAssertTrue(deferred.isFilled)
        XCTAssertEqual(serializeElement(deferred), serializeElement(eager))

        // A write fills first, and a clone is eager.
        let written = XmlElement(name: "stroke", deferred: { (attrs: eager.attrs, children: eager.children) })
        written.attrs.append(XmlAttr(name: "extra", value: "1"))
        XCTAssertEqual(written.attrs.count, eager.attrs.count + 1)
        let source = XmlElement(name: "stroke", deferred: { (attrs: eager.attrs, children: eager.children) })
        let clone = cloneElement(source)
        XCTAssertTrue(clone.isFilled)
        XCTAssertEqual(serializeElement(clone), serializeElement(eager))
    }

    func testLazyPage() {
        let loader = Loader(layers: [layer([.stroke(stroke())])])
        let page = lazyPage(loader)
        XCTAssertEqual(loader.calls, 0)
        XCTAssertEqual(page.width, 595.27559)
        XCTAssertEqual(page.height, 841.88976)
        XCTAssertEqual(page.background, .solid(color: white, style: "lined", config: ""))
        XCTAssertFalse(page.id.isEmpty)
        XCTAssertFalse(page.isLoaded)
        XCTAssertEqual(page.backgroundElement.name, "background")
        XCTAssertEqual(loader.calls, 0)

        XCTAssertEqual(page.layers.count, 1)
        XCTAssertEqual(loader.calls, 1)
        _ = page.layers
        _ = page.node.children
        page.load()
        XCTAssertEqual(loader.calls, 1)
        XCTAssertTrue(page.isLoaded)
        XCTAssertNil(page.damage)
        XCTAssertNil(page.activeLayer)
        XCTAssertEqual(page.revision, 0)
        XCTAssertEqual(page.node.children.count, 2)
    }

    func testLazyPageThroughNode() {
        let loader = Loader(layers: [layer([.stroke(stroke())])])
        let page = lazyPage(loader)
        XCTAssertEqual(page.node.children.count, 2)
        XCTAssertEqual(loader.calls, 1)
        XCTAssertTrue(page.isLoaded)
        XCTAssertEqual(page.layers.count, 1)
        XCTAssertEqual(loader.calls, 1)
    }

    func testLazyPageDamaged() {
        let loader = Loader(fails: true)
        let page = lazyPage(loader)
        XCTAssertTrue(page.layers.isEmpty)
        XCTAssertNotNil(page.damage)
        XCTAssertTrue(page.isLoaded)
        XCTAssertEqual(page.node.children.count, 1)
        XCTAssertEqual(page.node.children.first?.element?.name, "background")
        page.load()
        XCTAssertEqual(loader.calls, 1)
    }

    func testLazyPageSerialisesLikeEager() throws {
        let doc = documentFromPdf(filename: "notes.pdf", pages: [(width: 595.27559, height: 841.88976)])
        _ = try insertElements(doc, pageIndex: 0, elements: [
            .stroke(stroke()),
            .stroke(stroke([(10, 10), (20, 30)])),
        ])
        let eager = doc.pages[0]
        // A lazy page writes no line breaks between the background and the layers.
        eager.node.children = eager.node.children.filter { $0.element != nil }
        let loader = Loader(layers: eager.layers)
        let lazy = Page(
            lazyId: eager.id,
            width: eager.width,
            height: eager.height,
            background: eager.background,
            backgroundNode: eager.backgroundElement,
            loader: loader
        )
        let eagerRoot = XmlDocument(declaration: xoppDeclaration, root: XmlElement(name: "xournal", children: [.element(eager.node)]))
        let lazyRoot = XmlDocument(declaration: xoppDeclaration, root: XmlElement(name: "xournal", children: [.element(lazy.node)]))
        XCTAssertEqual(loader.calls, 0)
        XCTAssertEqual(serializeElement(lazy.node), serializeElement(eager.node))
        XCTAssertEqual(serializeXml(lazyRoot), serializeXml(eagerRoot))
        XCTAssertEqual(loader.calls, 1)
    }

    func testPayloadProvider() {
        let payload = PayloadRef(provider: { Data([1, 2, 3]) })
        XCTAssertEqual(payload.decodedData(), Data([1, 2, 3]))
        XCTAssertEqual(payload.text, "AQID")
        XCTAssertNil(payload.textNode)
        XCTAssertTrue(payload.textNodes.isEmpty)
        XCTAssertTrue(payload.isProvided)
        XCTAssertFalse(PayloadRef(XmlText("AQID")).isProvided)
        XCTAssertFalse(PayloadRef(textNodes: []).isProvided)
        let missing = PayloadRef(provider: { nil })
        XCTAssertEqual(missing.text, "")
        XCTAssertEqual(missing.decodedData(), Data())
    }

    func testNoRetainCycle() {
        let loader = Loader(layers: [layer([.stroke(stroke())])])
        weak var loaded: Page?
        weak var unloaded: Page?
        autoreleasepool {
            let page = lazyPage(loader)
            page.load()
            loaded = page
            unloaded = lazyPage(Loader())
        }
        XCTAssertNil(loaded)
        XCTAssertNil(unloaded)
    }

    // MARK: Rules 5, 6 and 8

    func testProvidedPayloadIsWrittenAndMeasured() {
        // A 1×1 PNG header is enough for the size reader.
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!
        let element = imageElement(PayloadRef(provider: { png }))
        let node = elementToNode(element)
        XCTAssertTrue(String(decoding: serializeElement(node), as: UTF8.self).contains(png.base64EncodedString()))
        guard case .image(let box) = element else { return XCTFail("image") }
        XCTAssertEqual(imagePixelSize(box)?.w, 1)
        XCTAssertEqual(imagePixelSize(box)?.h, 1)
    }

    func testChangePagePaperKeepsProvidedPayload() throws {
        let payload = PayloadRef(provider: { Data([1, 2, 3]) })
        let image = imageElement(payload)
        let doc = try eagerDocument([[.text(textBox())]])
        _ = try insertElements(doc, pageIndex: 0, elements: [image])

        XCTAssertNotNil(try changePagePaper(doc, 0, style: "graph", color: "white"))

        guard case .image(let box) = doc.pages[0].layers[0].elements[1] else { return XCTFail("image") }
        XCTAssertTrue(box.payload === payload)
        XCTAssertEqual(box.id, image.id)
    }

    func testPasteAndDuplicateRenewIdsAndMoveKeepsThem() throws {
        let doc = try eagerDocument([[.stroke(stroke())]])
        let original = try XCTUnwrap(doc.pages[0].layers[0].elements[0].id)
        let selection = Selection(pageIndex: 0, layerIndex: 0, indexes: [0])
        let board = copySelection(doc, selection)
        _ = try pasteClipboard(doc, pageIndex: 0, board, 1)
        _ = try pasteClipboard(doc, pageIndex: 0, board, 2)
        _ = try duplicateSelection(doc, selection)
        let ids = doc.pages[0].layers[0].elements.compactMap(\.id)
        XCTAssertEqual(ids.count, 4)
        XCTAssertEqual(Set(ids).count, 4)

        doc.pages.append(try makeInsertedPage(doc.pages[0]))
        _ = try moveSelectionToPage(doc, selection, 1, 5, 5)
        XCTAssertEqual(doc.pages[1].layers[0].elements.map(\.id), [original])
    }

    func testPageEditsDoNotLoadLazyPages() throws {
        let loader = Loader(layers: [layer([.text(textBox(wrap: 100))])])
        let first = lazyPage(loader)
        let second = lazyPage(loader)
        let doc = document([first, second])

        XCTAssertFalse(usesWrap(doc))
        _ = try insertBlankPage(doc, 1, like: 0)
        _ = movePage(doc, from: 0, to: 2)
        _ = deletePage(doc, 0)
        XCTAssertEqual(loader.calls, 0)
        XCTAssertFalse(first.isLoaded)
        XCTAssertFalse(second.isLoaded)

        second.load()
        XCTAssertTrue(usesWrap(doc))
    }
}
