import XCTest

/// M1d: finger drawing, undo/redo, and replay counters.
final class InkTests: XCTestCase {
    func testFingerDrawUndoRedo() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1"]
        app.launch()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug) { report in
            report["settled"] as? Bool == true && number(report, "tilesReady") > 0
        })

        let finger = app.buttons["finger-draws"]
        XCTAssertTrue(finger.waitForExistence(timeout: 5))
        finger.tap()
        XCTAssertTrue(waitUntil(debug) { $0["fingerDraws"] as? Bool == true })

        let scroll = app.scrollViews["document-scroll"]
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.32))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.38))
        start.press(forDuration: 0.05, thenDragTo: end)

        XCTAssertTrue(waitUntil(debug) { strokes($0) == [1] }, debug.label)
        app.buttons["undo"].tap()
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [0] }, debug.label)
        app.buttons["redo"].tap()
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [1] }, debug.label)
    }

    func testLongStrokeReplayStaysIncremental() {
        let app = launchReplay("long-stroke")
        let debug = app.staticTexts["xw-debug"]
        let before = json(debug.label)
        let repaints = number(before, "fullRepaints")
        let commits = number(before, "incrementalCommits")
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 120) { report in
            report["replayDone"] as? Bool == true && number(report, "incrementalCommits") >= commits + 1
        }, debug.label)
        let report = json(debug.label)
        XCTAssertLessThanOrEqual(number(report, "wetFullRedraws"), 1, debug.label)
        XCTAssertGreaterThan(number(report, "wetTailDraws"), 100, debug.label)
        XCTAssertEqual(number(report, "incrementalCommits"), commits + 1, accuracy: 0.1, debug.label)
        XCTAssertEqual(number(report, "fullRepaints"), repaints, accuracy: 0.1, debug.label)
        XCTAssertGreaterThan(number(report, "lastCommitTiles"), 0, debug.label)
        let line = String(
            format: "wetDraw n=%.0f mean=%.3f p50=%.3f p95=%.3f max=%.3f tiles=%.0f tail=%.0f",
            number(report, "wetDrawCount"),
            number(report, "wetDrawMean"),
            number(report, "wetDrawP50"),
            number(report, "wetDrawP95"),
            number(report, "wetDrawMax"),
            number(report, "lastCommitTiles"),
            number(report, "wetTailDraws")
        )
        NSLog("WETLAT %@", line)
        let url = URL(fileURLWithPath: "/Users/emmanuel/Desktop/All Repos/xournal-ios/build/wet-latency.txt")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? line.write(to: url, atomically: true, encoding: .utf8)
    }

    func testTwentyStrokesDoNotRerenderTiles() {
        let app = launchReplay("twenty")
        let debug = app.staticTexts["xw-debug"]
        let before = json(debug.label)
        let commits = number(before, "incrementalCommits")
        let renders = number(before, "tileRenders")
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 90) { report in
            report["replayDone"] as? Bool == true
        }, debug.label)
        let report = json(debug.label)
        XCTAssertEqual(number(report, "incrementalCommits"), commits + 20, accuracy: 0.1, debug.label)
        XCTAssertEqual(number(report, "tileRenders"), renders, accuracy: 0.1, debug.label)
    }

    func testScrolledFingerDrawLandsOnTheVisiblePage() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug) { report in
            report["settled"] as? Bool == true && number(report, "tilesReady") > 0
        })

        let scroll = app.scrollViews["document-scroll"]
        let top = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        let bottom = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        var swipes = 0
        while number(json(debug.label), "page") < 3 && swipes < 6 {
            bottom.press(forDuration: 0.01, thenDragTo: top)
            swipes += 1
            _ = waitUntil(debug, timeout: 4) { report in
                report["settled"] as? Bool == true
            }
        }
        XCTAssertGreaterThanOrEqual(number(json(debug.label), "page"), 3, debug.label)

        let finger = app.buttons["finger-draws"]
        XCTAssertTrue(finger.waitForExistence(timeout: 5))
        finger.tap()
        XCTAssertTrue(waitUntil(debug) { $0["fingerDraws"] as? Bool == true })

        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.42))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)

        XCTAssertTrue(waitUntil(debug) { report in
            intValue(report, "lastStrokePage") == Int(number(report, "page")) - 1
        }, debug.label)
        let report = json(debug.label)
        let x = number(report, "lastStrokeX")
        let y = number(report, "lastStrokeY")
        XCTAssertGreaterThanOrEqual(x, number(report, "visibleMinX") - 4, debug.label)
        XCTAssertLessThanOrEqual(x, number(report, "visibleMaxX") + 4, debug.label)
        XCTAssertGreaterThanOrEqual(y, number(report, "visibleMinY") - 4, debug.label)
        XCTAssertLessThanOrEqual(y, number(report, "visibleMaxY") + 4, debug.label)
        let xml = report["lastStrokeXML"] as? String ?? ""
        XCTAssertTrue(xml.contains("<stroke"), debug.label)
    }

    func testUndoThenShortStrokeMatchesFullRender() {
        let app = launchReplay("long-stroke")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 120) { report in
            report["replayDone"] as? Bool == true
        }, debug.label)
        let epoch = number(json(debug.label), "tileEpoch")
        app.buttons["ghost-check"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 40) { report in
            report["rasterIdle"] as? Bool == true && number(report, "tileEpoch") > epoch
        }, debug.label)
        let before = json(debug.label)["tileHashes"] as? [String: String] ?? [:]
        XCTAssertFalse(before.isEmpty, debug.label)
        let after = number(json(debug.label), "tileEpoch")
        let ready = number(json(debug.label), "tilesReady")
        app.buttons["force-rerender"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 40) { report in
            number(report, "tileEpoch") >= after + ready && report["settled"] as? Bool == true
        }, debug.label)
        let rerendered = json(debug.label)["tileHashes"] as? [String: String] ?? [:]
        XCTAssertEqual(rerendered, before, debug.label)
    }

    func testShadingReplayRecordsTheMeter() {
        let app = launchReplay("shading")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 150) { report in
            report["replayDone"] as? Bool == true && number(report, "wetTailDraws") > 100
        }, debug.label)
        let report = json(debug.label)
        NSLog(
            "SHADELAT n=%.0f mean=%.3f p50=%.3f p95=%.3f max=%.3f",
            number(report, "wetDrawCount"),
            number(report, "wetDrawMean"),
            number(report, "wetDrawP50"),
            number(report, "wetDrawP95"),
            number(report, "wetDrawMax")
        )
    }

    func testFountainSavesAWidthListAndBallSavesOne() {
        let fountain = launchReplay("pressure", extra: ["-xwPenType", "fountain", "-xwStabilizer", "off"])
        let debug = fountain.staticTexts["xw-debug"]
        fountain.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 30) { $0["replayDone"] as? Bool == true }, debug.label)
        let fountainWidths = widths(json(debug.label)["lastStrokeXML"] as? String ?? "")
        XCTAssertGreaterThan(fountainWidths.count, 1, debug.label)
        let nominal = fountainWidths[0]
        for width in fountainWidths.dropFirst() {
            XCTAssertGreaterThanOrEqual(width, nominal * 0.35)
            XCTAssertLessThanOrEqual(width, nominal * 1.35)
        }

        let ball = launchReplay("pressure", extra: ["-xwPenType", "ball", "-xwStabilizer", "off"])
        let ballDebug = ball.staticTexts["xw-debug"]
        ball.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(ballDebug, timeout: 30) { $0["replayDone"] as? Bool == true }, ballDebug.label)
        let ballWidths = widths(json(ballDebug.label)["lastStrokeXML"] as? String ?? "")
        XCTAssertEqual(ballWidths.count, 1, ballDebug.label)
    }

    func testPalmRollbackRestoresTheOffset() {
        let app = launchReplay("palm-rollback")
        let debug = app.staticTexts["xw-debug"]
        let beforeOffset = number(json(debug.label), "offsetY")
        let beforeStrokes = strokes(json(debug.label)).reduce(0, +)
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            report["replayDone"] as? Bool == true
        }, debug.label)
        let report = json(debug.label)
        XCTAssertEqual(number(report, "offsetY"), beforeOffset, accuracy: 1, debug.label)
        XCTAssertEqual(strokes(report).reduce(0, +), beforeStrokes + 1, debug.label)
    }

    func testPenSeenFingerPansAndDoesNotDraw() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwPenSeen", "1"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug) { report in
            report["settled"] as? Bool == true && report["penSeen"] as? Bool == true && report["fingerDraws"] as? Bool == false
        })
        let before = strokes(json(debug.label))
        let beforeOffset = number(json(debug.label), "offsetY")
        let scroll = app.scrollViews["document-scroll"]
        let spot = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        spot.hover()
        let bottom = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        let top = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        bottom.press(forDuration: 0.01, thenDragTo: top)
        XCTAssertTrue(waitUntil(debug, timeout: 8) { report in
            strokes(report) == before && abs(number(report, "offsetY") - beforeOffset) > 12
        }, debug.label)
    }

    func testStabilizerSurvivesRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        app.buttons["tool-options"].tap()
        let strong = app.buttons["Stabiliser strong"]
        let menu = app.menuItems["Stabiliser strong"]
        if strong.waitForExistence(timeout: 3) {
            strong.tap()
        } else {
            XCTAssertTrue(menu.waitForExistence(timeout: 3))
            menu.tap()
        }
        XCTAssertTrue(waitUntil(debug) { $0["stabilizer"] as? String == "strong" }, debug.label)
        app.terminate()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwKeepPrefs", "1"]
        app.launch()
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug) { $0["stabilizer"] as? String == "strong" }, debug.label)
    }

    func testHighlighterAppendMatchesFullRender() {
        let app = launchReplay("highlighter")
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 60) { report in
            report["replayDone"] as? Bool == true && number(report, "incrementalCommits") >= 1
        }, debug.label)
        let appended = json(debug.label)
        let beforeHashes = appended["tileHashes"] as? [String: String] ?? [:]
        XCTAssertFalse(beforeHashes.isEmpty, debug.label)
        XCTAssertTrue(beforeHashes.values.contains { $0 != "0" }, debug.label)
        let epoch = number(appended, "tileEpoch")
        let ready = number(appended, "tilesReady")
        app.buttons["force-rerender"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 40) { report in
            number(report, "tileEpoch") >= epoch + ready && report["settled"] as? Bool == true
        }, debug.label)
        let rerendered = json(debug.label)["tileHashes"] as? [String: String] ?? [:]
        XCTAssertEqual(rerendered, beforeHashes, debug.label)
    }

    func testEstimatedForceRewritesBakedWidths() {
        let app = launchReplay("estimate-force", extra: ["-xwPenType", "fountain", "-xwStabilizer", "off"])
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            report["replayDone"] as? Bool == true && number(report, "estimatesApplied") > 60
        }, debug.label)
        let report = json(debug.label)
        XCTAssertGreaterThan(number(report, "estimatesRemembered"), 60, debug.label)
        XCTAssertGreaterThan(number(report, "estimatesReceived"), 60, debug.label)
        XCTAssertEqual(number(report, "lastStrokeX"), 40, accuracy: 0.01, debug.label)
        XCTAssertGreaterThan(number(report, "lastStrokeMinWidth"), 1.8, debug.label)
    }

    func testStrongStabiliserTailDoesNotReverse() {
        let app = launchReplay("strong-tail", extra: ["-xwStabilizer", "strong"])
        let debug = app.staticTexts["xw-debug"]
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            report["replayDone"] as? Bool == true && number(report, "wetTailDraws") > 8
        }, debug.label)
        let report = json(debug.label)
        XCTAssertEqual(number(report, "wetTailReversals"), 0, debug.label)
        XCTAssertEqual(report["stabilizer"] as? String, "strong", debug.label)
    }

    func testPenDownDuringAGlideSettlesThePage() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwReplay", "glide", "-xwStabilizer", "off"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["new-from-pdf"].waitForExistence(timeout: 5))
        app.buttons["new-from-pdf"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            number(report, "pageCount") == 3 && report["settled"] as? Bool == true && number(report, "tilesReady") > 0
        }, debug.label)
        app.buttons["force-rerender"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            report["settled"] as? Bool == true && report["rasterIdle"] as? Bool == true
                && (report["tileHashes"] as? [String: String])?.isEmpty == false
        }, debug.label)
        let before = json(debug.label)["tileHashes"] as? [String: String] ?? [:]
        let strokesBefore = strokes(json(debug.label)).reduce(0, +)
        let scroll = app.scrollViews["document-scroll"]
        let bottom = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82))
        let top = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        bottom.press(forDuration: 0.01, thenDragTo: top)
        app.buttons["run-replay"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 6) { report in
            guard report["replayDone"] as? Bool == true, report["settled"] as? Bool == true else { return false }
            guard strokes(report).reduce(0, +) == strokesBefore + 1 else { return false }
            let after = report["tileHashes"] as? [String: String] ?? [:]
            return after != before && !after.isEmpty
        }, debug.label)
    }

    private func launchReplay(_ name: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwReplay", name] + extra
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            let ready = number(report, "tilesReady")
            let count = number(report, "tileCount")
            return report["settled"] as? Bool == true && ready > 0 && ready == count
        }, debug.label)
        XCTAssertTrue(app.buttons["run-replay"].waitForExistence(timeout: 5), debug.label)
        return app
    }

    private func waitUntil(_ debug: XCUIElement, timeout: TimeInterval = 15, _ match: @escaping ([String: Any]) -> Bool) -> Bool {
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

private func widths(_ xml: String) -> [Double] {
    guard let start = xml.range(of: "width=\"") else { return [] }
    let rest = xml[start.upperBound...]
    guard let end = rest.firstIndex(of: "\"") else { return [] }
    return rest[..<end].split(separator: " ").compactMap { Double($0) }
}

private func intValue(_ object: [String: Any], _ key: String) -> Int {
    (object[key] as? NSNumber)?.intValue ?? -1
}

private func strokes(_ object: [String: Any]) -> [Int] {
    (object["strokes"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
}
