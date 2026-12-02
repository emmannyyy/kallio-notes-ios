import XCTest

/// Fixes from the 24 Nov 2026 end-to-end check (`docs/E2E-2026-11-24.md`):
/// the missing-PDF dialog is modal, its reminder bar has its own strip, the editor's own
/// "New from PDF" goes through the same-PDF check, and photo import has a cap, progress and one
/// import at a time. (PDF covers are checked in `ThumbnailerPdfTests`, on macOS.)
final class PolishAfterE2ETests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testMissingPdfDialogBlocksTheCanvasAndToolbarButNotItsOwnButtons() {
        let app = launchLibrary(extra: ["-xwImportTestMode", "missing"])
        importFromXournal(app)

        let continueBlank = app.buttons["missing-pdf-continue"]
        XCTAssertTrue(continueBlank.waitForExistence(timeout: 20))
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntil(debug) { $0["editorModal"] as? Bool == true }, debug.label)
        let before = json(debug.label)
        let toolBefore = before["tool"] as? String ?? ""
        XCTAssertNotEqual(toolBefore, "highlighter", debug.label)

        // Toolbar: hidden from VoiceOver, and taps across the bar do nothing.
        let highlighter = app.buttons["tool-highlighter"]
        XCTAssertFalse(highlighter.exists)
        let barY = number(before, "editorWindowY") + number(before, "toolbarBottom") - 22
        let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        for fraction in [0.2, 0.26, 0.32, 0.38, 0.44, 0.5] {
            origin.withOffset(CGVector(dx: app.frame.width * fraction, dy: barY)).tap()
        }
        XCTAssertFalse(app.buttons["Share as PDF"].exists)
        // Canvas: a drag outside the card neither scrolls nor draws.
        let scroll = app.scrollViews["document-scroll"]
        let from = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.85))
        let to = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.25))
        from.press(forDuration: 0.05, thenDragTo: to)
        sleep(1)
        let during = json(debug.label)
        XCTAssertEqual(during["tool"] as? String, toolBefore, debug.label)
        XCTAssertEqual(number(during, "offsetY"), number(before, "offsetY"), accuracy: 0.5, debug.label)
        XCTAssertEqual(strokes(during), strokes(before), debug.label)
        XCTAssertTrue(continueBlank.exists)

        // The dialog's own button still works and gives the editor back.
        continueBlank.tap()
        XCTAssertTrue(waitUntil(debug) { $0["editorModal"] as? Bool == false }, debug.label)
        XCTAssertFalse(app.buttons["missing-pdf-continue"].exists)
        XCTAssertTrue(highlighter.waitForExistence(timeout: 5))
        highlighter.tap()
        XCTAssertTrue(waitUntil(debug) { $0["tool"] as? String == "highlighter" }, debug.label)
    }

    func testReminderBarHasItsOwnStripUnderTheToolbarAndPushesThePage() {
        let app = launchLibrary(extra: ["-xwImportTestMode", "missing"])
        importFromXournal(app)
        let continueBlank = app.buttons["missing-pdf-continue"]
        XCTAssertTrue(continueBlank.waitForExistence(timeout: 20))
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntil(debug) { number($0, "missingStripHeight") == 0 }, debug.label)
        let insetBefore = number(json(debug.label), "insetTop")
        let pageBefore = number(json(debug.label), "pageScreenY")
        continueBlank.tap()

        let label = app.staticTexts["missing-pdf"]
        XCTAssertTrue(label.waitForExistence(timeout: 8))
        XCTAssertTrue(waitUntil(debug) { number($0, "missingStripHeight") > 0 && $0["settled"] as? Bool == true }, debug.label)
        let report = json(debug.label)
        let stripTop = number(report, "missingStripTop")
        let stripHeight = number(report, "missingStripHeight")
        let stripBottom = stripTop + stripHeight
        XCTAssertGreaterThanOrEqual(stripTop, number(report, "toolbarBottom") - 0.5, debug.label)
        // Element frames are in window points; the editor sits below the tab bar.
        let windowStripTop = number(report, "editorWindowY") + stripTop
        let windowStripBottom = windowStripTop + stripHeight
        // The canvas is inset by the strip, and the first page starts below it.
        XCTAssertEqual(number(report, "insetTop"), insetBefore + stripHeight, accuracy: 0.5, debug.label)
        XCTAssertGreaterThanOrEqual(number(report, "pageScreenY"), windowStripBottom - 0.5, debug.label)
        XCTAssertEqual(number(report, "pageScreenY"), pageBefore + stripHeight, accuracy: 1, debug.label)

        // Label and both buttons sit inside the strip without overlapping each other.
        let choose = app.buttons["pick-pdf"]
        let dismiss = app.buttons["dismiss-missing-pdf"]
        XCTAssertTrue(choose.exists && dismiss.exists)
        for element in [label, choose, dismiss] {
            XCTAssertGreaterThanOrEqual(element.frame.minY, windowStripTop - 0.5, "\(element.identifier) \(element.frame)")
            XCTAssertLessThanOrEqual(element.frame.maxY, windowStripBottom + 0.5, "\(element.identifier) \(element.frame)")
        }
        XCTAssertLessThanOrEqual(label.frame.maxX, choose.frame.minX, "\(label.frame) \(choose.frame)")
        XCTAssertLessThanOrEqual(choose.frame.maxX, dismiss.frame.minX, "\(choose.frame) \(dismiss.frame)")

        // Dismiss gives the space back.
        dismiss.tap()
        XCTAssertTrue(waitUntil(debug) { report in
            number(report, "missingStripHeight") == 0
                && abs(number(report, "insetTop") - insetBefore) < 0.5
        }, debug.label)
        XCTAssertFalse(label.exists)
    }

    func testEditorNewFromPdfOffersContinueOrAFreshCopy() {
        let app = launchLibrary()
        tapNewMenuItem(app, "Notebook from a PDF")
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 25) { report in
            number(report, "pageCount") == 3 && report["pdfAttached"] as? Bool == true
        }, debug.label)
        XCTAssertTrue(app.buttons["debug-draw"].waitForExistence(timeout: 10))
        app.buttons["debug-draw"].tap()
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [0, 1, 0] }, debug.label)
        let firstId = json(debug.label)["notebookId"] as? String ?? ""
        XCTAssertFalse(firstId.isEmpty, debug.label)

        // The editor's own New from PDF, with the same PDF: the library's prompt, not a silent copy.
        app.buttons["new-from-pdf"].tap()
        let continueNotes = app.buttons["same-pdf-continue"]
        XCTAssertTrue(continueNotes.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["same-pdf-fresh"].exists)
        continueNotes.tap()
        let back = app.staticTexts["xw-debug"]
        XCTAssertTrue(waitUntil(back, timeout: 20) { report in
            (report["notebookId"] as? String) == firstId && strokes(report) == [0, 1, 0]
        }, back.label)

        app.buttons["new-from-pdf"].tap()
        let fresh = app.buttons["same-pdf-fresh"]
        XCTAssertTrue(fresh.waitForExistence(timeout: 15))
        fresh.tap()
        let copy = app.staticTexts["xw-debug"]
        XCTAssertTrue(waitUntil(copy, timeout: 25) { report in
            let id = report["notebookId"] as? String ?? ""
            return !id.isEmpty && id != firstId && strokes(report) == [0, 0, 0]
                && report["pdfAttached"] as? Bool == true
        }, copy.label)
    }

    func testTooManyPhotosShowsTheCapAndCreatesNothing() {
        let app = launchLibrary(extra: ["-xwPhotoFixtureCount", "51"])
        chooseFromPhotos(app)
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        let text = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        XCTAssertTrue(text.contains("up to 50 photos"), text)
        XCTAssertTrue(text.contains("51 photos"), text)
        alert.buttons.firstMatch.tap()
        XCTAssertFalse(app.staticTexts["xw-debug"].waitForExistence(timeout: 2))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'notebook-'")).count, 0)
    }

    func testPhotoImportShowsProgressAndBlocksASecondImport() {
        let app = launchLibrary(extra: ["-xwPhotoLoadDelayMs", "3000"])
        chooseFromPhotos(app)
        let progress = app.staticTexts["opening-progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        let first = NSPredicate(format: "label == %@", "Adding photo 1 of 3…")
        let second = NSPredicate(format: "label == %@", "Adding photo 2 of 3…")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: first, object: progress)], timeout: 4), .completed, progress.label)
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: second, object: progress)], timeout: 7), .completed, progress.label)

        // While it downloads, the New menu cannot start another import.
        let newMenu = app.buttons["new-notebook"]
        if newMenu.exists {
            newMenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertFalse(app.buttons["new-from-photos"].waitForExistence(timeout: 1))

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 30))
        XCTAssertTrue(waitUntil(debug, timeout: 25) { report in
            number(report, "pageCount") == 3 && report["pdfAttached"] as? Bool == true
        }, debug.label)

        // Once it has opened, From photos works again.
        app.buttons["toolbar-documents"].tap()
        XCTAssertTrue(newMenu.waitForExistence(timeout: 20))
        newMenu.tap()
        XCTAssertTrue(app.buttons["new-from-photos"].waitForExistence(timeout: 5))
    }

    // MARK: - Helpers

    private func launchLibrary(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        return app
    }

    private func importFromXournal(_ app: XCUIApplication) {
        app.buttons["library-more"].tap()
        let item = app.buttons["Import from Xournal++"]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
        let choose = app.buttons["import-xopp-choose"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        choose.tap()
    }

    private func tapNewMenuItem(_ app: XCUIApplication, _ label: String) {
        let menu = app.buttons["new-notebook"]
        XCTAssertTrue(menu.waitForExistence(timeout: 20))
        menu.tap()
        let item = app.buttons[label]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
    }

    private func chooseFromPhotos(_ app: XCUIApplication) {
        let menu = app.buttons["new-notebook"]
        menu.tap()
        let fromPhotos = app.buttons["new-from-photos"]
        XCTAssertTrue(fromPhotos.waitForExistence(timeout: 5))
        fromPhotos.tap()
        let choose = app.buttons["choose-from-photos"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        choose.tap()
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

private func strokes(_ object: [String: Any]) -> [Int] {
    (object["strokes"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
}
