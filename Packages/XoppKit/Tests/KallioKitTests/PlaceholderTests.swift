import XCTest
@testable import KallioKit

final class PlaceholderTests: XCTestCase {
    func testFormatVersion() {
        XCTAssertEqual(KallioKit.formatVersion.major, 1)
        XCTAssertEqual(KallioKit.formatVersion.minor, 0)
    }
}
