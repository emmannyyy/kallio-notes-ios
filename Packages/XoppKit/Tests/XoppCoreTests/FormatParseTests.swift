import Foundation
import XCTest
@testable import XoppCore

final class FormatParseTests: XCTestCase {
    func testScanDoublesMatchesXournalNumberScan() {
        XCTAssertEqual(scanDoubles("1 2.5 -3"), [1, 2.5, -3])
        XCTAssertEqual(scanDoubles("1.5 0.4 0.5"), [1.5, 0.4, 0.5])
        XCTAssertEqual(scanDoubles("  +12.0  "), [12])
        XCTAssertEqual(scanDoubles(".5"), [0.5])
        XCTAssertEqual(scanDoubles("1."), [1])
        XCTAssertEqual(scanDoubles("1e2"), [100])
        XCTAssertEqual(scanDoubles("1E-2"), [0.01])
        XCTAssertEqual(scanDoubles("1e"), [1])
        XCTAssertEqual(scanDoubles("1e+"), [1])
        XCTAssertEqual(scanDoubles("1e+2"), [100])
        XCTAssertEqual(scanDoubles("1abc 2"), [1, 2])
        XCTAssertEqual(scanDoubles("12x34"), [12, 34])
        XCTAssertEqual(scanDoubles("1.2.3"), [1.2, 0.3])
        XCTAssertEqual(scanDoubles(""), [])
        XCTAssertEqual(scanDoubles("e10"), [10])
        XCTAssertEqual(scanDoubles(" \u{0c}1"), [1])
        let negativeZero = scanDoubles("-0")
        XCTAssertEqual(negativeZero.count, 1)
        XCTAssertEqual(negativeZero[0], 0)
        XCTAssertTrue(negativeZero[0].sign == .minus)
        XCTAssertEqual(parseDoubleLoose("1.5junk", fallback: 9), 1.5)
        XCTAssertEqual(parseDoubleLoose("nope", fallback: 9), 9)
        XCTAssertEqual(parseIntLoose("2ll", fallback: -1), 2)
        XCTAssertEqual(parseIntLoose("  -4x", fallback: -1), -4)
        XCTAssertEqual(parseIntLoose("no", fallback: -1), -1)
        XCTAssertEqual(parseIntLoose("+12", fallback: -1), 12)
    }

    func testParseLineStyle() {
        XCTAssertEqual(parseLineStyle(nil), [])
        XCTAssertEqual(parseLineStyle("plain"), [])
        XCTAssertEqual(parseLineStyle("none"), [])
        XCTAssertEqual(parseLineStyle("dash"), [6, 3])
        XCTAssertEqual(parseLineStyle("dashdot"), [6, 3, 0.5, 3])
        XCTAssertEqual(parseLineStyle("dot"), [0.5, 3])
        XCTAssertEqual(parseLineStyle("cust: 1 2.5"), [1, 2.5])
        XCTAssertEqual(parseLineStyle("weird"), [])
    }

    func testParseColor() {
        let fallback = Rgba(r: 1, g: 2, b: 3, a: 4)
        XCTAssertEqual(parseColor(nil, fallback: fallback), fallback)
        XCTAssertEqual(parseColor("   ", fallback: fallback), fallback)
        XCTAssertEqual(parseColor("nope", fallback: fallback), fallback)
        XCTAssertEqual(parseColor("#xyz", fallback: fallback), fallback)
        XCTAssertEqual(parseColor("#fff", fallback: fallback), fallback)
        XCTAssertEqual(parseColor("#ff0000", fallback: fallback), Rgba(r: 255, g: 0, b: 0, a: 255))
        XCTAssertEqual(parseColor("#ff00007f", fallback: fallback), Rgba(r: 255, g: 0, b: 0, a: 127))
        XCTAssertEqual(parseColor(" Blue ", fallback: fallback), Rgba(r: 0xa0, g: 0xe8, b: 0xff))
        XCTAssertEqual(parseColor("grey", fallback: fallback), Rgba(r: 0x80, g: 0x80, b: 0x80))
        XCTAssertEqual(parseColor("gray", fallback: fallback), parseColor("grey", fallback: fallback))
        XCTAssertEqual(parseColor("red", fallback: fallback), Rgba(r: 255, g: 0, b: 0))
        XCTAssertEqual(parseColor("lightblue", fallback: fallback), Rgba(r: 0, g: 0xbf, b: 255))
        XCTAssertEqual(parseColor("lightgreen", fallback: fallback), Rgba(r: 0, g: 255, b: 0))
        XCTAssertEqual(parseColor("magenta", fallback: fallback), Rgba(r: 255, g: 0, b: 255))
        XCTAssertEqual(parseColor("white", fallback: fallback), white)
        XCTAssertEqual(parseColor("black", fallback: fallback), black)
    }

