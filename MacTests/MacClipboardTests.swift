import AppKit
import XCTest
import XoppCore
@testable import KallioMac

/// The private element type and PNG on a unique pasteboard, plus reads of external content.
final class MacClipboardTests: XCTestCase {
    private var board: NSPasteboard!
    private var clipboard: MacClipboard!

    override func setUp() {
        super.setUp()
        board = NSPasteboard.withUniqueName()
        clipboard = MacClipboard(pasteboard: board)
    }

    override func tearDown() {
        board.releaseGlobally()
        board = nil
        clipboard = nil
        super.tearDown()
    }

    private func stroke() -> Stroke {
        Stroke(
            tool: "pen",
            color: Rgba(r: 0x33, g: 0x33, b: 0xcc),
            width: 2,
            points: [
                StrokePoint(x: 50, y: 60, z: noPressure),
                StrokePoint(x: 90, y: 110, z: noPressure),
            ]
        )
    }

    func testStoreWritesElementsAndPNGThenParsesBack() throws {
        XCTAssertTrue(clipboard.pasteboardChanged)
        let original = stroke()
        clipboard.store([.stroke(original)])
        XCTAssertFalse(clipboard.pasteboardChanged)
        XCTAssertNotNil(board.data(forType: MacClipboard.elementType))
        XCTAssertNotNil(board.data(forType: .png))

        let parsed = try XCTUnwrap(clipboard.pasteboardElements())
        XCTAssertEqual(parsed.count, 1)
        let roundTripped = try XCTUnwrap(parsed.first?.stroke)
        XCTAssertEqual(roundTripped, original)
        XCTAssertEqual(roundTripped.points.count, 2)
        XCTAssertEqual(roundTripped.width, 2)
    }

    func testExternalImageIsDecodedUprightAndCapped() throws {
        let representation = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 3000, pixelsHigh: 120,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let png = try XCTUnwrap(representation.representation(using: .png, properties: [:]))
        XCTAssertTrue(board.setData(png, forType: .png))

        let image = try XCTUnwrap(clipboard.externalImageData())
        XCTAssertEqual(max(image.width, image.height), 2400)
        XCTAssertLessThanOrEqual(image.width, 2400)
        XCTAssertLessThanOrEqual(image.height, 2400)
        XCTAssertFalse(image.data.isEmpty)
        XCTAssertTrue(clipboard.hasExternalPasteContent)
    }

    func testExternalTextIsReadBack() throws {
        XCTAssertTrue(board.setString("hello from another app", forType: .string))
        XCTAssertEqual(clipboard.externalText(), "hello from another app")
        XCTAssertTrue(clipboard.hasExternalPasteContent)
    }

    func testEmptyTextIsNotPasteable() {
        XCTAssertTrue(board.setString("  \n ", forType: .string))
        XCTAssertNil(clipboard.externalText())
    }
}
