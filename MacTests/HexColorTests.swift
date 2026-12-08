import XCTest
import XoppCore
@testable import KallioMac

final class HexColorTests: XCTestCase {
    func testSixDigitsWithAndWithoutHash() {
        XCTAssertEqual(HexColor.parse("2f62e6"), Rgba(r: 47, g: 98, b: 230))
        XCTAssertEqual(HexColor.parse("#2F62E6"), Rgba(r: 47, g: 98, b: 230))
    }

    func testSurroundingWhitespaceIsIgnored() {
        XCTAssertEqual(HexColor.parse(" #2f62e6 "), Rgba(r: 47, g: 98, b: 230))
    }

    func testWrongLengthIsRejected() {
        XCTAssertNil(HexColor.parse("#2f62e"))
        XCTAssertNil(HexColor.parse("#2f62e6ff"))
    }

    func testNonHexCharactersAreRejected() {
        XCTAssertNil(HexColor.parse("zzzzzz"))
    }

    func testEmptyIsRejected() {
        XCTAssertNil(HexColor.parse(""))
    }

    func testFormatIsUpperCaseWithHash() {
        XCTAssertEqual(HexColor.format(Rgba(r: 47, g: 98, b: 230)), "#2F62E6")
        XCTAssertEqual(HexColor.format(Rgba(r: 0, g: 0, b: 0)), "#000000")
    }
}
