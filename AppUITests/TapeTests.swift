import XCTest

/// TLS-02: the Study Tape tool is removed on iPad. Strips already in a notebook still show, a finger
/// tap peeks under one, and the Select and Eraser tools remove them.
/// `-xwTapeFixture`: an ink line under a strip at page y 200, and a bare strip at y 300.
final class TapeTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch() -> (XCUIApplication, XCUIElement) {
        QAHelpers.launchCanvas(blank: false, extra: ["-xwTapeFixture", "1", "-xwFingerDraws"])
    }

    private func counts(_ report: [String: Any]) -> [Int] {
        report["tapeCounts"] as? [Int] ?? []
    }

    func testTLS02_NoTapeToolAndATapPeeks() {
        let (app, debug) = launch()
        app.buttons["more-tools"].tap()
        XCTAssertTrue(app.buttons["tool-laser"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["tool-tape"].exists)
        app.buttons["more-tools"].tap()

        XCTAssertEqual(counts(QAHelpers.json(debug.label)), [2], debug.label)
        QAHelpers.setFingerDraws(app, debug: debug, on: false)
        QAHelpers.tapPage(app, debug, x: 330, y: 300)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "tapeRevealed") == 1 }, debug.label)
        // Choosing Select puts the strip back.
        app.buttons["tool-select"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "tapeRevealed") == 0 }, debug.label)
    }

    func testTLS02_SelectToolSelectsAndDeletesAStrip() {
        let (app, debug) = launch()
        app.buttons["tool-select"].tap()
        // The strip over the ink: the tap picks the strip, and Delete leaves the ink.
        QAHelpers.tapPage(app, debug, x: 260, y: 200)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "selected") == 1 }, debug.label)
        app.buttons["selection-delete"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            self.counts(report) == [1] && QAHelpers.strokes(report) == [2]
        }, debug.label)
        app.buttons.matching(identifier: "undo").element(boundBy: 0).tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { self.counts($0) == [2] }, debug.label)

        QAHelpers.tapPage(app, debug, x: 260, y: 300)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "selected") == 1 }, debug.label)
        app.buttons["selection-delete"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { self.counts($0) == [1] }, debug.label)
    }

    func testTLS02_EraserRemovesAStripAndKeepsTheInkUnderIt() {
        let (app, debug) = launch()
        app.buttons["tool-eraser"].tap()
        QAHelpers.tapPage(app, debug, x: 260, y: 200)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            self.counts(report) == [1] && QAHelpers.strokes(report) == [2]
        }, debug.label)
    }
}
