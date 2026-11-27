import Foundation
import XCTest
@testable import XoppCore

/// A whiteboard written by xournal-web's own code (PR #34, `scripts/goldens/whiteboard.mts`)
/// opens here as a whiteboard and is written back byte for byte.
final class WhiteboardCrossAppTests: XCTestCase {
    private func golden(_ name: String, _ ext: String) throws -> Data {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures/goldens/whiteboard"),
            "\(name).\(ext)"
        )
        return try Data(contentsOf: url)
    }

    func testWebWhiteboardOpensAsAWhiteboard() throws {
        let doc = try read(data: golden("web-board", "xopp"))
        XCTAssertTrue(doc.isWhiteboard)
        XCTAssertEqual(doc.creator, "xournal-web")
        XCTAssertEqual(doc.pages.count, 1)
        XCTAssertEqual(doc.pages[0].width, 6923)
        XCTAssertEqual(doc.pages[0].height, 5723)
        XCTAssertEqual(doc.pages[0].layers.map(\.name), [Whiteboard.layerName])
        let elements = doc.pages[0].layers[0].elements
        XCTAssertEqual(elements.filter { $0.stroke != nil }.count, 3)
        let texts = elements.compactMap { element -> TextBox? in
            if case .text(let box) = element { return box }
            return nil
        }
        XCTAssertEqual(texts.count, 1)
        XCTAssertEqual(texts.first?.text, "Revision plan")
        XCTAssertEqual(texts.first?.font, "Sans")
        XCTAssertEqual(texts.first?.size, 24)
        // iOS computes the same saved size from the same ink.
        let saved = Whiteboard.savedSize(doc.pages[0], measure: estimateTextBox)
        XCTAssertEqual(saved.width, 6923)
        XCTAssertEqual(saved.height, 5723)
    }

    func testWebWhiteboardRoundTripsByteIdentically() throws {
        let xml = try golden("web-board", "xml")
        let doc = try read(data: golden("web-board", "xopp"))
        XCTAssertEqual(doc.saver.xml(doc), xml)
        // Panning grows the open page; the file still gets the content size.
        doc.pages[0].growOpenSize(width: 20_000, height: 15_000)
        XCTAssertEqual(doc.saver.xml(doc), xml)
        // Through the gzip writer and back.
        let again = try read(data: doc.saver.write(doc))
        XCTAssertTrue(again.isWhiteboard)
        XCTAssertEqual(again.saver.xml(again), xml)
    }
}
