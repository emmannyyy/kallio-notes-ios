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

        scroll.pinch(withScale: 1.8, velocity: 1)
        let settled = NSPredicate { _, _ in
            let report = json(debug.label)
            return report["settled"] as? Bool == true
        }
        expectation(for: settled, evaluatedWith: nil)
        waitForExpectations(timeout: 5)

        let report = json(debug.label)
        let zoom = number(report, "zoom")
        let screen = number(report, "screenScale")
        let tileScale = number(report, "tileScale")
        XCTAssertEqual(tileScale, zoom * screen, accuracy: 0.01)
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
