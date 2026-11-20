import XCTest

/// M4h: open the formula dialog, insert `x^{2}`, tap it, and see the same source.
final class LatexUITests: XCTestCase {
    func testInsertXSquaredAndReopenIt() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            report["settled"] as? Bool == true && number(report, "tilesReady") > 0
        }, debug.label)

        app.buttons["tool-text"].tap()
        let formula = app.buttons["tool-latex"]
        XCTAssertTrue(formula.waitForExistence(timeout: 3), debug.label)
        formula.tap()
        XCTAssertTrue(waitUntil(debug) { $0["tool"] as? String == "latex" }, debug.label)

        tapPage(app, debug, x: 120, y: 200)
        let source = app.textViews["latex-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 5), debug.label)
        source.typeText("x^{2}")
        let insert = app.buttons["latex-insert"]
        XCTAssertTrue(waitUntil(debug, timeout: 5) { _ in insert.isEnabled }, debug.label)
        insert.tap()
        XCTAssertTrue(waitUntil(debug) { report in
            number(report, "texCount") == 1 && report["texText"] as? String == "x^{2}"
        }, debug.label)

        tapPage(app, debug, x: 128, y: 208)
        XCTAssertTrue(source.waitForExistence(timeout: 5), debug.label)
        XCTAssertEqual(source.value as? String, "x^{2}", debug.label)
    }

    private func tapPage(_ app: XCUIApplication, _ debug: XCUIElement, x: Double, y: Double) {
        let report = json(debug.label)
        let sx = number(report, "pageScreenX") + x * number(report, "zoom")
        let sy = number(report, "pageScreenY") + y * number(report, "zoom")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: sx, dy: sy)).tap()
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
