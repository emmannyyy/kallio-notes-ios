import XCTest
@testable import XoppCore

final class XmlSerializerTests: XCTestCase {
    func testEscapesTextAndAttributesTheWayTheWebDoes() throws {
        let parsed = try parseXml("<t n=\"a&#10;b&#13;c\">a&amp;b</t>")
        let saved = String(decoding: serializeXml(parsed), as: UTF8.self)
        XCTAssertEqual(
            saved,
            "<?xml version=\"1.0\" standalone=\"no\"?>\n<t n=\"a&#10;b&#13;c\">a&amp;b</t>\n"
        )
    }

    func testGreaterThanInASourceRangeIsEscapedAndTheRangeStays() throws {
        let parsed = try parseXml("<t>a>b</t>")
        let text = try XCTUnwrap(textNode(parsed.root))
        XCTAssertTrue(text.holdsSourceRange)
        let saved = String(decoding: serializeXml(parsed), as: UTF8.self)
        XCTAssertEqual(saved, "<?xml version=\"1.0\" standalone=\"no\"?>\n<t>a&gt;b</t>\n")
        XCTAssertTrue(text.holdsSourceRange)
    }

    func testPlainTextIsCopiedWithoutDecoding() throws {
        let parsed = try parseXml("<t>AAAA</t>")
        let text = try XCTUnwrap(textNode(parsed.root))
        XCTAssertTrue(text.holdsSourceRange)
        _ = serializeXml(parsed)
        XCTAssertTrue(text.holdsSourceRange)
        XCTAssertEqual(text.sourceByteCount, 4)
    }

    func testKeepsCommentsAndRewritesAnEmptyElement() throws {
        let parsed = try parseXml("<?xml version=\"1.0\" standalone=\"no\"?><t><!--hi--><a></a></t>")
        let saved = String(decoding: serializeXml(parsed), as: UTF8.self)
        XCTAssertEqual(saved, "<?xml version=\"1.0\" standalone=\"no\"?>\n<t><!--hi--><a/></t>\n")
    }

    func testGzipRoundTripsTheXml() throws {
        let xml = Data("<?xml version=\"1.0\" standalone=\"no\"?>\n<xournal creator=\"xournal-ios\" fileversion=\"4\"/>\n".utf8)
        let gzipped = try encodeXopp(xml)
        XCTAssertEqual(Array(gzipped.prefix(3)), [0x1f, 0x8b, 0x08])
        XCTAssertEqual(try decodeXopp(gzipped), xml)
    }

    private func textNode(_ element: XmlElement) -> XmlText? {
        for child in element.children {
            if case .text(let text) = child { return text }
        }
        return nil
    }
}
