import XCTest

/// Hold-to-snap. Port of the circle cases in `e2e/hold-shape.pw.ts`.
final class HoldShapeTests: XCTestCase {
    func testRestOf600MillisecondsSnapsToACircle() {
        let app = launchHold("hold-circle")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { facts($0).count == 1 }, debug.label)
        let fact = facts(json(debug.label))[0]
        XCTAssertEqual(intFact(fact, "points"), 73)
        let width = fact["width"] as? String ?? ""
        XCTAssertFalse(width.contains(" "), width)
    }

    func testRestOf300MillisecondsKeepsTheRawStroke() {
        let app = launchHold("hold-circle-short")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { facts($0).count == 1 }, debug.label)
        let fact = facts(json(debug.label))[0]
        XCTAssertNotEqual(intFact(fact, "points"), 73)
        let width = fact["width"] as? String ?? ""
        XCTAssertTrue(width.contains(" "), width)
    }

    private func launchHold(_ name: String) -> XCUIApplication {
        let app = XCUIApplication()
        // Fountain, so the stroke that is not snapped keeps its pressure width list.
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwStabilizer", "off", "-xwPenType", "fountain", "-xwReplay", name]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug) { $0["settled"] as? Bool == true && number($0, "tilesReady") > 0 })
        XCTAssertTrue(app.buttons["run-replay"].waitForExistence(timeout: 5))
        return app
    }
}

/// Rectangle tool. The drag is the shapes half of `e2e/shapes.pw.ts`.
final class ShapeToolTests: XCTestCase {
    func testRectangleDragSavesAClosedFivePointStroke() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug) { $0["settled"] as? Bool == true && number($0, "tilesReady") > 0 })
        app.buttons["finger-draws"].tap()
        app.buttons["tool-shapes"].tap()
        app.buttons["tool-shapes"].tap()
        let rectangle = app.buttons["Rectangle"]
        XCTAssertTrue(rectangle.waitForExistence(timeout: 3))
        rectangle.tap()
        app.buttons["tool-shapes"].tap()
        let scroll = app.scrollViews["document-scroll"]
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.55))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.75))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(waitUntil(debug) { facts($0).count == 1 }, debug.label)
        let rows = facts(json(debug.label))
        guard rows.count == 1 else { return }
        let fact = rows[0]
        XCTAssertEqual(intFact(fact, "points"), 5)
        XCTAssertEqual(number(fact, "x0"), number(fact, "x1"), accuracy: 0.05)
        XCTAssertEqual(number(fact, "y0"), number(fact, "y1"), accuracy: 0.05)
        let width = fact["width"] as? String ?? ""
        XCTAssertFalse(width.contains(" "), width)
    }
}

/// Ruler edge lock.
final class RulerTests: XCTestCase {
    func testAStrokeNearTheEdgeLocksAndOneFarAwayDoesNot() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwReplay", "ruler-lock"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug) { $0["settled"] as? Bool == true && number($0, "tilesReady") > 0 })
        // The Ruler lives behind More tools (UI_SPEC §5).
        app.buttons["more-tools"].tap()
        XCTAssertTrue(app.buttons["tool-ruler"].waitForExistence(timeout: 4))
        app.buttons["tool-ruler"].tap()
        XCTAssertTrue(waitUntil(debug) { $0["rulerOn"] as? Bool == true })
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { facts($0).count == 2 }, debug.label)
        let report = json(debug.label)
        let rows = facts(report)
        let rulerY = number(report, "rulerY")
        let locked = rows[0]
        XCTAssertEqual(intFact(locked, "points"), 2)
        let y0 = number(locked, "y0")
        let y1 = number(locked, "y1")
        XCTAssertEqual(y0, rulerY - 1, accuracy: 0.05)
        XCTAssertEqual(y1, y0, accuracy: 0.05)
        XCTAssertGreaterThan(abs(number(locked, "x1") - number(locked, "x0")), 10)
        XCTAssertGreaterThan(intFact(rows[1], "points"), 2)
    }
}

private func facts(_ object: [String: Any]) -> [[String: Any]] {
    object["strokeFacts"] as? [[String: Any]] ?? []
}

private func json(_ raw: String) -> [String: Any] {
    guard let data = raw.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
    return object
}

private func intFact(_ object: [String: Any], _ key: String) -> Int {
    (object[key] as? NSNumber)?.intValue ?? -1
}

private func number(_ object: [String: Any], _ key: String) -> Double {
    (object[key] as? NSNumber)?.doubleValue ?? -1
}

private func waitUntil(_ debug: XCUIElement, timeout: TimeInterval = 15, _ match: @escaping ([String: Any]) -> Bool) -> Bool {
    let predicate = NSPredicate { _, _ in match(json(debug.label)) }
    return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout) == .completed
}
