import Foundation
import XCTest
@testable import XoppCore

final class M2aReviewTests: XCTestCase {
    func testSourceRangeIsNotCachedAndDecodesInPlace() throws {
        let parsed = try parseXml("<image>QQ\n==</image>")
        let text = try XCTUnwrap(textNode(parsed.root))
        XCTAssertTrue(text.holdsSourceRange)
        let payload = PayloadRef(text)
        let decoded = try XCTUnwrap(payload.decodedData())
        XCTAssertEqual(decoded, Data("A".utf8))
        XCTAssertTrue(text.holdsSourceRange)
        XCTAssertEqual(payload.text, "QQ\n==")
        XCTAssertTrue(text.holdsSourceRange)
        _ = serializeXml(parsed)
        XCTAssertTrue(text.holdsSourceRange)
    }

    func testWriterMemcpysCleanRangesAndReescapesTheRest() throws {
        let clean = try parseXml("<t>AAAA</t>")
        let cleanText = try XCTUnwrap(textNode(clean.root))
        XCTAssertFalse(cleanText.needsEscape)
        XCTAssertEqual(
            String(decoding: serializeXml(clean), as: UTF8.self),
            "<?xml version=\"1.0\" standalone=\"no\"?>\n<t>AAAA</t>\n"
        )

        let escaped = try parseXml("<t>a &amp; b &gt;</t>")
        let escapedText = try XCTUnwrap(textNode(escaped.root))
        XCTAssertTrue(escapedText.needsEscape)
        XCTAssertTrue(escapedText.holdsSourceRange)
        XCTAssertEqual(escapedText.text, "a & b >")
        XCTAssertTrue(escapedText.holdsSourceRange)
        XCTAssertEqual(
            String(decoding: serializeXml(escaped), as: UTF8.self),
            "<?xml version=\"1.0\" standalone=\"no\"?>\n<t>a &amp; b &gt;</t>\n"
        )
        XCTAssertTrue(escapedText.holdsSourceRange)
    }

    func testBadCharacterReferencesStayLiteral() throws {
        let parsed = try parseXml("<t>&#x41; &#X41; &#xD800; &#x110000; &#x４１; &#9999999999;</t>")
        let text = try XCTUnwrap(textNode(parsed.root))
        XCTAssertEqual(text.text, "A &#X41; &#xD800; &#x110000; &#x４１; &#9999999999;")
        let saved = String(decoding: serializeXml(parsed), as: UTF8.self)
        XCTAssertTrue(saved.contains("A "))
        XCTAssertTrue(saved.contains("&amp;#X41;"))
        XCTAssertTrue(saved.contains("&amp;#xD800;"))
        XCTAssertFalse(saved.contains("Invalid character"))
    }

    func testAttributeEntitiesAndSingleQuotes() throws {
        let parsed = try parseXml("<t n='a&#x41;&apos;&#10;'>ok</t>")
        XCTAssertEqual(parsed.root.value(forAttribute: "n"), "aA'\n")
    }

    func testXmlDepthLimit() throws {
        XCTAssertNoThrow(try parseXml("<r>\(nestedTags(199))</r>"))
        XCTAssertThrowsError(try parseXml("<r>\(nestedTags(200))</r>")) { error in
            XCTAssertEqual(error as? XoppFormatError, XoppFormatError("XML nesting is too deep"))
        }

        var shallow = XmlElement(name: "a", children: [.text(XmlText("z"))])
        for _ in 0..<199 {
            shallow = XmlElement(name: "a", children: [.element(shallow)])
        }
        XCTAssertEqual(try textContent(shallow), "z")

        var deep = XmlElement(name: "a")
        for _ in 0..<200 {
            deep = XmlElement(name: "a", children: [.element(deep)])
        }
        XCTAssertThrowsError(try textContent(deep)) { error in
            XCTAssertEqual(error as? XoppFormatError, XoppFormatError("XML nesting is too deep"))
        }
    }

