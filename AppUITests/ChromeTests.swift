import XCTest

/// Settings persistence and the first-run gesture sheet. Other UI tests do not pass `-xwShowTips`.
final class ChromeTests: XCTestCase {
    func testSettingsTogglePersists() {
        let app = launch(extra: ["-xwKeepPrefs", "1"])
        app.buttons["open-settings"].tap()
        let finger = app.switches["settings-finger-draws"]
        XCTAssertTrue(finger.waitForExistence(timeout: 10))
        if finger.value as? String == "1" {
            flip(finger)
            XCTAssertTrue(waitForValue(finger, "0"))
        }
        flip(finger)
        XCTAssertTrue(waitForValue(finger, "1"), "Finger draws did not turn on")
        // Ball is the default (PEN-03), so persist the other choice.
        let fountain = app.buttons["Fountain pen"]
        XCTAssertTrue(fountain.waitForExistence(timeout: 5))
        fountain.tap()
        app.buttons["settings-done"].tap()

        app.terminate()
        let again = launch(extra: ["-xwKeepPrefs", "1"])
        again.buttons["open-settings"].tap()
        let fingerAgain = again.switches["settings-finger-draws"]
        XCTAssertTrue(fingerAgain.waitForExistence(timeout: 10))
        XCTAssertEqual(fingerAgain.value as? String, "1")
        let fountainAgain = again.buttons["Fountain pen"]
        XCTAssertTrue(fountainAgain.waitForExistence(timeout: 5) && fountainAgain.isSelected, "Pen type Fountain should persist")
        again.buttons["Ball pen"].tap()
        let version = again.descendants(matching: .any).matching(identifier: "settings-version").firstMatch
        XCTAssertTrue(reveal(version, in: again))
    }

    func testGestureTipsShowOnceThenFromSettings() {
        let first = XCUIApplication()
        first.launchArguments = base + ["-xwShowTips", "1", "-xwResetTips", "1"]
        first.launch()
        XCTAssertTrue(first.navigationBars["Gesture tips"].waitForExistence(timeout: 20))
        first.buttons["gesture-tips-dismiss"].tap()
        XCTAssertTrue(first.buttons["new-notebook"].waitForExistence(timeout: 10))
        first.terminate()

        let second = XCUIApplication()
        second.launchArguments = base + ["-xwShowTips", "1"]
        second.launch()
        XCTAssertTrue(second.buttons["new-notebook"].waitForExistence(timeout: 20))
        XCTAssertFalse(second.navigationBars["Gesture tips"].exists)
        XCTAssertEqual(second.staticTexts["library-empty"].label, "Nothing here yet.")
        second.buttons["open-settings"].tap()
        let tips = second.buttons["settings-gesture-tips"]
        XCTAssertTrue(reveal(tips, in: second))
        tips.tap()
        XCTAssertTrue(second.navigationBars["Gesture tips"].waitForExistence(timeout: 10))
    }

    /// A tap on a SwiftUI Toggle row lands on its label, which does not flip it. Tap the knob.
    private func flip(_ toggle: XCUIElement) {
        let knob = toggle.switches.firstMatch
        if knob.exists {
            knob.tap()
        } else {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        }
    }

    private func waitForValue(_ element: XCUIElement, _ value: String) -> Bool {
        let predicate = NSPredicate(format: "value == %@", value)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: 5) == .completed
    }

    /// The Settings form is a lazy list: rows below the fold are not in the tree until scrolled to.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        let form = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        for _ in 0..<6 {
            if element.waitForExistence(timeout: 1) && element.isHittable { return true }
            form.swipeUp()
        }
        return element.exists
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
