import XCTest

/// M1c: scroll to the last page, pinch, then read `xw-debug`.
final class CanvasShellTests: XCTestCase {
    func testScrollZoomAndTiles() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1"]
        app.launch()

        let indicator = app.staticTexts["page-indicator"]
        XCTAssertTrue(indicator.waitForExistence(timeout: 20))
        XCTAssertEqual(indicator.label, "1 / 5")

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 5))
        let before = json(debug.label)
        let repaints = number(before, "fullRepaints")

        let scroll = app.scrollViews["document-scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)

        let afterScroll = json(debug.label)
        XCTAssertEqual(number(afterScroll, "fullRepaints"), repaints)

        for _ in 0..<24 {
            if indicator.label == "5 / 5" { break }
            scroll.swipeUp()
        }
        XCTAssertEqual(indicator.label, "5 / 5")

        let idle = NSPredicate { _, _ in
            json(debug.label)["settled"] as? Bool == true
        }
        expectation(for: idle, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
        let zoomBefore = number(json(debug.label), "zoom")
        scroll.pinch(withScale: 2, velocity: 0.6)
        let settled = NSPredicate { _, _ in
            let report = json(debug.label)
            guard report["settled"] as? Bool == true else { return false }
            let zoom = number(report, "zoom")
            let tileScale = number(report, "tileScale")
            let minScale = number(report, "imageScaleMin")
            let maxScale = number(report, "imageScaleMax")
            return zoom > zoomBefore + 0.02
                && number(report, "tilesReady") > 0
                && abs(minScale - tileScale) < 0.05
                && abs(maxScale - tileScale) < 0.05
        }
        expectation(for: settled, evaluatedWith: nil)
        waitForExpectations(timeout: 15)

        let report = json(debug.label)
        let zoom = number(report, "zoom")
        let screen = number(report, "screenScale")
        let tileScale = number(report, "tileScale")
        XCTAssertGreaterThan(zoom, zoomBefore + 0.02, debug.label)
        XCTAssertEqual(tileScale, zoom * screen, accuracy: 0.01)
        XCTAssertEqual(number(report, "imageScaleMin"), tileScale, accuracy: 0.05)
        XCTAssertEqual(number(report, "imageScaleMax"), tileScale, accuracy: 0.05)
        XCTAssertGreaterThan(number(report, "tilesReady"), 0)
        XCTAssertLessThanOrEqual(Int(number(report, "tileCount")), Int(number(report, "tileLimit")))
        XCTAssertEqual(number(report, "fullRepaints"), repaints)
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