    func testGzipTruncationTrailerAndTrailingGarbage() throws {
        let xml = Data("<xournal fileversion=\"4\"/>".utf8)
        let full = try encodeXopp(xml)
        XCTAssertGreaterThanOrEqual(full.count, 18)
        XCTAssertEqual(try decodeXopp(full), xml)

        XCTAssertThrowsError(try decodeXopp(Data(full.prefix(12)))) { error in
            XCTAssertTrue(String(describing: error).contains("Bad gzip"), String(describing: error))
        }
        XCTAssertThrowsError(try decodeXopp(Data(full.dropLast(4)))) { error in
            XCTAssertTrue(String(describing: error).contains("Bad gzip"), String(describing: error))
        }
        var garbage = full
        garbage.append(0x00)
        XCTAssertThrowsError(try decodeXopp(garbage)) { error in
            XCTAssertEqual(error as? XoppFormatError, XoppFormatError("Bad gzip: trailing garbage"))
        }
    }

    func testNotAXournalFile() throws {
        let samples = ["", "   \n", "%PDF-1.4", "PK\u{3}\u{4}", "hello"]
        for sample in samples {
            XCTAssertThrowsError(try readXopp(Data(sample.utf8))) { error in
                XCTAssertEqual(error as? XoppFormatError, XoppFormatError("not a Xournal++ file"), sample)
            }
        }
        let bom = Data([0xEF, 0xBB, 0xBF]) + Data(" <xournal fileversion=\"4\"/>".utf8)
        let document = try readXopp(bom)
        XCTAssertEqual(document.fileversion, 4)
    }

    func testSyntheticEdgeFile() throws {
        let xml = """
        <?xml version="1.0" standalone="no"?>\r
        <xournal fileversion="4" creator='xournalpp 1.2'>\r
        <title>Caf\u{00e9}</title>\r
        <preview>QQ==</preview>\r
        <page width='100' height='200'>\r
        <background type='solid' color='white' style='plain'/>\r
        <layer>\r
        <stroke tool="pen" color="#000000ff" width="1.5" pressures="0.4 0.5">0 0 10 0 20 0 30 0</stroke>\r
        <text font="Sans" size="12" x="1" y="2">a&gt;b &#x41;</text>\r
        <foo>keep</foo>\r
        </layer>\r
        </page>\r
        </xournal>\r

        """
        let document = try readXopp(Data(xml.utf8))
        XCTAssertEqual(document.title, "Café")
        XCTAssertEqual(document.creator, "xournalpp 1.2")
        XCTAssertTrue(document.xml.root.children.contains { $0.element?.name == "preview" })
        let stroke = try XCTUnwrap(document.pages[0].layers[0].elements[0].stroke)
        XCTAssertEqual(stroke.width, 1.5)
        XCTAssertEqual(stroke.points.count, 3)
        XCTAssertEqual(stroke.points.map(\.z), [0.4, 0.5, -1])
        XCTAssertEqual(stroke.points.map(\.x), [0, 10, 20])
        guard case .text(let box) = document.pages[0].layers[0].elements[1] else {
            return XCTFail("expected text")
        }
        XCTAssertEqual(box.text, "a>b A")
        guard case .unknown(let name, let node) = document.pages[0].layers[0].elements[2] else {
            return XCTFail("expected the unknown element")
        }
        XCTAssertEqual(name, "foo")
        XCTAssertEqual(try textContent(node), "keep")
        guard case .solid(let color, let style, _) = document.pages[0].background else {
            return XCTFail("expected a solid background")
        }
        XCTAssertEqual(style, "plain")
        XCTAssertEqual(color, white)
    }

    func testRebuiltImageDoesNotReadASourceRange() throws {
        let parsed = try parseXml("<image left=\"0\" top=\"0\" right=\"1\" bottom=\"1\">QQ==</image>")
        let original = try XCTUnwrap(textNode(parsed.root))
        let box = ImageBox(
            kind: .image,
            matrix: nil,
            legacy: LegacyFrame(left: 0, top: 0, right: 1, bottom: 1),
            payload: PayloadRef(textNodes: [original, original])
        )
        let node = imageToNode(box)
        let saved = String(decoding: serializeElement(node), as: UTF8.self)
        XCTAssertTrue(saved.contains("QQ==QQ=="))
        XCTAssertTrue(original.holdsSourceRange)
    }

    private func nestedTags(_ count: Int) -> String {
        String(repeating: "<a>", count: count) + String(repeating: "</a>", count: count)
    }

    private func textNode(_ element: XmlElement) -> XmlText? {
        for child in element.children {
            if case .text(let text) = child { return text }
        }
        return nil
    }
}
