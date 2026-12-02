import XCTest

/// M6a: a 200-page PDF, a jump to the last page, and the memory-warning hook.
/// Run only through `scripts/uitest.sh` (it refuses under 3 GB free).
final class PerfUITests: XCTestCase {
    func testJumpToLastPageOfTwoHundredAndDrawDoesNotFullRepaint() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwPdfPages", "200"]
        app.launch()

        let indicator = app.staticTexts["page-indicator"]
        XCTAssertTrue(indicator.waitForExistence(timeout: 30))
        XCTAssertEqual(indicator.label, "1 / 200")

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil(debug, timeout: 25) { report in
            report["settled"] as? Bool == true
                && report["pdfAttached"] as? Bool == true
                && number(report, "tilesReady") > 0
        }, debug.label)
        let repaints = number(json(debug.label), "fullRepaints")

        let field = app.textFields["Go to page"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("200")
        XCTAssertEqual(field.value as? String, "200")
        // Earlier `typeKey` tests leave the simulator in hardware-keyboard mode, where the field's
        // input accessory bar (and its Go button) is collapsed (#68). Return commits the same way.
        let go = app.buttons["Go to page"]
        if go.exists, go.isHittable, go.frame.minY < app.windows.firstMatch.frame.maxY, go.frame.height > 1 {
            go.tap()
        } else {
            field.typeText("\r")
        }

        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            number(report, "page") == 200 && report["settled"] as? Bool == true
        }, debug.label)
        XCTAssertEqual(indicator.label, "200 / 200")

        let finger = app.buttons["finger-draws"]
        XCTAssertTrue(finger.waitForExistence(timeout: 5))
        finger.tap()
        let scroll = app.scrollViews["document-scroll"]
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.48))
        start.press(forDuration: 0.05, thenDragTo: end)

        XCTAssertTrue(waitUntil(debug, timeout: 15) { strokeTotal($0) >= 1 }, debug.label)
        let report = json(debug.label)
        XCTAssertEqual(number(report, "fullRepaints"), repaints, accuracy: 0.1, debug.label)
        XCTAssertEqual(number(report, "page"), 200, accuracy: 0.1, debug.label)
    }

    func testMemoryWarningHookKeepsTheVisiblePage() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwPages", "12"]
        app.launch()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["settled"] as? Bool == true && number(report, "tilesReady") > 0
        }, debug.label)

        app.buttons["debug-memory-warning"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 10) { number($0, "memoryTrims") >= 1 }, debug.label)
        XCTAssertTrue(waitUntil(debug, timeout: 15) { report in
            report["settled"] as? Bool == true && number(report, "tilesReady") > 0
        }, debug.label)
        let report = json(debug.label)
        XCTAssertGreaterThanOrEqual(number(report, "memoryTrims"), 1, debug.label)
        XCTAssertGreaterThan(number(report, "tilesReady"), 0, debug.label)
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

private func strokeTotal(_ object: [String: Any]) -> Int {
    guard let strokes = object["strokes"] as? [Any] else { return -1 }
    return strokes.reduce(0) { total, value in
        total + ((value as? NSNumber)?.intValue ?? 0)
    }
}
