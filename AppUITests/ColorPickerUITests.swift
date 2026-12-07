import XCTest

/// CLR-01 / CLR-02 / CLR-04 / CLR-05: the custom colour picker and the recent colours.
final class ColorPickerUITests: XCTestCase {
    func testTypedHexColourFillsAFavouriteSlotAndIsSavedExactly() {
        let (app, debug) = QAHelpers.launchCanvas()
        openCustomFromSlot(app, 1)
        type(app, "#12ab9f")
        app.buttons["color-picker-done"].tap()
        XCTAssertTrue(app.otherElements["color-picker"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["penColor"] as? String == "#12ab9f" }, debug.label)

        QAHelpers.enableFingerDraws(app, debug: debug)
        QAHelpers.dragCanvas(app)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0) == [1] }, debug.label)
        let xml = QAHelpers.json(debug.label)["lastStrokeXML"] as? String ?? ""
        XCTAssertTrue(xml.contains("color=\"#12ab9fff\""), xml)

        // The slot keeps the colour and the palette offers it under "recent", also after a relaunch.
        app.terminate()
        app.launchArguments += ["-xwKeepPrefs", "1"]
        app.launch()
        revealSlot(app, 1)
        let slot = app.buttons["preset-color-1"]
        XCTAssertTrue(slot.label.contains("#12ab9f"), slot.label)
        slot.tap()
        if !app.buttons["color-custom"].waitForExistence(timeout: 1) { slot.tap() }
        XCTAssertTrue(app.buttons["color-recent-0"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["color-recent-0"].label, "Recent colour #12ab9f")
    }

    func testInvalidHexDisablesDoneAndCancelKeepsTheOldColour() {
        let (app, debug) = QAHelpers.launchCanvas()
        let before = QAHelpers.json(debug.label)["penColor"] as? String
        openCustomFromSlot(app, 0)
        let done = app.buttons["color-picker-done"]
        XCTAssertTrue(done.isEnabled)

        type(app, "#12zz")
        XCTAssertFalse(done.isEnabled)
        XCTAssertTrue(app.staticTexts["color-hex-message"].exists)
        type(app, "f0a")
        XCTAssertTrue(done.isEnabled)
        XCTAssertFalse(app.staticTexts["color-hex-message"].exists)

        app.buttons["color-picker-cancel"].tap()
        XCTAssertTrue(app.otherElements["color-picker"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(QAHelpers.json(debug.label)["penColor"] as? String, before)
    }

    func testEscapeCancelsAndReturnApplies() {
        let (app, debug) = QAHelpers.launchCanvas()
        let before = QAHelpers.json(debug.label)["penColor"] as? String
        openCustomFromSlot(app, 0)
        QAHelpers.pressSystemKey(app, .escape)
        XCTAssertTrue(app.otherElements["color-picker"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(QAHelpers.json(debug.label)["penColor"] as? String, before)

        openCustomFromSlot(app, 0)
        type(app, "7b2d8e\n")
        XCTAssertTrue(app.otherElements["color-picker"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["penColor"] as? String == "#7b2d8e" }, debug.label)
    }

    func testTheColourButtonInThePenOptionsOpensThePalette() {
        let (app, debug) = QAHelpers.launchCanvas()
        app.buttons["tool-pen"].tap()
        let button = app.buttons["colour-button"]
        if !button.waitForExistence(timeout: 1) { app.buttons["tool-pen"].tap() }
        button.tap()
        let red = app.buttons["Red"]
        XCTAssertTrue(red.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["color-custom"].exists)
        red.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["penColor"] as? String == "#ff0000" }, debug.label)
    }

    // MARK: Helpers

    private func revealSlot(_ app: XCUIApplication, _ index: Int) {
        let slot = app.buttons["preset-color-\(index)"]
        if slot.waitForExistence(timeout: 2), slot.isHittable { return }
        app.buttons["tool-pen"].tap()
        XCTAssertTrue(slot.waitForExistence(timeout: 3))
    }

    private func openCustomFromSlot(_ app: XCUIApplication, _ index: Int) {
        revealSlot(app, index)
        let slot = app.buttons["preset-color-\(index)"]
        slot.tap()
        let custom = app.buttons["color-custom"]
        if !custom.waitForExistence(timeout: 1) { slot.tap() }
        XCTAssertTrue(custom.waitForExistence(timeout: 3))
        custom.tap()
        XCTAssertTrue(app.textFields["color-hex"].waitForExistence(timeout: 5))
    }

    /// Replaces the code in the hex field.
    private func type(_ app: XCUIApplication, _ text: String) {
        let field = app.textFields["color-hex"]
        field.tap()
        let old = (field.value as? String) ?? ""
        // The field selects everything on focus; deleting covers the case where it did not.
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 1) + text)
    }
}
