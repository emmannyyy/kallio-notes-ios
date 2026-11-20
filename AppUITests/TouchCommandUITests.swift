import XCTest

/// M4f: two- and three-finger commands, and inserting a bundled image.
final class TouchCommandUITests: XCTestCase {
    func testTwoFingerTapUndoes() {
        let app = launchTouch("touch-undo")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["replayDone"] as? Bool == true && strokes(report) == [0]
        }, debug.label)
    }

    func testThreeFingerTapRedoes() {
        let app = launchTouch("touch-redo")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["replayDone"] as? Bool == true && strokes(report) == [1]
        }, debug.label)
    }

    func testThreeFingerSwipeLeftUndoes() {
        let app = launchTouch("touch-swipe")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["replayDone"] as? Bool == true && strokes(report) == [0]
        }, debug.label)
    }

    func testPinchInCopiesAndPinchOutPastes() {
        let app = launchTouch("touch-pinch")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["replayDone"] as? Bool == true && strokes(report) == [2]
        }, debug.label)
    }

    func testSlidingPalmDoesNotUndo() {
        let app = launchTouch("touch-palm-swipe")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["replayDone"] as? Bool == true && strokes(report) == [1]
        }, debug.label)
    }

    func testThreeFingerHoldDoesNotRestoreAStaleZoom() {
        let app = launchTouch("touch-hold-zoom")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["replayDone"] as? Bool == true && number(report, "scriptZoom") > 1.2 && number(report, "scriptZoom") < 1.7
        }, debug.label)
    }

    func testInsertedPhotoHonoursOrientationAndCapsTheLongEdge() {
        let app = launchTouch("insert-normalized")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["replayDone"] as? Bool == true
                && number(report, "imagePixelW") == 8
                && number(report, "imagePixelH") == 2400
                && number(report, "imageBytes") > 32
                && number(report, "imageBytes") < 2_000_000
                && number(report, "imageCount") == 1
        }, debug.label)
    }

    func testInsertBundledImageAtTheViewCentre() {
        let app = launchTouch("insert-image")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["replayDone"] as? Bool == true
                && number(report, "imageCount") == 1
                && number(report, "selected") == 1
        }, debug.label)
        let report = json(debug.label)
        XCTAssertEqual(number(report, "imageX"), number(report, "viewX"), accuracy: 1, debug.label)
        XCTAssertEqual(number(report, "imageY"), number(report, "viewY"), accuracy: 1, debug.label)
    }

    private func launchTouch(_ name: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwReplay", name, "-xwStabilizer", "off"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            report["settled"] as? Bool == true && number(report, "tilesReady") > 0
        }, debug.label)
        XCTAssertTrue(app.buttons["run-replay"].waitForExistence(timeout: 5), debug.label)
        return app
    }

    private func waitUntil(
        _ debug: XCUIElement,
        timeout: TimeInterval = 15,
        _ match: @escaping ([String: Any]) -> Bool
    ) -> Bool {
        let predicate = NSPredicate { _, _ in match(json(debug.label)) }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}

private func json(_ raw: String) -> [String: Any] {
    guard let data = raw.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
    return object
}

private func number(_ object: [String: Any], _ key: String) -> Double {
    (object[key] as? NSNumber)?.doubleValue ?? -1
}

private func strokes(_ object: [String: Any]) -> [Int] {
    (object["strokes"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
}
