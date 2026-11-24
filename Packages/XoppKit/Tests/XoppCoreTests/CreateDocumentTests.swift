import XCTest
@testable import XoppCore

final class CreateDocumentTests: XCTestCase {
    func testBlankLinedDocumentMatchesBlankDocumentByteForByte() throws {
        let legacy = serializeXml(blankLinedDocument().xml)
        let modern = serializeXml(blankDocument(style: .lined, orientation: .portrait).xml)
        XCTAssertEqual(legacy, modern)
    }

    func testBlankDocumentSupportsEveryStyleAndOrientationAndRoundTrips() throws {
        for style in BlankPaperStyle.allCases {
            for orientation in PageOrientation.allCases {
                let doc = blankDocument(style: style, orientation: orientation)
                XCTAssertEqual(doc.pages.count, 1)
                let page = doc.pages[0]
                let expected = orientation.a4Size
                XCTAssertEqual(page.width, expected.width, accuracy: 1e-6)
                XCTAssertEqual(page.height, expected.height, accuracy: 1e-6)
                guard case .solid(let color, let bgStyle, _) = page.background else {
                    return XCTFail("expected solid background for \(style)")
                }
                XCTAssertEqual(color, white)
                XCTAssertEqual(bgStyle, style.rawValue)

                let bytes = try write(doc)
                let reopened = try read(data: bytes)
                XCTAssertEqual(reopened.pages.count, 1)
                XCTAssertEqual(reopened.pages[0].width, expected.width, accuracy: 1e-6)
                XCTAssertEqual(reopened.pages[0].height, expected.height, accuracy: 1e-6)
                guard case .solid(_, let roundTrippedStyle, _) = reopened.pages[0].background else {
                    return XCTFail("expected solid background after round-trip for \(style)")
                }
                XCTAssertEqual(roundTrippedStyle, style.rawValue)
                XCTAssertEqual(modelSignature(doc), modelSignature(reopened))
            }
        }
    }

    func testStoredBlankPaperDefaultsAndValidValues() {
        let fallback = storedBlankPaper(style: nil, orientation: nil)
        XCTAssertEqual(fallback.style, .lined)
        XCTAssertEqual(fallback.orientation, .portrait)

        let invalid = storedBlankPaper(style: "staves", orientation: "square")
        XCTAssertEqual(invalid.style, .lined)
        XCTAssertEqual(invalid.orientation, .portrait)

        let gridLandscape = storedBlankPaper(style: "graph", orientation: "landscape")
        XCTAssertEqual(gridLandscape.style, .graph)
        XCTAssertEqual(gridLandscape.orientation, .landscape)

        let dottedPortrait = storedBlankPaper(style: "dotted", orientation: "portrait")
        XCTAssertEqual(dottedPortrait.style, .dotted)
        XCTAssertEqual(dottedPortrait.orientation, .portrait)

        let encoded = encodeBlankPaper(style: .graph, orientation: .landscape)
        XCTAssertEqual(encoded, "graph:landscape")
        let parsed = storedBlankPaper(raw: encoded)
        XCTAssertEqual(parsed.style, .graph)
        XCTAssertEqual(parsed.orientation, .landscape)
        XCTAssertEqual(storedBlankPaper(raw: "bad-value").style, .lined)
        XCTAssertEqual(storedBlankPaper(raw: "bad-value").orientation, .portrait)
    }
}
