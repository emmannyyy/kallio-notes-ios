import XCTest
@testable import XoppSync

final class XoppSyncTests: XCTestCase {
    func testModuleLoads() {
        XCTAssertEqual(XoppSyncInfo.module, "XoppSync")
    }
}
