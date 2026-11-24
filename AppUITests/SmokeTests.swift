import XCTest

final class SmokeTests: XCTestCase {
    func testLaunchesAndShowsLabel() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1"]
        app.launch()
        let newMenu = app.buttons["new-notebook"]
        XCTAssertTrue(newMenu.waitForExistence(timeout: 20))
        newMenu.tap()
        let blank = app.buttons["Blank notebook"]
        XCTAssertTrue(blank.waitForExistence(timeout: 5))
        blank.tap()
        let create = app.buttons["create-blank-notebook"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
        XCTAssertTrue(app.staticTexts["page-indicator"].waitForExistence(timeout: 20))
    }
}