    func testPlainXmlIsNotGunzippedAndBadGzipThrows() throws {
        let xml = "<xournal fileversion=\"4\"></xournal>"
        let data = Data(xml.utf8)
        XCTAssertEqual(try decodeXopp(data), data)
        let document = try readXopp(data)
        XCTAssertEqual(document.fileversion, 4)
        XCTAssertEqual(document.pages.count, 0)

        let bad = Data([0x1f, 0x8b, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff])
        XCTAssertThrowsError(try decodeXopp(bad)) { error in
            XCTAssertTrue(String(describing: error).contains("Bad gzip"), String(describing: error))
        }
        XCTAssertThrowsError(try readXopp(bad)) { error in
            XCTAssertTrue(String(describing: error).contains("Bad gzip"), String(describing: error))
        }
    }

    func testMalformedXmlThrowsAClearError() {
        assertParseError("<xournal>", "Unclosed element <xournal>")
        assertParseError("<xournal><page></xournal>", "Unclosed element <page>")
        assertParseError("<?xml version=\"1.0\"", "Unclosed XML declaration")
        assertParseError("<xournal><!-- comment</xournal>", "Unclosed comment")
        assertParseError("<xournal><![CDATA[abc</xournal>", "Unclosed CDATA")
        assertParseError("<xournal a=\"1></xournal>", "Unclosed attribute")
        assertParseError("<xournal><?xml-stylesheet</xournal>", "Unclosed processing instruction")
        assertParseError("", "Expected element")
        assertParseError("<>", "Empty element name")
    }

    func testParserKeepsOrderWhitespaceCommentsAndCdata() throws {
        let xml = "\u{feff}<?xml version=\"1.0\" standalone=\"no\"?>\n<xournal fileversion=\"4\" extra=\"keep\">\n<!-- note --><page width=\"10\" height=\"20\"><layer> <![CDATA[a & b]]></layer></page></xournal>"
        let document = try parseXml(xml)
        XCTAssertEqual(document.declaration, "<?xml version=\"1.0\" standalone=\"no\"?>")
        XCTAssertEqual(document.root.attrs.map(\.name), ["fileversion", "extra"])
        let children = document.root.children
        XCTAssertEqual(text(children[0]), "\n")
        if case .comment(let comment) = children[1] {
            XCTAssertEqual(comment.text, " note ")
        } else {
            XCTFail("expected a comment")
        }
        let page = try XCTUnwrap(children[2].element)
        let layer = try XCTUnwrap(page.children[0].element)
        XCTAssertEqual(text(layer.children[0]), " ")
        XCTAssertEqual(text(layer.children[1]), "a & b")
    }

