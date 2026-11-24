import XCTest

/// Tests the unified "New notebook" menu, blank paper picker, and clean everyday wording.
final class NewNotebookTests: XCTestCase {
    func testNewNotebookMenuOpensPdfWithoutXoppWording() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1"]
        app.launch()

        let openPdf = app.buttons["open-a-pdf"]
        XCTAssertTrue(openPdf.waitForExistence(timeout: 20))
        XCTAssertEqual(openPdf.label, "Open a PDF")

        let newNotebook = app.buttons["new-notebook"]
        XCTAssertTrue(newNotebook.waitForExistence(timeout: 10))
        newNotebook.tap()

        let fromPdf = app.buttons["Notebook from a PDF"]
        XCTAssertTrue(fromPdf.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Blank notebook"].exists)
        XCTAssertTrue(app.buttons["New folder"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] '.xopp'")).firstMatch.exists)

        fromPdf.tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 25) { report in
            number(report, "pageCount") == 3
                && report["pdfAttached"] as? Bool == true
                && (report["notebookTitle"] as? String) == "three-pages"
        }, debug.label)
    }

    func testBlankNotebookPaperStylesOrientationAndPersistence() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1"]
        app.launch()

        let newNotebook = app.buttons["new-notebook"]
        XCTAssertTrue(newNotebook.waitForExistence(timeout: 20))
        newNotebook.tap()
        let blank = app.buttons["Blank notebook"]
        XCTAssertTrue(blank.waitForExistence(timeout: 5))
        blank.tap()

        XCTAssertTrue(app.buttons["blank-paper-plain"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["blank-paper-lined"].exists)
        XCTAssertTrue(app.buttons["blank-paper-graph"].exists)
        XCTAssertTrue(app.buttons["blank-paper-dotted"].exists)

        app.buttons["blank-paper-graph"].tap()
        app.buttons["blank-orientation-landscape"].tap()
        app.buttons["create-blank-notebook"].tap()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            backgrounds(report).first == "solid:graph:#ffffffff:841.889764x595.275591"
        }, debug.label)

        // Relaunch with -xwKeepPrefs and verify Grid + Landscape is remembered without re-picking.
        app.terminate()
        let relaunched = XCUIApplication()
        relaunched.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwKeepPrefs", "1"]
        relaunched.launch()
        XCTAssertTrue(relaunched.buttons["new-notebook"].waitForExistence(timeout: 20))
        relaunched.buttons["new-notebook"].tap()
        XCTAssertTrue(relaunched.buttons["Blank notebook"].waitForExistence(timeout: 5))
        relaunched.buttons["Blank notebook"].tap()
        XCTAssertTrue(relaunched.buttons["create-blank-notebook"].waitForExistence(timeout: 5))
        relaunched.buttons["create-blank-notebook"].tap()

        let debug2 = relaunched.staticTexts["xw-debug"]
        XCTAssertTrue(debug2.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug2, timeout: 20) { report in
            backgrounds(report).first == "solid:graph:#ffffffff:841.889764x595.275591"
        }, debug2.label)

        // Also switch to Dotted Portrait and confirm it applies.
        relaunched.buttons["back-to-library"].tap()
        XCTAssertTrue(relaunched.buttons["new-notebook"].waitForExistence(timeout: 20))
        relaunched.buttons["new-notebook"].tap()
        XCTAssertTrue(relaunched.buttons["Blank notebook"].waitForExistence(timeout: 5))
        relaunched.buttons["Blank notebook"].tap()
        XCTAssertTrue(relaunched.buttons["blank-paper-dotted"].waitForExistence(timeout: 5))
        relaunched.buttons["blank-paper-dotted"].tap()
        relaunched.buttons["blank-orientation-portrait"].tap()
        relaunched.buttons["create-blank-notebook"].tap()

        let debug3 = relaunched.staticTexts["xw-debug"]
        XCTAssertTrue(debug3.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug3, timeout: 20) { report in
            backgrounds(report).first == "solid:dotted:#ffffffff:595.275591x841.889764"
        }, debug3.label)
    }

    private func waitUntil(
        _ debug: XCUIElement,
        timeout: TimeInterval = 15,
        _ match: @escaping ([String: Any]) -> Bool
    ) -> Bool {
        let predicate = NSPredicate { _, _ in
            match(json(debug.label))
        }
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

private func backgrounds(_ object: [String: Any]) -> [String] {
    let raw = object["pageBackgrounds"] as? String ?? ""
    if raw.isEmpty { return [] }
    return raw.split(separator: "|").map(String.init)
}
