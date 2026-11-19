import XCTest

final class SmokeTests: XCTestCase {
    func testLaunchesAndShowsLabel() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Xournal"].waitForExistence(timeout: 20))
    }
}