    func testRoundTripParsingCases() throws {
        let xml = """
        <?xml version="1.0" standalone="no"?>
        <xournal creator="test" fileversion="5" extra="keep-me">
        <title>T</title>
        <page width="100" height="200" margin="4">
        <background type="pdf" domain="absolute" filename="a.pdf" pageno="2ll"/>
        <layer name="L">
        <stroke tool="pen" color="#ff0000ff" width="1.5 0.4 0.5" capStyle="butt" style="cust: 1 2.5" fn="a.mp3" ts="3">0 0 1 1 2 2</stroke>
        <text font="Sans" size="12" matrix="1 0 0 1 3 4" color="#000000ff">hi &amp; bye</text>
        <foo bar="1"><!--c-->zz</foo>
        <timestamp>9</timestamp>
        </layer>
        </page>
        <audio fn="a.mp3">QQ==</audio>
        </xournal>
        """
        let document = try readXopp(Data(xml.utf8))
        XCTAssertEqual(document.fileversion, 5)
        XCTAssertEqual(document.creator, "test")
        XCTAssertEqual(document.title, "T")
        XCTAssertEqual(document.xml.root.attrs.map(\.name), ["creator", "fileversion", "extra"])
        XCTAssertTrue(document.xml.root.children.contains { $0.element?.name == "audio" })
        let page = document.pages[0]
        guard case .pdf(let pageIndex, let filename, let domain) = page.background else {
            return XCTFail("expected a pdf background")
        }
        XCTAssertEqual(pageIndex, 1)
        XCTAssertEqual(filename, "a.pdf")
        XCTAssertEqual(domain, "absolute")
        XCTAssertEqual(page.layers[0].name, "L")
        XCTAssertEqual(page.layers[0].elements.map(\.kind), ["stroke", "text", "unknown"])
        let stroke = try XCTUnwrap(page.layers[0].elements[0].stroke)
        XCTAssertEqual(stroke.width, 1.5)
        XCTAssertEqual(stroke.cap, .butt)
        XCTAssertEqual(stroke.dashes, [1, 2.5])
        XCTAssertEqual(stroke.fn, "a.mp3")
        XCTAssertEqual(stroke.ts, "3")
        XCTAssertEqual(stroke.points.map(\.z), [0.4, 0.5, -1])
        guard case .text(let text) = page.layers[0].elements[1] else {
            return XCTFail("expected text")
        }
        XCTAssertEqual(text.text, "hi & bye")
        XCTAssertEqual(text.matrix.x, 3)
        XCTAssertEqual(text.matrix.y, 4)
        guard case .unknown(let name, let node) = page.layers[0].elements[2] else {
            return XCTFail("expected unknown")
        }
        XCTAssertEqual(name, "foo")
        XCTAssertEqual(node.value(forAttribute: "bar"), "1")
        if case .comment(let comment) = node.children[0] {
            XCTAssertEqual(comment.text, "c")
        } else {
            XCTFail("expected the unknown node's comment")
        }
        let unknown = signatureElementNode(modelSignature(document))
        guard case .object(let fields) = unknown else {
            return XCTFail("missing unknown signature")
        }
        guard case .array(let attrs) = fields["attrs"] else {
            return XCTFail("attrs")
        }
        XCTAssertEqual(attrs, [.object(["name": .string("bar"), "value": .string("1")])])
        XCTAssertTrue(page.layers[0].node.children.contains { $0.element?.name == "timestamp" })
    }

    func testTextImageParsingCases() throws {
        let text = try onlyElement("""
        <text font="Sans" size="12" x="10" y="20.5" color="#ff0000ff">Hello
        there &amp; co</text>
        """)
        guard case .text(let box) = text else { return XCTFail("expected text") }
        XCTAssertEqual(box.kind, .text)
        XCTAssertEqual(box.font, "Sans")
        XCTAssertEqual(box.size, 12)
        XCTAssertEqual(box.text, "Hello\nthere & co")
        XCTAssertEqual(box.matrix.xx, 1)
        XCTAssertEqual(box.matrix.yy, 1)
        XCTAssertEqual(box.matrix.x, 10)
        XCTAssertEqual(box.matrix.y, 20.5)
        XCTAssertEqual(box.color, Rgba(r: 255, g: 0, b: 0, a: 255))

        let rotated = try onlyElement("""
        <text font="Sans" size="12" matrix="0 1 -1 0 5 6" color="#ff0000ff" wrap="40" align="center" justify="true" ts="9" fn="a.mp3">B</text>
        """)
        guard case .text(let rotatedBox) = rotated else { return XCTFail("expected text") }
        XCTAssertEqual(rotatedBox.text, "B")
        XCTAssertEqual(rotatedBox.align, .center)
        XCTAssertEqual(rotatedBox.justify, true)
        XCTAssertEqual(rotatedBox.wrap, 40)
        XCTAssertEqual(rotatedBox.ts, "9")
        XCTAssertEqual(rotatedBox.fn, "a.mp3")
        XCTAssertEqual(rotatedBox.matrix.yx, 1)
        XCTAssertEqual(rotatedBox.matrix.xy, -1)

        let formula = try onlyElement("""
        <teximage text="x^2&#10;+1" left="14.5" top="15" right="44.5" bottom="33" natural_size="40 16">iVBORw0KGgo=</teximage>
        """)
        guard case .image(let tex) = formula else { return XCTFail("expected teximage") }
        XCTAssertEqual(tex.kind, .teximage)
        XCTAssertEqual(tex.latex, "x^2\n+1")
        XCTAssertNil(tex.matrix)
        XCTAssertEqual(tex.legacy, LegacyFrame(left: 14.5, top: 15, right: 44.5, bottom: 33, naturalWidth: 40, naturalHeight: 16))
        XCTAssertTrue(tex.payload.textNode?.holdsSourceRange == true)
        let png = try XCTUnwrap(Data(base64Encoded: tex.payload.text))
        XCTAssertEqual(Array(png.prefix(4)), [0x89, 0x50, 0x4e, 0x47])

        let image = try onlyElement("""
        <image left="12" top="30" right="92" bottom="70" natural_size="160 80">CQgH</image>
        """)
        guard case .image(let pasted) = image else { return XCTFail("expected image") }
        XCTAssertEqual(pasted.kind, .image)
        XCTAssertEqual(
            pasted.legacy,
            LegacyFrame(left: 12, top: 30, right: 92, bottom: 70, naturalWidth: 160, naturalHeight: 80)
        )
        XCTAssertTrue(pasted.payload.textNode?.holdsSourceRange == true)
        let bytes = try XCTUnwrap(Data(base64Encoded: pasted.payload.text))
        XCTAssertEqual(Array(bytes), [9, 8, 7])

        let attached = try onlyElement("""
        <image left="0" top="0" right="1" bottom="1"><attachment path="img.png"/></image>
        """)
        guard case .image(let attachment) = attached else { return XCTFail("expected image") }
        XCTAssertEqual(attachment.attachment, "img.png")
        XCTAssertEqual(attachment.payload.text, "")
    }

