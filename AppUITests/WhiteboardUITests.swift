import XCTest

/// emmannyyy/xournal-ios#14 (spec xournal-web#30): New → Whiteboard, draw near the start, pan
/// far right and down (the board grows, nothing is marked unsaved), draw there, pan back (the
/// first stroke is painted again), Fit to content, back to the library (cover), reopen: both
/// strokes are there and the file's page is the content size plus the margin.
final class WhiteboardUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testDrawFarPanBackSaveAndReopen() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1"]
        app.launch()
        // The pan distances below assume portrait (another test may leave the simulator in landscape).
        XCUIDevice.shared.orientation = .portrait
        let window = app.windows.firstMatch
        let portrait = NSPredicate { _, _ in window.frame.height > window.frame.width + 40 }
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: portrait, object: nil)], timeout: 10),
            .completed
        )

        let newNotebook = app.buttons["new-notebook"]
        XCTAssertTrue(newNotebook.waitForExistence(timeout: 20))
        newNotebook.tap()
        let whiteboardItem = app.buttons["new-whiteboard"]
        XCTAssertTrue(whiteboardItem.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["new-blank"].exists, "Whiteboard sits next to Blank notebook")
        whiteboardItem.tap()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 20) { r in
            r["isWhiteboard"] as? Bool == true
                && number(r, "pageCount") == 1
                && number(r, "pageWidth") >= 1600
                && number(r, "boardFileWidth") == 1600
                && number(r, "boardFileHeight") == 1200
                && abs(number(r, "zoom") - 1) < 0.01
                && r["settled"] as? Bool == true
        }, debug.label)
        // No page chrome on a whiteboard.
        XCTAssertFalse(app.staticTexts["page-indicator"].exists)
        XCTAssertTrue(app.buttons["fit-to-content"].exists)
        XCTAssertFalse(app.buttons["toolbar-pages"].exists)
        let notebookId = json(debug.label)["notebookId"] as? String ?? ""
        XCTAssertFalse(notebookId.isEmpty)

        let scroll = app.scrollViews["document-scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        setFingerDraws(app, debug: debug, on: false)

        // Panning near the edges grows the board. Growing is not an edit.
        let startWidth = number(json(debug.label), "pageWidth")
        let startHeight = number(json(debug.label), "pageHeight")
        for _ in 0..<2 { pan(scroll, debug: debug, from: CGVector(dx: 0.85, dy: 0.8), to: CGVector(dx: 0.15, dy: 0.3)) }
        XCTAssertTrue(waitUntil(debug, timeout: 10) { r in
            number(r, "pageWidth") > startWidth && number(r, "pageHeight") > startHeight
                && r["dirty"] as? Bool == false
                && number(r, "generation") == number(r, "savedGeneration")
        }, "pan grows the board without an edit: \(debug.label)")

        // Back to the start, draw stroke 1 there.
        for _ in 0..<4 { pan(scroll, debug: debug, from: CGVector(dx: 0.15, dy: 0.3), to: CGVector(dx: 0.85, dy: 0.8)) }
        XCTAssertTrue(waitUntil(debug, timeout: 10) { number($0, "offsetX") < 1 && number($0, "offsetY") < 1 }, debug.label)
        setFingerDraws(app, debug: debug, on: true)
        drag(scroll, from: CGVector(dx: 0.2, dy: 0.3), to: CGVector(dx: 0.5, dy: 0.38))
        XCTAssertTrue(waitUntil(debug, timeout: 10) { strokeTotal($0) == 1 }, debug.label)

        // Far right and down: about 2,000 pt across and down at 100 %.
        setFingerDraws(app, debug: debug, on: false)
        for _ in 0..<4 { pan(scroll, debug: debug, from: CGVector(dx: 0.85, dy: 0.8), to: CGVector(dx: 0.15, dy: 0.3)) }
        XCTAssertTrue(waitUntil(debug, timeout: 10) { r in
            number(r, "offsetX") > 1500 && number(r, "offsetY") > 1500 && r["settled"] as? Bool == true
        }, debug.label)
        let farReport = json(debug.label)
        XCTAssertGreaterThan(number(farReport, "pageWidth"), number(farReport, "offsetX") + 834, debug.label)
        // Stroke 1 is off screen: its tile was let go, so memory follows the view.
        XCTAssertEqual(number(farReport, "boardInkTiles"), 0, debug.label)
        XCTAssertLessThan(number(farReport, "tileBytes"), 64 * 1024 * 1024, debug.label)

        setFingerDraws(app, debug: debug, on: true)
        drag(scroll, from: CGVector(dx: 0.4, dy: 0.5), to: CGVector(dx: 0.75, dy: 0.62))
        XCTAssertTrue(waitUntil(debug, timeout: 10) { r in
            strokeTotal(r) == 2 && number(r, "lastStrokeX") > 1500
        }, debug.label)
        XCTAssertTrue(waitUntil(debug, timeout: 10) { number($0, "boardInkTiles") > 0 }, debug.label)
        let saved = json(debug.label)
        let savedWidth = number(saved, "boardSavedWidth")
        let savedHeight = number(saved, "boardSavedHeight")
        XCTAssertGreaterThan(savedWidth, 2000, debug.label)
        XCTAssertGreaterThan(savedHeight, 2000, debug.label)
        XCTAssertLessThan(savedWidth, number(saved, "pageWidth"), "saved at content size, not the grown size")

        // Pan back: stroke 1 is painted again.
        setFingerDraws(app, debug: debug, on: false)
        for _ in 0..<6 { pan(scroll, debug: debug, from: CGVector(dx: 0.15, dy: 0.3), to: CGVector(dx: 0.85, dy: 0.8)) }
        XCTAssertTrue(waitUntil(debug, timeout: 15) { r in
            number(r, "offsetX") < 1 && number(r, "offsetY") < 1 && number(r, "boardInkTiles") > 0
        }, debug.label)

        // Fit to content shows both strokes.
        app.buttons["fit-to-content"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 10) { r in
            number(r, "zoom") < 0.9 && r["settled"] as? Bool == true && number(r, "boardInkTiles") >= 2
        }, debug.label)

        // Back to the library saves; the cover shows the content.
        app.buttons["toolbar-documents"].tap()
        let card = app.buttons["notebook-\(notebookId)"]
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        // The cover sits inside the card's button, so it is not always reported as an image: look it
        // up by identifier and wait for the drawn cover ("Cover", not the "No cover" initial).
        let cover = app.descendants(matching: .any)["cover-\(notebookId)"]
        XCTAssertTrue(cover.waitForExistence(timeout: 20))
        let coverDeadline = Date().addingTimeInterval(20)
        while cover.label != "Cover" && Date() < coverDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        XCTAssertEqual(cover.label, "Cover", "whiteboard cover after Back to Library")

        // The board is still open as a tab (#15): its card goes back to that tab, zoom kept.
        card.tap()
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 20) { r in
            r["notebookId"] as? String == notebookId && number(r, "tabCount") == 1
                && number(r, "zoom") < 0.9 && strokeTotal(r) == 2
        }, "back to the open tab: \(debug.label)")

        // Close the tab (it is saved) and reopen from the file.
        let close = app.buttons["tab-close-\(notebookId)"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 20), "the last tab closed to the Library")

        // Reopen: both strokes, still a whiteboard, the file holds the content size.
        card.tap()
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 20) { r in
            r["isWhiteboard"] as? Bool == true
                && number(r, "pageCount") == 1
                && strokeTotal(r) == 2
                && number(r, "boardFileWidth") == savedWidth
                && number(r, "boardFileHeight") == savedHeight
                && number(r, "pageWidth") >= savedWidth
                && abs(number(r, "zoom") - 1) < 0.01
                && number(r, "boardInkTiles") > 0
        }, "reopened: \(debug.label)")
    }

    // MARK: Helpers

    private func setFingerDraws(_ app: XCUIApplication, debug: XCUIElement, on: Bool) {
        if (json(debug.label)["fingerDraws"] as? Bool ?? false) == on { return }
        let button = app.buttons["finger-draws"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        XCTAssertTrue(waitUntil(debug, timeout: 5) { ($0["fingerDraws"] as? Bool) == on }, debug.label)
    }

    private func drag(_ element: XCUIElement, from: CGVector, to: CGVector) {
        let start = element.coordinate(withNormalizedOffset: from)
        let end = element.coordinate(withNormalizedOffset: to)
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: 600, thenHoldForDuration: 0.1)
    }

    private func pan(_ element: XCUIElement, debug: XCUIElement, from: CGVector, to: CGVector) {
        drag(element, from: from, to: to)
        _ = waitUntil(debug, timeout: 5) { $0["settled"] as? Bool == true }
    }

    private func waitUntil(
        _ debug: XCUIElement,
        timeout: TimeInterval = 15,
        _ match: @escaping ([String: Any]) -> Bool
    ) -> Bool {
        let predicate = NSPredicate { _, _ in match(json(debug.label)) }
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout) == .completed
    }
}

private func json(_ raw: String) -> [String: Any] {
    guard let data = raw.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return [:]
    }
    return object
}

private func number(_ object: [String: Any], _ key: String) -> Double {
    (object[key] as? NSNumber)?.doubleValue ?? -1
}

private func strokeTotal(_ object: [String: Any]) -> Int {
    guard let strokes = object["strokes"] as? [Any] else { return -1 }
    return strokes.reduce(0) { $0 + (($1 as? NSNumber)?.intValue ?? 0) }
}
