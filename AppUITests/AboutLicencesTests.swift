import XCTest

/// Settings → Licences and source code: the GPL notice and the source link are reachable.
final class AboutLicencesTests: XCTestCase {
    func testSourceCodeRowIsReachableFromSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1"]
        app.launch()
        XCTAssertTrue(app.buttons["open-settings"].waitForExistence(timeout: 20))
        app.buttons["open-settings"].tap()

        // The Settings form is lazy: the About rows exist only once scrolled to.
        let row = app.buttons["about-licences"]
        for _ in 0..<6 where !(row.waitForExistence(timeout: 1) && row.isHittable) {
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(row.exists)
        row.tap()

        let source = app.descendants(matching: .any).matching(identifier: "about-source-code").firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["about-warranty"].exists)
    }
}