    func testOldPressuresWinAndTheLastPointHasNoWidth() throws {
        let element = try onlyElement("""
        <stroke tool="pen" color="#000000ff" width="2 9 9" pressures="0.3 0.4">0 0 1 1 2 2 3 3</stroke>
        """)
        let stroke = try XCTUnwrap(element.stroke)
        XCTAssertEqual(stroke.width, 2)
        XCTAssertEqual(stroke.points.map(\.z), [0.3, 0.4, -1])
        XCTAssertEqual(stroke.points.map(\.x), [0, 1, 2])

        let bare = try onlyElement("<stroke>0 0 1 1</stroke>")
        let plain = try XCTUnwrap(bare.stroke)
        XCTAssertEqual(plain.tool, "pen")
        XCTAssertEqual(plain.width, 1)
        XCTAssertEqual(plain.color, black)
        XCTAssertEqual(plain.points.map(\.z), [-1, -1])
        XCTAssertEqual(plain.fill, -1)
        XCTAssertEqual(plain.cap, .round)

        let page = try readXopp(Data("<xournal fileversion=\"4\"><page><layer></layer></page></xournal>".utf8))
        XCTAssertEqual(page.pages[0].width, 595)
        XCTAssertEqual(page.pages[0].height, 842)
        XCTAssertEqual(page.pages[0].background, .solid(color: white, style: "plain", config: ""))
    }

    private func assertParseError(_ xml: String, _ needle: String) {
        XCTAssertThrowsError(try parseXml(xml)) { error in
            XCTAssertTrue(String(describing: error).contains(needle), String(describing: error))
        }
    }

    private func onlyElement(_ xml: String) throws -> Element {
        let document = try readXopp(Data("""
        <?xml version="1.0" standalone="no"?>
        <xournal fileversion="4"><page width="100" height="100"><layer>
        \(xml)
        </layer></page></xournal>
        """.utf8))
        return try XCTUnwrap(document.pages[0].layers[0].elements.first)
    }

    private func text(_ node: XmlNode) -> String? {
        if case .text(let text) = node { return text.text }
        return nil
    }

    /// The unknown element's node, in the outer signature shape (`attrs` are objects, comments use `c`).
    private func signatureElementNode(_ signature: JSONValue) -> JSONValue? {
        guard case .object(let root) = signature,
              case .array(let pages) = root["pages"],
              case .object(let page) = pages.first,
              case .array(let layers) = page["layers"],
              case .object(let layer) = layers.first,
              case .array(let elements) = layer["elements"],
              case .object(let unknown) = elements.last,
              case .object(let node) = unknown["node"] else { return nil }
        return .object(node)
    }
}
