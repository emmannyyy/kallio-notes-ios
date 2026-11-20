import XCTest
@testable import XoppCore

/// Write assertions from `format/elementXml.test.ts`. `resizeImage` stays with the transform milestone.
final class ElementXmlTests: XCTestCase {
    func testWritesXYSizeColorAndKeepsAMultilineBody() throws {
        let node = textToNode(TextBox(
            kind: .text,
            font: "Sans",
            size: 12,
            color: Rgba(r: 255, g: 0, b: 0),
            matrix: .translation(x: 10, y: 20.5),
            text: "Hello\nthere & co"
        ))
        XCTAssertEqual(node.attrs.map(\.name), ["font", "size", "x", "y", "color"])
        XCTAssertEqual(node.attrs.map(\.value), ["Sans", "12", "10", "20.5", "#ff0000ff"])
        let back = try roundTrip(node)
        guard case .text(let box) = back else { return XCTFail("expected text") }
        XCTAssertEqual(box.font, "Sans")
        XCTAssertEqual(box.size, 12)
        XCTAssertEqual(box.text, "Hello\nthere & co")
        XCTAssertEqual(box.matrix.xx, 1)
        XCTAssertEqual(box.matrix.yy, 1)
        XCTAssertEqual(box.matrix.x, 10)
        XCTAssertEqual(box.matrix.y, 20.5)
        XCTAssertEqual(box.color, Rgba(r: 255, g: 0, b: 0))
    }

    func testFoldsAUniformScaleAndKeepsARotatedMatrix() throws {
        let scaled = textToNode(TextBox(
            kind: .text,
            font: "Arial Bold",
            size: 12,
            color: Rgba(r: 255, g: 0, b: 0),
            matrix: Matrix(xx: 2, yx: 0, xy: 0, yy: 2, x: 3, y: 4),
            text: "A"
        ))
        XCTAssertEqual(scaled.value(forAttribute: "size"), "24")
        XCTAssertNil(scaled.value(forAttribute: "matrix"))

        let node = textToNode(TextBox(
            kind: .text,
            font: "Sans",
            size: 12,
            color: Rgba(r: 255, g: 0, b: 0),
            matrix: Matrix(xx: 0, yx: 1, xy: -1, yy: 0, x: 5, y: 6),
            text: "B",
            wrap: 40,
            align: .center,
            justify: true,
            fn: "a.mp3",
            ts: "9"
        ))
        XCTAssertEqual(
            node.attrs.map(\.name),
            ["font", "size", "x", "y", "matrix", "color", "wrap", "align", "justify", "ts", "fn"]
        )
        XCTAssertEqual(node.value(forAttribute: "x"), "5")
        XCTAssertEqual(node.value(forAttribute: "y"), "6")
        XCTAssertEqual(node.value(forAttribute: "matrix"), "0 1 -1 0 5 6")
        let back = try roundTrip(node)
        guard case .text(let box) = back else { return XCTFail("expected text") }
        XCTAssertEqual(box.text, "B")
        XCTAssertEqual(box.align, .center)
        XCTAssertTrue(box.justify)
        XCTAssertEqual(box.wrap, 40)
        XCTAssertEqual(box.ts, "9")
        XCTAssertEqual(box.fn, "a.mp3")
    }

    func testLinkAttributeOrder() {
        let node = textToNode(TextBox(
            kind: .link,
            font: "Sans",
            size: 12,
            color: Rgba(r: 255, g: 0, b: 0),
            matrix: .translation(x: 8, y: 9),
            text: "site",
            url: "https://example.com"
        ))
        XCTAssertEqual(node.attrs.map(\.name), ["align", "font", "size", "matrix", "color", "url"])
        XCTAssertEqual(node.value(forAttribute: "align"), "left")
        XCTAssertEqual(node.value(forAttribute: "matrix"), "1 0 0 1 8 9")
        XCTAssertEqual(node.value(forAttribute: "url"), "https://example.com")
    }

    func testTeximageWritesTheFileversion4FrameAndEscapesNewlineInTheAttribute() throws {
        let png = Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
        let node = imageToNode(ImageBox(
            kind: .teximage,
            matrix: nil,
            legacy: LegacyFrame(left: 14.5, top: 15, right: 44.5, bottom: 33, naturalWidth: 40, naturalHeight: 16),
            payload: PayloadRef(XmlText(png.base64EncodedString())),
            latex: "x^2\n+1"
        ))
        XCTAssertEqual(node.name, "teximage")
        XCTAssertEqual(node.attrs.map { "\($0.name)=\($0.value)" }, [
            "text=x^2\n+1",
            "left=14.5",
            "top=15",
            "right=44.5",
            "bottom=33",
            "natural_size=40 16",
        ])
        let back = try roundTrip(node)
        guard case .image(let box) = back else { return XCTFail("expected a teximage") }
        XCTAssertEqual(box.kind, .teximage)
        XCTAssertEqual(box.latex, "x^2\n+1")
        XCTAssertEqual(box.legacy?.left, 14.5)
        XCTAssertEqual(box.legacy?.top, 15)
        XCTAssertEqual(box.legacy?.right, 44.5)
        XCTAssertEqual(box.legacy?.bottom, 33)
        XCTAssertEqual(box.legacy?.naturalWidth, 40)
        XCTAssertEqual(box.legacy?.naturalHeight, 16)
        XCTAssertEqual(box.payload.text, png.base64EncodedString())
        let saved = String(decoding: serializeXml(XmlDocument(
            declaration: nil,
            root: XmlElement(name: "wrap", children: [.element(node)])
        )), as: UTF8.self)
        XCTAssertTrue(saved.contains("text=\"x^2&#10;+1\""))
        XCTAssertFalse(saved.contains("text=\"x^2\n"))
    }

