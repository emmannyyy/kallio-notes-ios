import XCTest

/// TLS-02: Study Tape (web Round 10) — opaque strips on a "Tape" layer, tap to peek / hide,
/// hold or Remove mode to delete (one undo step), saved as plain strokes.
final class TapeTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func counts(_ debug: XCUIElement) -> [Int] {
        QAHelpers.json(debug.label)["tapeCounts"] as? [Int] ?? []
    }

    func testTLS02_TapeHidesPeeksAndRemoves() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwFingerDraws", "-xwStabilizer", "off"])
        let scroll = app.scrollViews["document-scroll"]
        // Ink to hide.
        QAHelpers.dragCanvas(app)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0) == [1] }, debug.label)

        app.buttons["more-tools"].tap()
        let tape = app.buttons["tool-tape"]
        XCTAssertTrue(tape.waitForExistence(timeout: 3))
        XCTAssertEqual(tape.label, "Tape")
        tape.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["tool"] as? String == "tape" }, debug.label)
        XCTAssertEqual(app.buttons["more-tools"].value as? String, "selected")

        // A strip over the ink: on its own "Tape" layer, 16 pt, the tape blue, no pressure.
        QAHelpers.dragCanvas(app)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            self.counts(debug) == [1] && (report["tapeLayers"] as? [Int]) == [1] && QAHelpers.strokes(report) == [2]
        }, debug.label)
        let last = QAHelpers.strokeFacts(QAHelpers.json(debug.label)).last ?? [:]
        XCTAssertEqual(last["color"] as? String, "#8fa6d6", debug.label)
        XCTAssertEqual(last["width"] as? String, "16", debug.label)
        XCTAssertTrue((QAHelpers.json(debug.label)["lastStrokeXML"] as? String ?? "").contains("width=\"16\""), debug.label)

        // A tap peeks under the strip; a second tap hides it again. Neither is an edit.
        let undoDepth = QAHelpers.intValue(QAHelpers.json(debug.label), "undoDepth")
        let mid = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.58))
        mid.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "tapeRevealed") == 1 }, debug.label)
        mid.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "tapeRevealed") == 0 }, debug.label)
        XCTAssertEqual(QAHelpers.intValue(QAHelpers.json(debug.label), "undoDepth"), undoDepth, debug.label)
        XCTAssertEqual(QAHelpers.strokes(QAHelpers.json(debug.label)), [2], debug.label)

        // A finger tap in another tool peeks too (finger draws off).
        app.buttons["tool-pen"].tap()
        QAHelpers.setFingerDraws(app, debug: debug, on: false)
        mid.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "tapeRevealed") == 1 }, debug.label)
        mid.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "tapeRevealed") == 0 }, debug.label)
        QAHelpers.setFingerDraws(app, debug: debug, on: true)

        // Holding still on a strip with the tape tool removes it; one undo brings it back.
        app.buttons["more-tools"].tap()
        app.buttons["tool-tape"].tap()
        mid.press(forDuration: 1.0)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { _ in self.counts(debug) == [0] }, debug.label)
        XCTAssertEqual(QAHelpers.strokes(QAHelpers.json(debug.label)), [1], debug.label)
        app.buttons.matching(identifier: "undo").element(boundBy: 0).tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { _ in self.counts(debug) == [1] }, debug.label)

        // Remove mode: a drag across deletes strips only (the ink under it stays).
        app.buttons["more-tools"].tap()
        let remove = app.buttons["tape-remove"]
        XCTAssertTrue(remove.waitForExistence(timeout: 3))
        XCTAssertEqual(remove.label, "Remove tape")
        remove.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["tapeErase"] as? Bool == true }, debug.label)
        app.buttons["more-tools"].tap()
        scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.45))
            .press(forDuration: 0.05, thenDragTo: scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.72)))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            self.counts(debug) == [0] && QAHelpers.strokes(report) == [1]
        }, debug.label)
        app.buttons.matching(identifier: "undo").element(boundBy: 0).tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { _ in self.counts(debug) == [1] }, debug.label)
    }
}
