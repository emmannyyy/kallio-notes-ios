import XCTest

final class SmokeTests: XCTestCase {
    func testLaunchesAndShowsLabel() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1"]
        app.launch()
        let blank = app.buttons["new-blank"]
        XCTAssertTrue(blank.waitForExistence(timeout: 20))
        blank.tap()
        XCTAssertTrue(app.staticTexts["page-indicator"].waitForExistence(timeout: 20))
    }
}
