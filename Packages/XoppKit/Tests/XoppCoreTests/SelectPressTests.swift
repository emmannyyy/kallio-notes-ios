import XCTest
@testable import XoppCore

/// PDF-11 / PDF-12: the Select tool's tap, hold and drag over ink, PDF text and links.
final class SelectPressTests: XCTestCase {
    func testTravelDecidesDragBeforeTime() {
        XCTAssertEqual(SelectPress.kind(travel: 0, seconds: 0), .tap)
        XCTAssertEqual(SelectPress.kind(travel: 7.9, seconds: 0.44), .tap)
        XCTAssertEqual(SelectPress.kind(travel: 0, seconds: 0.45), .hold)
        XCTAssertEqual(SelectPress.kind(travel: 7.9, seconds: 2), .hold)
        XCTAssertEqual(SelectPress.kind(travel: 8, seconds: 0), .drag)
        XCTAssertEqual(SelectPress.kind(travel: 40, seconds: 2), .drag)
    }

    func testADragNeverSelectsTextOrOpensALink() {
        let everything = SelectPress.Hits(selection: true, ink: true, text: true, link: true)
        XCTAssertEqual(SelectPress.action(.drag, everything), .ink)
        XCTAssertEqual(SelectPress.action(.drag, .init(text: true, link: true)), .ink)
    }

    func testHoldingOnPdfTextSelectsIt() {
        XCTAssertEqual(SelectPress.action(.hold, .init(text: true)), .selectText)
        // Ink written over the text does not stop it.
        XCTAssertEqual(SelectPress.action(.hold, .init(ink: true, text: true)), .selectText)
        XCTAssertEqual(SelectPress.action(.hold, .init(text: true, link: true)), .selectText)
    }

    func testHoldingElsewhereStaysAnInkGesture() {
        XCTAssertEqual(SelectPress.action(.hold, .init(selection: true, ink: true, text: true)), .ink)
        XCTAssertEqual(SelectPress.action(.hold, .init(ink: true)), .ink)
        XCTAssertEqual(SelectPress.action(.hold, .init(link: true)), .ink)
        XCTAssertEqual(SelectPress.action(.hold, .init()), .ink)
    }

    func testOnlyWebAndMailLinksLeaveTheApp() throws {
        for allowed in ["https://example.com", "HTTP://example.com", "mailto:a@example.com"] {
            XCTAssertTrue(SelectPress.mayOpenOutside(try XCTUnwrap(URL(string: allowed))), allowed)
        }
        for refused in ["xournal://open", "file:///etc/hosts", "tel:123", "javascript:alert(1)", "example.com"] {
            XCTAssertFalse(SelectPress.mayOpenOutside(try XCTUnwrap(URL(string: refused))), refused)
        }
    }

    func testATapOpensALinkOnlyWhenNoInkIsThere() {
        XCTAssertEqual(SelectPress.action(.tap, .init(link: true)), .openLink)
        XCTAssertEqual(SelectPress.action(.tap, .init(text: true, link: true)), .openLink)
        XCTAssertEqual(SelectPress.action(.tap, .init(ink: true, link: true)), .ink)
        XCTAssertEqual(SelectPress.action(.tap, .init(selection: true, link: true)), .ink)
        XCTAssertEqual(SelectPress.action(.tap, .init(text: true)), .ink)
        XCTAssertEqual(SelectPress.action(.tap, .init()), .ink)
    }
}
