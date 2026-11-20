import XCTest

/// New from PDF with the bundled 3-page file, a stroke on page 2, then a relaunch.
final class PdfBackgroundTests: XCTestCase {
    func testNewFromPdfDrawsOnPageTwoAndSurvivesRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1"]
        app.launch()

        let indicator = app.staticTexts["page-indicator"]
        XCTAssertTrue(indicator.waitForExistence(timeout: 20))
        let button = app.buttons["new-from-pdf"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()

        let threePages = NSPredicate { _, _ in indicator.label == "1 / 3" }
        expectation(for: threePages, evaluatedWith: nil)
        waitForExpectations(timeout: 20)

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 5))
        let fitted = NSPredicate { _, _ in
            guard let payload = jsonObject(debug.label),
                  let zoom = payload["zoom"] as? Double,
                  let page = payload["page"] as? Int,
                  zoom > 0 else { return false }
            // Widest page in three-pages.pdf. Fit zoom is the viewport over that width.
            let expected = Double(app.frame.width) / 220
            return page == 1 && abs(zoom - expected) / expected < 0.01
        }
        expectation(for: fitted, evaluatedWith: nil)
        waitForExpectations(timeout: 10)

        let draw = app.buttons["debug-draw"]
        XCTAssertTrue(draw.waitForExistence(timeout: 5))
        draw.tap()
        let drawn = NSPredicate { _, _ in
            strokes(debug.label) == [0, 1, 0]
        }
        expectation(for: drawn, evaluatedWith: nil)
        waitForExpectations(timeout: 10)

        app.terminate()
        app.launchArguments = ["-xwUITest", "1", "-xwOpenLast", "1"]
        app.launch()
        XCTAssertTrue(indicator.waitForExistence(timeout: 20))
        let restored = NSPredicate { _, _ in
            indicator.label == "1 / 3" && strokes(debug.label) == [0, 1, 0]
        }
        expectation(for: restored, evaluatedWith: nil)
        waitForExpectations(timeout: 20)
    }
}

private func jsonObject(_ raw: String) -> [String: Any]? {
    guard let data = raw.data(using: .utf8) else { return nil }
    return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
}

private func strokes(_ raw: String) -> [Int] {
    guard let data = raw.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let values = object["strokes"] as? [Any] else { return [] }
    return values.compactMap { ($0 as? NSNumber)?.intValue }
}
