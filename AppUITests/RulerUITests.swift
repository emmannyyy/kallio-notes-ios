import XCTest

/// SHP-10: the ruler is anchored to the screen. It stays where it is through everything that used to
/// lose it, and the Pencil draws along it without moving it.
final class RulerUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    func testTheRulerStaysPutThroughZoomScrollPagesAndRotation() {
        let (app, debug) = QAHelpers.launchCanvas()
        turnRulerOn(app, debug)
        let first = pose(debug)

        // One finger on the body moves it and does not turn it.
        let start = point(app, first.x - 150, first.y)
        start.press(forDuration: 0.05, thenDragTo: point(app, first.x - 150 + 20, first.y + 330))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { abs(QAHelpers.number($0, "rulerCY") - (first.y + 330)) < 12 }, debug.label)
        let dragged = pose(debug)
        XCTAssertEqual(dragged.x, first.x + 20, accuracy: 12)
        XCTAssertEqual(dragged.angle, 0, accuracy: 0.5)

        // Two fingers turn it.
        let ruler = app.descendants(matching: .any)["ruler-overlay"]
        XCTAssertTrue(ruler.waitForExistence(timeout: 5))
        ruler.rotate(.pi / 6, withVelocity: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { abs(QAHelpers.number($0, "rulerAngle")) > 10 }, debug.label)
        let kept = pose(debug)

        let scroll = app.scrollViews["document-scroll"]
        let zoom = QAHelpers.number(QAHelpers.json(debug.label), "zoom")
        scroll.pinch(withScale: 1.6, velocity: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.number($0, "zoom") > zoom * 1.1 }, debug.label)
        assertUnmoved(debug, kept, "after zooming in")
        scroll.pinch(withScale: 0.6, velocity: -1)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.settledReady($0) }, debug.label)
        assertUnmoved(debug, kept, "after zooming out")

        openFileItem(app, "Insert page after")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0).count == 2 }, debug.label)
        assertUnmoved(debug, kept, "after adding a page")

        scroll.swipeUp()
        assertUnmoved(debug, kept, "after scrolling down")
        scroll.swipeDown()
        assertUnmoved(debug, kept, "after scrolling back")

        app.buttons["undo"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0).count == 1 }, debug.label)
        assertUnmoved(debug, kept, "after undoing the page")

        app.buttons["toolbar-pages"].tap()
        assertUnmoved(debug, kept, "with the sidebar open")
        app.buttons["toolbar-pages"].tap()

        let portrait = app.frame.size
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(QAHelpers.waitUntil(debug) { abs(QAHelpers.number($0, "rulerCY") - kept.y) > 20 }, debug.label)
        let turned = pose(debug)
        let landscape = app.frame.size
        XCTAssertTrue(turned.on && turned.visible, debug.label)
        XCTAssertEqual(turned.angle, kept.angle, accuracy: 0.5)
        XCTAssertEqual(turned.x / Double(landscape.width), kept.x / Double(portrait.width), accuracy: 0.02)

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(QAHelpers.waitUntil(debug) { abs(QAHelpers.number($0, "rulerCY") - kept.y) <= 1 }, debug.label)
        assertUnmoved(debug, kept, "after rotating back")
    }

    func testAPencilStrokeStartingOnTheRulerDrawsALockedLineAndLeavesTheRuler() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplay", "ruler-body"])
        turnRulerOn(app, debug)
        let kept = pose(debug)
        app.buttons["run-replay"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { QAHelpers.strokeFacts($0).count == 1 }, debug.label)
        let report = QAHelpers.json(debug.label)
        let line = QAHelpers.strokeFacts(report)[0]
        XCTAssertEqual(QAHelpers.intValue(line, "points"), 2)
        XCTAssertEqual(QAHelpers.number(line, "y0"), QAHelpers.number(line, "y1"), accuracy: 0.05)
        // The top edge, half the 2 pt pen width outside the body.
        XCTAssertEqual(QAHelpers.number(line, "y0"), QAHelpers.number(report, "rulerY") - 1, accuracy: 0.05)
        assertUnmoved(debug, kept, "after the stroke")
    }

    func testTheButtonShowsTheTruthAfterAPageChangeAndPutsTheRulerAway() {
        let (app, debug) = QAHelpers.launchCanvas()
        turnRulerOn(app, debug)
        openFileItem(app, "Insert page after")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0).count == 2 }, debug.label)
        XCTAssertTrue(pose(debug).visible, debug.label)
        app.buttons["more-tools"].tap()
        let button = app.buttons["tool-ruler"]
        XCTAssertTrue(button.waitForExistence(timeout: 4))
        XCTAssertEqual(button.value as? String, "on")
        button.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["rulerOn"] as? Bool == false }, debug.label)
        XCTAssertFalse(pose(debug).visible)
    }

    private struct Pose {
        var on: Bool
        var visible: Bool
        var x: Double
        var y: Double
        var angle: Double
    }

    private func pose(_ debug: XCUIElement) -> Pose {
        let report = QAHelpers.json(debug.label)
        return Pose(
            on: report["rulerOn"] as? Bool ?? false,
            visible: report["rulerVisible"] as? Bool ?? false,
            x: QAHelpers.number(report, "rulerCX"),
            y: QAHelpers.number(report, "rulerCY"),
            angle: QAHelpers.number(report, "rulerAngle")
        )
    }

    private func assertUnmoved(_ debug: XCUIElement, _ kept: Pose, _ step: String) {
        let now = pose(debug)
        XCTAssertTrue(now.on && now.visible, "\(step): \(debug.label)")
        XCTAssertEqual(now.x, kept.x, accuracy: 1, step)
        XCTAssertEqual(now.y, kept.y, accuracy: 1, step)
        XCTAssertEqual(now.angle, kept.angle, accuracy: 0.5, step)
    }

    private func turnRulerOn(_ app: XCUIApplication, _ debug: XCUIElement) {
        // The Ruler lives behind More tools (UI_SPEC §5).
        app.buttons["more-tools"].tap()
        XCTAssertTrue(app.buttons["tool-ruler"].waitForExistence(timeout: 4))
        app.buttons["tool-ruler"].tap()
        XCTAssertTrue(
            QAHelpers.waitUntil(debug) { $0["rulerOn"] as? Bool == true && $0["rulerVisible"] as? Bool == true },
            debug.label
        )
    }

    private func point(_ app: XCUIApplication, _ x: Double, _ y: Double) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    private func openFileItem(_ app: XCUIApplication, _ title: String) {
        app.buttons["tool-options"].tap()
        let button = app.buttons[title]
        if button.waitForExistence(timeout: 3) {
            button.tap()
        } else {
            XCTAssertTrue(app.menuItems[title].waitForExistence(timeout: 3), title)
            app.menuItems[title].tap()
        }
    }
}
