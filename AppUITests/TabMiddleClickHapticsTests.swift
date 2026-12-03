import XCTest

/// TAB-12: a middle click on a tab closes it (iPad with a mouse), by the same path as the × (#84).
/// XCUITest cannot press a middle button, so `-xwMiddleClickAsDoubleTap` makes the tab's real middle-click
/// recognizer answer a double tap in this run; the close path it drives is the production one.
final class TabMiddleClickTests: XCTestCase {
    func testTAB12_MiddleClickClosesTabAndSavesItsEdits() {
        let app = XCUIApplication()
        // A one-minute autosave keeps the stroke unsaved until the close saves it.
        app.launchArguments = [
            "-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1", "-xwAutosaveMs", "60000",
            "-xwMiddleClickAsDoubleTap", "1",
        ]
        app.launch()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        app.buttons["new-notebook"].tap()
        XCTAssertTrue(app.buttons["Blank notebook"].waitForExistence(timeout: 5))
        app.buttons["Blank notebook"].tap()
        XCTAssertTrue(app.buttons["create-blank-notebook"].waitForExistence(timeout: 5))
        app.buttons["create-blank-notebook"].tap()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.settledReady($0) }, debug.label)
        QAHelpers.enableFingerDraws(app, debug: debug)
        QAHelpers.dragCanvas(app, from: CGVector(dx: 0.28, dy: 0.40), to: CGVector(dx: 0.64, dy: 0.44))
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            QAHelpers.strokes($0) == [1] && ($0["dirty"] as? Bool) == true
        }, debug.label)
        let id = QAHelpers.json(debug.label)["notebookId"] as? String ?? ""
        XCTAssertFalse(id.isEmpty)

        // A single click only selects the tab.
        let tab = app.buttons["tab-\(id)"]
        XCTAssertTrue(tab.waitForExistence(timeout: 5))
        // Tap the title by coordinate: the tab's leading edge can sit under the iPadOS 26 window controls.
        let title = tab.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        title.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        XCTAssertTrue(tab.exists, "A primary click must not close the tab")

        // The "middle click".
        title.doubleTap()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 15), "TAB-12: the last tab closed to the Library")
        XCTAssertFalse(app.buttons["tab-\(id)"].exists)

        // The close saved the stroke, as the × does.
        app.terminate()
        let again = XCUIApplication()
        again.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1"]
        again.launch()
        let card = again.buttons["Open Untitled"]
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        card.tap()
        let reopened = again.staticTexts["xw-debug"]
        XCTAssertTrue(reopened.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(reopened) {
            ($0["notebookId"] as? String) == id && QAHelpers.strokes($0) == [1] && ($0["dirty"] as? Bool) == false
        }, reopened.label)
    }
}

/// GES-11: haptic feedback on hold-to-snap, multi-finger undo / redo and the page-sidebar reorder drop (#85).
/// The simulator cannot feel them: these count the events at the one helper that plays them.
/// The real feel is a device check (Apple Pencil Pro).
final class HapticsTests: XCTestCase {
    func testGES11_HoldToSnapFiresOnceAndAShortRestDoesNot() {
        var (app, debug) = launchReplay("hold-circle")
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { QAHelpers.strokeFacts($0).count == 1 }, debug.label)
        XCTAssertEqual(haptic(debug, "snap"), 1, debug.label)
        XCTAssertEqual(haptic(debug, "undo") + haptic(debug, "redo") + haptic(debug, "pageReorder"), 0, debug.label)
        app.terminate()

        (app, debug) = launchReplay("hold-circle-short")
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { QAHelpers.strokeFacts($0).count == 1 }, debug.label)
        XCTAssertEqual(haptic(debug, "snap"), 0, "No snap, no feedback: \(debug.label)")
    }

    func testGES11_TwoFingerUndoAndThreeFingerRedoFire() {
        var (app, debug) = launchReplay("touch-undo")
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { QAHelpers.strokes($0) == [0] }, debug.label)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { self.haptic($0, "undo") == 1 }, debug.label)
        XCTAssertEqual(haptic(debug, "redo"), 0, debug.label)
        app.terminate()

        (app, debug) = launchReplay("touch-redo")
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { QAHelpers.strokes($0) == [1] }, debug.label)
        // The replay's undo is a toolbar-style call: only the three-finger redo plays.
        XCTAssertTrue(QAHelpers.waitUntil(debug) { self.haptic($0, "redo") == 1 }, debug.label)
        XCTAssertEqual(haptic(debug, "undo"), 0, debug.label)
    }

    func testGES11_PageSidebarReorderDropFires() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwMarkedPages", "1"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["writtenMarks"] as? String) == "1,2,3" }, debug.label)
        XCTAssertEqual(haptic(debug, "pageReorder"), 0)
        app.buttons["toolbar-pages"].tap()
        let third = app.descendants(matching: .any)["page-thumb-3"]
        let first = app.descendants(matching: .any)["page-thumb-1"]
        XCTAssertTrue(third.waitForExistence(timeout: 5))
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        third.press(forDuration: 0.7, thenDragTo: first)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 8) { ($0["writtenMarks"] as? String) == "3,1,2" }, debug.label)
        XCTAssertEqual(haptic(debug, "pageReorder"), 1, debug.label)
        // Undo from the toolbar is not a multi-finger gesture: no feedback.
        app.buttons["undo"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["writtenMarks"] as? String) == "1,2,3" }, debug.label)
        XCTAssertEqual(haptic(debug, "undo"), 0, debug.label)
    }

    private func launchReplay(_ name: String) -> (XCUIApplication, XCUIElement) {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwReplay", name, "-xwStabilizer", "off"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 25))
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 30) { QAHelpers.settledReady($0) }, debug.label)
        XCTAssertTrue(app.buttons["run-replay"].waitForExistence(timeout: 5), debug.label)
        return (app, debug)
    }

    private func haptic(_ debug: XCUIElement, _ event: String) -> Int {
        haptic(QAHelpers.json(debug.label), event)
    }

    private func haptic(_ report: [String: Any], _ event: String) -> Int {
        ((report["haptics"] as? [String: Any])?[event] as? NSNumber)?.intValue ?? -1
    }
}
