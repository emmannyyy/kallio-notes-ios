import XCTest
@testable import XoppCore

final class XoppCoreTests: XCTestCase {
    func testModuleLoads() throws {
        XCTAssertEqual(XoppCoreInfo.module, "XoppCore")
        let fixture = try XCTUnwrap(
            Bundle.module.url(
                forResource: "doc",
                withExtension: "xopp",
                subdirectory: "Fixtures/public/strokes"
            )
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.path))
    }
}