    func testImageRoundTripsAFrameAndARebuiltFrame() throws {
        let bytes = Data([9, 8, 7])
        let image = ImageBox(
            kind: .image,
            matrix: nil,
            legacy: LegacyFrame(left: 12, top: 30, right: 92, bottom: 70, naturalWidth: 160, naturalHeight: 80),
            payload: PayloadRef(XmlText(bytes.base64EncodedString()))
        )
        let back = try roundTrip(imageToNode(image))
        guard case .image(let parsed) = back else { return XCTFail("expected an image") }
        XCTAssertEqual(parsed.kind, .image)
        XCTAssertEqual(parsed.legacy?.left, 12)
        XCTAssertEqual(parsed.legacy?.top, 30)
        XCTAssertEqual(parsed.legacy?.right, 92)
        XCTAssertEqual(parsed.legacy?.bottom, 70)
        XCTAssertEqual(parsed.legacy?.naturalWidth, 160)
        XCTAssertEqual(parsed.legacy?.naturalHeight, 80)
        XCTAssertEqual(parsed.payload.text, bytes.base64EncodedString())

        let resized = imageToNode(ImageBox(
            kind: .image,
            matrix: nil,
            legacy: LegacyFrame(left: 1, top: 2, right: 21, bottom: 12, naturalWidth: 160, naturalHeight: 80),
            payload: parsed.payload
        ))
        XCTAssertEqual(resized.attrs.map(\.name), ["left", "top", "right", "bottom", "natural_size"])
        XCTAssertEqual(resized.attrs.map(\.value), ["1", "2", "21", "12", "160 80"])
        let again = try roundTrip(resized)
        guard case .image(let frame) = again else { return XCTFail("expected an image") }
        XCTAssertEqual(frame.legacy?.left, 1)
        XCTAssertEqual(frame.legacy?.top, 2)
        XCTAssertEqual(frame.legacy?.right, 21)
        XCTAssertEqual(frame.legacy?.bottom, 12)
    }

    func testPositiveScaleImageUsesTheLegacyFrame() {
        let node = imageToNode(ImageBox(
            kind: .image,
            matrix: Matrix(xx: 2, yx: 0, xy: 0, yy: 3, x: 1, y: 4),
            legacy: LegacyFrame(left: 0, top: 0, right: 0, bottom: 0, naturalWidth: 10, naturalHeight: 5),
            payload: PayloadRef(XmlText("QQ=="))
        ))
        XCTAssertEqual(node.attrs.map(\.name), ["left", "top", "right", "bottom", "natural_size"])
        XCTAssertEqual(node.value(forAttribute: "left"), "1")
        XCTAssertEqual(node.value(forAttribute: "top"), "4")
        XCTAssertEqual(node.value(forAttribute: "right"), "21")
        XCTAssertEqual(node.value(forAttribute: "bottom"), "19")
    }

    func testRotatedImageKeepsTheMatrix() {
        let node = imageToNode(ImageBox(
            kind: .image,
            matrix: Matrix(xx: 0, yx: 1, xy: -1, yy: 0, x: 1, y: 2),
            legacy: nil,
            payload: PayloadRef(XmlText("QQ=="))
        ))
        XCTAssertEqual(node.attrs.map(\.name), ["matrix"])
        XCTAssertEqual(node.value(forAttribute: "matrix"), "0 1 -1 0 1 2")
    }

    func testRotatedImageWritesTheLegacyFrameAndParsesTheMatrix() throws {
        let matrix = Matrix(xx: 0, yx: 1, xy: -1, yy: 0, x: 40, y: 40)
        let node = imageToNode(ImageBox(
            kind: .image,
            matrix: matrix,
            legacy: LegacyFrame(left: 0, top: 0, right: 0, bottom: 0, naturalWidth: 8, naturalHeight: 8),
            payload: PayloadRef(XmlText("QQ=="))
        ))
        XCTAssertEqual(node.attrs.map(\.name), ["left", "top", "right", "bottom", "natural_size", "matrix"])
        XCTAssertEqual(node.value(forAttribute: "left"), "32")
        XCTAssertEqual(node.value(forAttribute: "top"), "40")
        XCTAssertEqual(node.value(forAttribute: "right"), "40")
        XCTAssertEqual(node.value(forAttribute: "bottom"), "48")
        XCTAssertEqual(node.value(forAttribute: "matrix"), "0 1 -1 0 40 40")
        let again = try roundTrip(node)
        guard case .image(let parsed) = again else { return XCTFail("expected an image") }
        XCTAssertEqual(parsed.matrix, matrix)
        XCTAssertNil(parsed.legacy)
    }

    private func roundTrip(_ node: XmlElement) throws -> Element {
        let document = try parseXml("""
        <?xml version="1.0" standalone="no"?>
        <xournal fileversion="4"><page width="100" height="100"><layer></layer></page></xournal>
        """)
        let page = try XCTUnwrap(document.root.children.compactMap(\.element).first { $0.name == "page" })
        let layer = try XCTUnwrap(page.children.compactMap(\.element).first { $0.name == "layer" })
        layer.children.append(.element(node))
        let again = try parseXml(serializeXml(document))
        let savedPage = try XCTUnwrap(again.root.children.compactMap(\.element).first { $0.name == "page" })
        let savedLayer = try XCTUnwrap(savedPage.children.compactMap(\.element).first { $0.name == "layer" })
        let saved = try XCTUnwrap(savedLayer.children.compactMap(\.element).first)
        return try parseElement(saved)
    }
}
