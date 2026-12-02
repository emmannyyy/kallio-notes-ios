import XCTest

/// M4a: eraser split, whole-stroke, squiggle, and dirty-tile renders.
final class EraserTests: XCTestCase {
    func testStandardEraserSplitsAStrokeAndUndoRestoresIt() {
        let app = launchErase("erase-split")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["tool-eraser"].tap()
        if !app.buttons["eraser-standard"].waitForExistence(timeout: 1) {
            app.buttons["tool-eraser"].tap()
        }
        app.buttons["eraser-standard"].tap()
        XCTAssertTrue(waitUntil(debug) { report in
            report["tool"] as? String == "eraser" && report["eraserMode"] as? String == "standard"
        }, debug.label)
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            report["replayDone"] as? Bool == true && strokes(report) == [2]
        }, debug.label)
        let depth = number(json(debug.label), "undoDepth")
        app.buttons["undo"].tap()
        XCTAssertTrue(waitUntil(debug) { report in
            strokes(report) == [1] && number(report, "undoDepth") == depth - 1
        }, debug.label)
    }

    func testWholeStrokeEraserRemovesTheStrokeAndUndoRestoresIt() {
        let app = launchErase("erase-split")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["tool-eraser"].tap()
        if !app.buttons["eraser-stroke"].waitForExistence(timeout: 1) {
            app.buttons["tool-eraser"].tap()
        }
        app.buttons["eraser-stroke"].tap()
        XCTAssertTrue(waitUntil(debug) { report in
            report["eraserMode"] as? String == "stroke"
        }, debug.label)
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            report["replayDone"] as? Bool == true && strokes(report) == [0]
        }, debug.label)
        app.buttons["undo"].tap()
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [1] }, debug.label)
    }

    func testSquiggleErasesBothStrokesAndOneUndoBringsThemBack() {
        let app = launchErase("erase-squiggle")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 40) { report in
            report["replayDone"] as? Bool == true && strokes(report) == [0]
        }, debug.label)
        let depth = number(json(debug.label), "undoDepth")
        XCTAssertGreaterThanOrEqual(depth, 3, debug.label)
        app.buttons["undo"].tap()
        XCTAssertTrue(waitUntil(debug) { report in
            strokes(report) == [2] && number(report, "undoDepth") == depth - 1
        }, debug.label)
    }

    func testDenseEraserRepaintsOnlyTheAffectedTiles() {
        let app = launchErase("erase-dense")
        let debug = app.staticTexts["xw-debug"]
        let before = json(debug.label)
        let renders = number(before, "tileRenders")
        let repaints = number(before, "fullRepaints")
        let tileCount = number(before, "tileCount")
        app.buttons["tool-eraser"].tap()
        if !app.buttons["eraser-stroke"].waitForExistence(timeout: 1) {
            app.buttons["tool-eraser"].tap()
        }
        app.buttons["eraser-stroke"].tap()
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 40) { report in
            report["replayDone"] as? Bool == true && strokes(report) == [0]
        }, debug.label)
        let report = json(debug.label)
        let delta = number(report, "tileRenders") - renders
        XCTAssertGreaterThan(delta, 0, debug.label)
        XCTAssertLessThanOrEqual(delta, 8, debug.label)
        XCTAssertLessThan(delta, tileCount, debug.label)
        XCTAssertEqual(number(report, "fullRepaints"), repaints, accuracy: 0.1, debug.label)
        let depth = number(report, "undoDepth")
        app.buttons["undo"].tap()
        XCTAssertTrue(waitUntil(debug) { report in
            strokes(report) == [16] && number(report, "undoDepth") == depth - 1
        }, debug.label)
    }

    private func launchErase(_ name: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwReplay", name, "-xwStabilizer", "off"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            let ready = number(report, "tilesReady")
            let count = number(report, "tileCount")
            return report["settled"] as? Bool == true && ready > 0 && ready == count && strokes(report) == [0]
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

private func strokes(_ object: [String: Any]) -> [Int] {
    (object["strokes"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
}
