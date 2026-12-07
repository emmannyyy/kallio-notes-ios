import XCTest
@testable import XoppFind

final class FindQueryTests: XCTestCase {
    func testNormalizeLowercasesAndCollapsesSpace() {
        XCTAssertEqual(FindQuery.normalize("  Price \n  ELASTICITY\t"), "price elasticity")
        XCTAssertEqual(FindQuery.normalize("   "), "")
    }
}
