import XCTest
@testable import XoppLatex

final class XoppLatexTests: XCTestCase {
    func testModuleLoads() {
        XCTAssertEqual(XoppLatexInfo.module, "XoppLatex")
    }
}
