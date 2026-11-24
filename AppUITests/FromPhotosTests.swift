import XCTest

/// New notebook from photos (3 fixture images -> 3-page notebook, saves, reloads, exports PDF).
final class FromPhotosTests: XCTestCase {
    func testThreePhotosCreateThreePageNotebookThatSavesReloadsAndExports() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1"]
        app.launch()

        let newMenu = app.buttons["new-notebook"]
        XCTAssertTrue(newMenu.waitForExistence(timeout: 20))
        newMenu.tap()

        let fromPhotos = app.buttons["new-from-photos"]
        XCTAssertTrue(fromPhotos.waitForExistence(timeout: 5))
        fromPhotos.tap()

        let choosePhotos = app.buttons["choose-from-photos"]
        XCTAssertTrue(choosePhotos.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["scan-with-camera"].exists)
        choosePhotos.tap()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 25) { report in
            number(report, "pageCount") == 3
                && report["pdfAttached"] as? Bool == true
                && report["pageNotWhite"] as? Bool == true
        }, debug.label)

        // Draw on page 2, go back to library, and reopen to confirm save + reload.
        XCTAssertTrue(app.buttons["debug-draw"].waitForExistence(timeout: 10))
        app.buttons["debug-draw"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 15) { strokes($0) == [0, 1, 0] }, debug.label)
        let id = json(debug.label)["notebookId"] as? String ?? ""
        XCTAssertFalse(id.isEmpty, debug.label)

        app.buttons["back-to-library"].tap()
        let card = app.buttons["notebook-\(id)"]
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        card.tap()

        let reopened = app.staticTexts["xw-debug"]
        XCTAssertTrue(reopened.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(reopened, timeout: 25) { report in
            number(report, "pageCount") == 3
                && report["pdfAttached"] as? Bool == true
                && strokes(report) == [0, 1, 0]
        }, reopened.label)

        // Export to PDF from the File menu presents the share sheet.
        let fileMenu = app.buttons["tool-options"]
        XCTAssertTrue(fileMenu.waitForExistence(timeout: 10))
        fileMenu.tap()
        let export = app.collectionViews.buttons["Export PDF"].firstMatch
        XCTAssertTrue(export.waitForExistence(timeout: 5))
        export.tap()
        let sheet = NSPredicate { _, _ in
            app.otherElements["ActivityListView"].exists
                || app.popovers.element.exists
                || app.buttons["Copy"].exists
                || app.buttons["Save to Files"].exists
        }
        expectation(for: sheet, evaluatedWith: nil)
        waitForExpectations(timeout: 20)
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
