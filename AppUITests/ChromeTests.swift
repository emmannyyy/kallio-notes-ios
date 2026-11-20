import XCTest

/// Settings persistence and the first-run gesture sheet. Other UI tests do not pass `-xwShowTips`.
final class ChromeTests: XCTestCase {
    func testSettingsTogglePersists() {
        let app = launch(extra: ["-xwKeepPrefs", "1"])
        app.buttons["open-settings"].tap()
        let finger = app.switches["settings-finger-draws"]
        XCTAssertTrue(finger.waitForExistence(timeout: 10))
        if finger.value as? String == "1" {
            finger.tap()
        }
        finger.tap()
        let ball = app.buttons["Ball"]
        XCTAssertTrue(ball.waitForExistence(timeout: 5))
        ball.tap()
        app.buttons["settings-done"].tap()

        app.terminate()
        let again = launch(extra: ["-xwKeepPrefs", "1"])
        again.buttons["open-settings"].tap()
        let fingerAgain = again.switches["settings-finger-draws"]
        XCTAssertTrue(fingerAgain.waitForExistence(timeout: 10))
        XCTAssertEqual(fingerAgain.value as? String, "1")
        XCTAssertEqual(again.staticTexts["settings-pen-value"].label, "Ball")
        XCTAssertTrue(again.staticTexts["settings-version"].exists)
    }

    func testGestureTipsShowOnceThenFromSettings() {
        let first = XCUIApplication()
        first.launchArguments = base + ["-xwShowTips", "1", "-xwResetTips", "1"]
        first.launch()
        XCTAssertTrue(first.navigationBars["Gesture tips"].waitForExistence(timeout: 20))
        first.buttons["gesture-tips-dismiss"].tap()
        XCTAssertTrue(first.buttons["new-blank"].waitForExistence(timeout: 10))
        first.terminate()

        let second = XCUIApplication()
        second.launchArguments = base + ["-xwShowTips", "1"]
        second.launch()
        XCTAssertTrue(second.buttons["new-blank"].waitForExistence(timeout: 20))
        XCTAssertFalse(second.navigationBars["Gesture tips"].exists)
        XCTAssertEqual(second.staticTexts["library-empty"].label, "Nothing here yet.")
        second.buttons["open-settings"].tap()
        second.buttons["settings-gesture-tips"].tap()
        XCTAssertTrue(second.navigationBars["Gesture tips"].waitForExistence(timeout: 10))
    }

    private var base: [String] {
        ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1"]
    }

    private func launch(extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = base + extra
        app.launch()
        XCTAssertTrue(app.buttons["open-settings"].waitForExistence(timeout: 20))
        return app
    }
}
