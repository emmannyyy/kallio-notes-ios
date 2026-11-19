import XCTest

final class SmokeTests: XCTestCase {
    func testLaunchesAndShowsLabel() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["page-indicator"].waitForExistence(timeout: 20))
    }
}
