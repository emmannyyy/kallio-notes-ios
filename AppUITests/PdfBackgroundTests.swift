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
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 5))
        button.tap()

        // three-pages.pdf is 100 / 140 / 160 pt tall. On a portrait 11-inch iPad the
        // fit zoom makes the viewport taller than the first page, so the page nearest
        // the centre is page 2 when the document is scrolled to the top. "1 / 3"
        // would mean the centre sat on the first page, which this screen cannot do
        // without a negative offset. The reset is offsetY at the top, fit zoom, 3 pages.
        let opened = NSPredicate { _, _ in
            guard let payload = jsonObject(debug.label) else { return false }
            return pdfOpenedAtTop(payload, viewportWidth: Double(app.frame.width))
                && indicator.label.hasSuffix(" / 3")
        }
        expectation(for: opened, evaluatedWith: nil)
        waitForExpectations(timeout: 20)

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
            guard let payload = jsonObject(debug.label) else { return false }
            return pdfOpenedAtTop(payload, viewportWidth: Double(app.frame.width))
                && indicator.label.hasSuffix(" / 3")
                && strokes(debug.label) == [0, 1, 0]
        }
        expectation(for: restored, evaluatedWith: nil)
        waitForExpectations(timeout: 20)
    }
}

private func pdfOpenedAtTop(_ payload: [String: Any], viewportWidth: Double) -> Bool {
    guard let zoom = payload["zoom"] as? Double,
          let count = payload["pageCount"] as? Int,
          let offset = payload["offsetY"] as? Double,
          count == 3, zoom > 0 else { return false }
    let expected = viewportWidth / 220
    return abs(zoom - expected) / expected < 0.01 && offset < 2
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
