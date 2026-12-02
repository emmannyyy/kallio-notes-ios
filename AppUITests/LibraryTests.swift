import XCTest

/// Open, autosave, and share notebooks kept in the local library.
final class LibraryTests: XCTestCase {
    func testNewBlankStrokeSurvivesLeavingAndReopening() {
        let app = launchLibrary()
        createBlankNotebook(app)
        let debug = debugLabel(app)
        drawOneStroke(app, debug: debug)

        app.buttons["toolbar-documents"].tap()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'notebook-'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()

        let reopened = debugLabel(app)
        XCTAssertTrue(waitUntil(reopened) { report in
            strokes(report) == [1] && number(report, "pageCount") == 1
        }, reopened.label)
    }

    func testImportStrokesFixtureMatchesPageCount() {
        let app = launchLibrary()
        app.buttons["library-more"].tap()
        let importButton = app.buttons["Import from Xournal++"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 5))
        importButton.tap()
        let choose = app.buttons["import-xopp-choose"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        choose.tap()
        let debug = debugLabel(app)
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            number(report, "pageCount") == 1 && strokes(report) == [12]
        }, debug.label)
    }

    func testShareReadsBackEqual() {
        let app = launchLibrary()
        createBlankNotebook(app)
        let debug = debugLabel(app)
        XCTAssertTrue(app.buttons["debug-draw"].waitForExistence(timeout: 10))
        app.buttons["debug-draw"].tap()
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [1] }, debug.label)

        app.buttons["share-xopp"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["fileMatchesModel"] as? Bool == true
        }, debug.label)
    }

    func testShareUsesTheNotebookTitle() {
        let app = launchLibrary()
        createBlankNotebook(app)
        let debug = debugLabel(app)
        app.buttons["share-xopp"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["shareName"] as? String == "Untitled.xopp"
        }, debug.label)
    }

    func testSaveFailureKeepsTheNotebookAndOffersRetry() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1", "-xwFailSaves", "1",
        ]
        app.launch()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        createBlankNotebook(app)
        let debug = debugLabel(app)
        XCTAssertTrue(app.buttons["debug-draw"].waitForExistence(timeout: 10))
        app.buttons["debug-draw"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            strokes(report) == [1] && (report["saveError"] as? String)?.isEmpty == false
        }, debug.label)
        XCTAssertTrue(app.staticTexts["save-failed"].waitForExistence(timeout: 5))

        app.buttons["toolbar-documents"].tap()
        let alert = app.alerts["Couldn’t save this notebook"]
        XCTAssertTrue(alert.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["page-indicator"].exists)
        // iOS 26's alert exposes each action as a button nested in a button with the same label.
        alert.buttons["save-try-again"].firstMatch.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["page-indicator"].exists)
        alert.buttons["save-discard"].firstMatch.tap()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 15))
    }

    func testInEditorNewFromPdfKeepsTheStrokeAndShowsThePdf() {
        let app = launchLibrary()
        createBlankNotebook(app)
        let debug = debugLabel(app)
        XCTAssertTrue(app.buttons["debug-draw"].waitForExistence(timeout: 10))
        app.buttons["debug-draw"].tap()
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [1] }, debug.label)
        let oldId = json(debug.label)["notebookId"] as? String ?? ""
        XCTAssertFalse(oldId.isEmpty, debug.label)

        app.buttons["new-from-pdf"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 25) { report in
            let id = report["notebookId"] as? String ?? ""
            return id != oldId
                && number(report, "pageCount") == 3
                && report["pdfAttached"] as? Bool == true
                && report["pageNotWhite"] as? Bool == true
        }, debug.label)

        app.buttons["toolbar-documents"].tap()
        let card = app.buttons["notebook-\(oldId)"]
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        card.tap()
        let reopened = debugLabel(app)
        XCTAssertTrue(waitUntil(reopened, timeout: 20) { report in
            strokes(report) == [1] && (report["notebookId"] as? String) == oldId
        }, reopened.label)
    }

    func testAutosaveSurvivesTerminate() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1",
        ]
        app.launch()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        createBlankNotebook(app)
        let debug = debugLabel(app)
        drawOneStroke(app, debug: debug)
        let fresh = json(debug.label)
        XCTAssertEqual(strokes(fresh), [1], debug.label)
        XCTAssertEqual(fresh["dirty"] as? Bool, true, debug.label)
        XCTAssertTrue(waitUntil(debug, timeout: 8) { report in
            strokes(report) == [1] && report["dirty"] as? Bool == false
        }, debug.label)

        app.terminate()
        app.launchArguments = ["-xwUITest", "1", "-xwOpenLast", "1"]
        app.launch()
        let restored = debugLabel(app)
        XCTAssertTrue(waitUntil(restored, timeout: 20) { strokes($0) == [1] }, restored.label)
    }

    private func launchLibrary() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1"]
        app.launch()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        return app
    }

    private func createBlankNotebook(_ app: XCUIApplication) {
        app.buttons["new-notebook"].tap()
        let blank = app.buttons["Blank notebook"]
        XCTAssertTrue(blank.waitForExistence(timeout: 5))
        blank.tap()
        let create = app.buttons["create-blank-notebook"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
    }

    private func debugLabel(_ app: XCUIApplication) -> XCUIElement {
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        return debug
    }

    private func drawOneStroke(_ app: XCUIApplication, debug: XCUIElement) {
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["settled"] as? Bool == true && number(report, "tilesReady") > 0
        }, debug.label)
        let finger = app.buttons["finger-draws"]
        XCTAssertTrue(finger.waitForExistence(timeout: 10))
        finger.tap()
        XCTAssertTrue(waitUntil(debug) { $0["fingerDraws"] as? Bool == true }, debug.label)
        let scroll = app.scrollViews["document-scroll"]
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.46))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [1] }, debug.label)
    }

    private func waitUntil(
        _ debug: XCUIElement,
        timeout: TimeInterval = 15,
        _ match: @escaping ([String: Any]) -> Bool
    ) -> Bool {
        let predicate = NSPredicate { _, _ in
            match(json(debug.label))
        }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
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
