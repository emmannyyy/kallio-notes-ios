import XCTest
@testable import XoppRender

final class XoppRenderTests: XCTestCase {
    func testModuleLoads() {
        XCTAssertEqual(XoppRenderInfo.module, "XoppRender")
    }
}
