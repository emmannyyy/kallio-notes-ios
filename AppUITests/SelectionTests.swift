import XCTest

/// M4e: rectangle select, sprite drag, duplicate, delete, and a lasso on a dense page.
final class SelectionTests: XCTestCase {
    func testRectangleDragShiftsTheStrokeAndRendersTwice() {
        let app = launchSelect("select-drag")
        let debug = app.staticTexts["xw-debug"]
        let before = number(json(debug.label), "tileRenders")
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            report["replayDone"] as? Bool == true && number(report, "strokeX") > 100
        }, debug.label)
        let report = json(debug.label)
        XCTAssertEqual(number(report, "strokeX"), 130, accuracy: 0.6, debug.label)
        XCTAssertEqual(number(report, "strokeY"), 200, accuracy: 0.6, debug.label)
        XCTAssertEqual(number(report, "selectionPasses"), 2, accuracy: 0.1, debug.label)
        XCTAssertEqual(number(report, "tileRendersDuringDrag"), 0, accuracy: 0.1, debug.label)
        XCTAssertGreaterThanOrEqual(number(report, "moveSamples"), 6, debug.label)
        let delta = number(report, "tileRenders") - before
        XCTAssertGreaterThan(delta, 0, debug.label)
        XCTAssertLessThan(delta, 80, debug.label)
    }

    func testDuplicateAddsOneElementAndDeleteUndoRestoresIt() {
        let app = launchSelect("select-ready")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["replayDone"] as? Bool == true && number(report, "selected") == 1
        }, debug.label)
        let duplicate = app.buttons["selection-duplicate"]
        XCTAssertTrue(duplicate.waitForExistence(timeout: 5), debug.label)
        duplicate.tap()
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [2] }, debug.label)
        app.buttons["selection-delete"].tap()
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [1] }, debug.label)
        app.buttons["undo"].tap()
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [2] }, debug.label)
    }

    func testMoveUndoKeepsInkAtTheOldPositionOnly() {
        let app = launchSelect("select-move-undo")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            report["replayDone"] as? Bool == true
                && report["rasterIdle"] as? Bool == true
                && number(report, "strokeX") == 80
                && ints(report, "inkBits") == [1, 0]
                && !tileHashes(report).isEmpty
        }, debug.label)
        let before = tileHashes(json(debug.label))
        app.buttons["force-rerender"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            report["rasterIdle"] as? Bool == true
                && tileHashes(report) == before
                && ints(report, "inkBits") == [1, 0]
                && number(report, "strokeX") == 80
        }, debug.label)
    }

    func testRestingPalmDoesNotFailSelect() {
        let app = launchSelect("select-palm")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["replayDone"] as? Bool == true
                && number(report, "selected") == 1
                && (report["selectGate"] as? String) == "ignored,began|began,ignored"
        }, debug.label)
    }

    func testLassoOnADensePageStaysFast() {
        let app = launchSelect("lasso-dense")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["replayDone"] as? Bool == true && number(report, "elementCount") >= 2000
        }, debug.label)
        let ms = number(json(debug.label), "lassoMs")
        XCTAssertGreaterThanOrEqual(ms, 0, debug.label)
        XCTAssertLessThan(ms, 80, debug.label)
    }

    private func launchSelect(_ name: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwReplay", name, "-xwStabilizer", "off"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            let ready = number(report, "tilesReady")
            return report["settled"] as? Bool == true && ready > 0 && strokes(report) == [0]
        }, debug.label)
        XCTAssertTrue(app.buttons["run-replay"].waitForExistence(timeout: 5), debug.label)
        return app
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

private func ints(_ object: [String: Any], _ key: String) -> [Int] {
    (object[key] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
}

private func tileHashes(_ object: [String: Any]) -> [String: String] {
    object["tileHashes"] as? [String: String] ?? [:]
}

private func strokes(_ object: [String: Any]) -> [Int] {
    (object["strokes"] as? [Int]) ?? (object["strokes"] as? [NSNumber])?.map(\.intValue) ?? []
}
