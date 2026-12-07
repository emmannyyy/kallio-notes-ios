import XCTest

/// Phase 2 QA coverage for Shapes, Highlighter modes/stabiliser, and Mouse/Trackpad ink.
/// Covers: SHP-01, SHP-02, SHP-04, SHP-05, SHP-06, SHP-07, SHP-08, PEN-06, PEN-08, HLT-03, HLT-05, HLT-06.
final class QAShapesAndInkTests: XCTestCase {
    // MARK: - SHP-01, SHP-02, SHP-04, SHP-05

    func testSHP01_SHP02_SHP04_SHP05_AllGeometricShapesCommitExpectedGeometry() {
        let (app, debug) = QAHelpers.launchCanvas()
        QAHelpers.enableFingerDraws(app, debug: debug)

        // SHP-01: Straight line (2 points)
        selectShape(app, named: "Line")
        QAHelpers.dragCanvas(app, from: CGVector(dx: 0.25, dy: 0.48), to: CGVector(dx: 0.65, dy: 0.52))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 1 }, debug.label)
        let lineFact = QAHelpers.strokeFacts(QAHelpers.json(debug.label))[0]
        XCTAssertEqual(QAHelpers.intValue(lineFact, "points"), 2, "SHP-01 Line should have 2 points: \(lineFact)")
        XCTAssertFalse((lineFact["width"] as? String ?? "").contains(" "), "Line width should be constant")

        // SHP-02: Single-headed Arrow (5 points) and Double arrow (8 points)
        selectShape(app, named: "Arrow")
        QAHelpers.dragCanvas(app, from: CGVector(dx: 0.25, dy: 0.56), to: CGVector(dx: 0.65, dy: 0.58))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 2 }, debug.label)
        let arrowFact = QAHelpers.strokeFacts(QAHelpers.json(debug.label))[1]
        XCTAssertEqual(QAHelpers.intValue(arrowFact, "points"), 5, "SHP-02 Arrow should have 5 points: \(arrowFact)")

        selectShape(app, named: "Double arrow")
        QAHelpers.dragCanvas(app, from: CGVector(dx: 0.25, dy: 0.62), to: CGVector(dx: 0.65, dy: 0.64))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 3 }, debug.label)
        let dblFact = QAHelpers.strokeFacts(QAHelpers.json(debug.label))[2]
        XCTAssertEqual(QAHelpers.intValue(dblFact, "points"), 8, "SHP-02 Double arrow should have 8 points: \(dblFact)")

        // SHP-04: Ellipse (73 closed points) and Circle (73 closed points with equal rx/ry)
        selectShape(app, named: "Ellipse")
        QAHelpers.dragCanvas(app, from: CGVector(dx: 0.25, dy: 0.68), to: CGVector(dx: 0.60, dy: 0.76))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 4 }, debug.label)
        let ellipseFact = QAHelpers.strokeFacts(QAHelpers.json(debug.label))[3]
        XCTAssertEqual(QAHelpers.intValue(ellipseFact, "points"), 73, "SHP-04 Ellipse should have 73 points")
        XCTAssertEqual(QAHelpers.number(ellipseFact, "x0"), QAHelpers.number(ellipseFact, "x1"), accuracy: 0.1)
        XCTAssertEqual(QAHelpers.number(ellipseFact, "y0"), QAHelpers.number(ellipseFact, "y1"), accuracy: 0.1)

        selectShape(app, named: "Circle")
        QAHelpers.dragCanvas(app, from: CGVector(dx: 0.45, dy: 0.72), to: CGVector(dx: 0.58, dy: 0.75))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 5 }, debug.label)
        let circleFact = QAHelpers.strokeFacts(QAHelpers.json(debug.label))[4]
        XCTAssertEqual(QAHelpers.intValue(circleFact, "points"), 73, "SHP-04 Circle should have 73 points")
        let cw = QAHelpers.number(circleFact, "maxX") - QAHelpers.number(circleFact, "minX")
        let ch = QAHelpers.number(circleFact, "maxY") - QAHelpers.number(circleFact, "minY")
        XCTAssertEqual(cw, ch, accuracy: 2.0, "SHP-04 Circle width and height should match")

        // SHP-05: Coordinate system / Axes (9 points)
        selectShape(app, named: "Coordinate system")
        QAHelpers.dragCanvas(app, from: CGVector(dx: 0.25, dy: 0.78), to: CGVector(dx: 0.60, dy: 0.88))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 6 }, debug.label)
        let axesFact = QAHelpers.strokeFacts(QAHelpers.json(debug.label))[5]
        XCTAssertEqual(QAHelpers.intValue(axesFact, "points"), 9, "SHP-05 Axes should have 9 points: \(axesFact)")
    }

    // MARK: - SHP-06 (Spline)

    func testSHP06_SplineTapPointsAndFinishCommitsCurve() {
        let (app, debug) = QAHelpers.launchCanvas()
        QAHelpers.enableFingerDraws(app, debug: debug)
        selectShape(app, named: "Spline")

        // Tap three control points >350ms apart, then tap the final point again to finish.
        QAHelpers.tapPage(app, debug, x: 100, y: 120)
        usleep(450_000)
        QAHelpers.tapPage(app, debug, x: 220, y: 190)
        usleep(450_000)
        QAHelpers.tapPage(app, debug, x: 340, y: 120)
        usleep(450_000)
        QAHelpers.tapPage(app, debug, x: 340, y: 120)

        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 10) { QAHelpers.strokeFacts($0).count == 1 }, debug.label)
        guard let fact = QAHelpers.strokeFacts(QAHelpers.json(debug.label)).first else {
            XCTFail("Missing spline stroke fact")
            return
        }
        XCTAssertGreaterThanOrEqual(QAHelpers.intValue(fact, "points"), 30, "SHP-06 Spline should be subdivided curve")
    }

    func testSHP06_SplineReturnKeyCommitsCurve() {
        let (app, debug) = QAHelpers.launchCanvas()
        QAHelpers.enableFingerDraws(app, debug: debug)
        selectShape(app, named: "Spline")

        QAHelpers.tapPage(app, debug, x: 100, y: 120)
        usleep(450_000)
        QAHelpers.tapPage(app, debug, x: 220, y: 190)
        usleep(450_000)
        QAHelpers.tapPage(app, debug, x: 340, y: 120)
        usleep(450_000)
        QAHelpers.pressSystemKey(app, .returnKey)

        XCTAssertTrue(
            QAHelpers.waitUntil(debug, timeout: 6) { QAHelpers.strokeFacts($0).count == 1 },
            "SHP-06: Hardware Return key must commit an in-progress spline: \(debug.label)"
        )
    }

    func testSHP06_SplineEscapeCancelsAndToolSwitchCommits() {
        let (app, debug) = QAHelpers.launchCanvas()
        QAHelpers.enableFingerDraws(app, debug: debug)
        selectShape(app, named: "Spline")

        // Place 3 points, then press Escape -> SHP-06 says Escape cancels and discards the in-progress spline.
        QAHelpers.tapPage(app, debug, x: 100, y: 120)
        usleep(450_000)
        QAHelpers.tapPage(app, debug, x: 220, y: 190)
        usleep(450_000)
        QAHelpers.tapPage(app, debug, x: 340, y: 120)
        usleep(250_000)
        QAHelpers.pressSystemKey(app, .escape)
        usleep(250_000)
        XCTAssertEqual(QAHelpers.strokeFacts(QAHelpers.json(debug.label)).count, 0, "SHP-06: Escape must cancel an in-progress spline")

        // Place 3 points, then switch tool to Pen -> SHP-06 says switching tools commits the spline.
        QAHelpers.tapPage(app, debug, x: 100, y: 240)
        usleep(450_000)
        QAHelpers.tapPage(app, debug, x: 220, y: 310)
        usleep(450_000)
        QAHelpers.tapPage(app, debug, x: 340, y: 240)
        usleep(250_000)
        app.buttons["tool-pen"].tap()

        XCTAssertTrue(
            QAHelpers.waitUntil(debug, timeout: 4) { QAHelpers.strokeFacts($0).count == 1 },
            "SHP-06: switching tools must commit an in-progress spline"
        )
    }

    // MARK: - SHP-06 touch ways out (iPad without a keyboard)

    /// Three control points, each tap more than the 0.3 s double-tap window apart.
    private func placeThreeSplinePoints(_ app: XCUIApplication, _ debug: XCUIElement) {
        QAHelpers.tapPage(app, debug, x: 100, y: 120)
        usleep(450_000)
        QAHelpers.tapPage(app, debug, x: 220, y: 190)
        usleep(450_000)
        QAHelpers.tapPage(app, debug, x: 340, y: 120)
        usleep(450_000)
    }

    func testSHP06_SplineDonePillCommitsCurve() {
        let (app, debug) = QAHelpers.launchCanvas()
        QAHelpers.enableFingerDraws(app, debug: debug)
        selectShape(app, named: "Spline")
        placeThreeSplinePoints(app, debug)

        let done = app.buttons["spline-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 4), "A Done pill must appear while a spline is in progress")
        XCTAssertTrue(app.buttons["spline-cancel"].exists)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["splineActive"] as? Bool == true }, debug.label)
        done.tap()

        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 6) { report in
            QAHelpers.strokeFacts(report).count == 1
                && report["splineActive"] as? Bool == false
                && report["splineBarVisible"] as? Bool == false
        }, debug.label)
        let fact = QAHelpers.strokeFacts(QAHelpers.json(debug.label))[0]
        XCTAssertGreaterThanOrEqual(QAHelpers.intValue(fact, "points"), 30, "Done must commit the subdivided curve: \(fact)")
        XCTAssertFalse(app.buttons["spline-done"].exists, "The pill goes away once the curve is finished")
    }

    func testSHP06_SplineCancelPillDiscardsCurve() {
        let (app, debug) = QAHelpers.launchCanvas()
        QAHelpers.enableFingerDraws(app, debug: debug)
        selectShape(app, named: "Spline")
        placeThreeSplinePoints(app, debug)

        let cancel = app.buttons["spline-cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 4))
        cancel.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 6) { report in
            report["splineActive"] as? Bool == false && report["splineBarVisible"] as? Bool == false
        }, debug.label)
        usleep(400_000)
        XCTAssertEqual(QAHelpers.strokeFacts(QAHelpers.json(debug.label)).count, 0, "Cancel must discard the curve: \(debug.label)")

        // The tool is still Spline: the next taps start a fresh curve.
        XCTAssertEqual(QAHelpers.json(debug.label)["tool"] as? String, "shape")
        QAHelpers.tapPage(app, debug, x: 120, y: 300)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["splineActive"] as? Bool == true }, debug.label)
    }

    func testSHP06_SplineDoubleTapFinishesCurve() {
        let (app, debug) = QAHelpers.launchCanvas()
        QAHelpers.enableFingerDraws(app, debug: debug)
        selectShape(app, named: "Spline")
        QAHelpers.tapPage(app, debug, x: 100, y: 120)
        usleep(450_000)
        QAHelpers.tapPage(app, debug, x: 220, y: 190)
        usleep(450_000)
        // Double-tap at a new place: the first tap adds the point, the second finishes.
        let report = QAHelpers.json(debug.label)
        let zoom = QAHelpers.number(report, "zoom")
        let point = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: QAHelpers.number(report, "pageScreenX") + 340 * zoom,
            dy: QAHelpers.number(report, "pageScreenY") + 120 * zoom
        ))
        point.doubleTap()

        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 6) { report in
            QAHelpers.strokeFacts(report).count == 1 && report["splineActive"] as? Bool == false
        }, debug.label)
    }

    func testSHP06_SplinePickingAnotherShapeCommitsCurve() {
        let (app, debug) = QAHelpers.launchCanvas()
        QAHelpers.enableFingerDraws(app, debug: debug)
        selectShape(app, named: "Spline")
        placeThreeSplinePoints(app, debug)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["splineActive"] as? Bool == true }, debug.label)

        selectShape(app, named: "Line")
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 6) { report in
            QAHelpers.strokeFacts(report).count == 1 && report["splineActive"] as? Bool == false
        }, debug.label)
        XCTAssertFalse(app.buttons["spline-done"].exists)
    }

    // MARK: - SHP-07 (Shift constrain via DEBUG replay hook)

    func testSHP07_ShiftConstrainProducesSquareAnd15DegreeLine() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplayActions", "shape-constrain-rect,shape-constrain-line"])
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 1 }, debug.label)
        let rect = QAHelpers.strokeFacts(QAHelpers.json(debug.label))[0]
        let rw = QAHelpers.number(rect, "maxX") - QAHelpers.number(rect, "minX")
        let rh = QAHelpers.number(rect, "maxY") - QAHelpers.number(rect, "minY")
        XCTAssertEqual(rw, rh, accuracy: 0.5, "SHP-07 Shift-constrained rectangle must be a square: \(rect)")

        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 2)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 2 }, debug.label)
        let line = QAHelpers.strokeFacts(QAHelpers.json(debug.label))[1]
        let dx = QAHelpers.number(line, "x1") - QAHelpers.number(line, "x0")
        let dy = QAHelpers.number(line, "y1") - QAHelpers.number(line, "y0")
        let deg = atan2(dy, dx) * 180 / .pi
        let remainder = abs(deg.truncatingRemainder(dividingBy: 15))
        XCTAssertTrue(remainder < 0.5 || abs(remainder - 15) < 0.5, "SHP-07 Line angle \(deg)° must snap to 15° step")
    }

    // MARK: - SHP-08 / PEN-06 (Shape & Pen Fill)

    func testSHP08_PEN06_FillToggleFillsClosedShapesOnlyAndSavesFill() {
        let (app, debug) = QAHelpers.launchCanvas()
        QAHelpers.enableFingerDraws(app, debug: debug)
        app.buttons["tool-shapes"].tap()
        app.buttons["tool-shapes"].tap()
        XCTAssertTrue(app.buttons["Rectangle"].waitForExistence(timeout: 5))
        let fill = app.buttons["shape-fill"]
        XCTAssertTrue(fill.waitForExistence(timeout: 5), "SHP-08: Shapes options must expose a Fill toggle")
        XCTAssertFalse(app.sliders["fill-opacity"].exists, "The opacity slider shows only while Fill is on")
        fill.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "shapeFill") == 64 }, debug.label)
        let slider = app.sliders["fill-opacity"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5), "SHP-08: Fill opacity slider must appear when Fill is on")
        slider.adjust(toNormalizedSliderPosition: 1.0)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "shapeFill") >= 250 }, debug.label)
        slider.adjust(toNormalizedSliderPosition: 0.48)
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            let value = QAHelpers.intValue($0, "shapeFill")
            return value >= 100 && value <= 140
        }, debug.label)
        let alpha = QAHelpers.intValue(QAHelpers.json(debug.label), "shapeFill")

        // A closed shape (rectangle) takes the fill and saves it as the `fill` attribute.
        selectShape(app, named: "Rectangle")
        QAHelpers.dragCanvas(app, from: CGVector(dx: 0.28, dy: 0.50), to: CGVector(dx: 0.55, dy: 0.62))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 1 }, debug.label)
        XCTAssertEqual(QAHelpers.intValue(QAHelpers.strokeFacts(QAHelpers.json(debug.label))[0], "fill"), alpha)
        let rectXML = QAHelpers.json(debug.label)["lastStrokeXML"] as? String ?? ""
        XCTAssertTrue(rectXML.contains("fill=\"\(alpha)\""), "SHP-08: saved rectangle must carry fill=\"\(alpha)\": \(rectXML)")

        // Ellipse too.
        selectShape(app, named: "Ellipse")
        QAHelpers.dragCanvas(app, from: CGVector(dx: 0.30, dy: 0.66), to: CGVector(dx: 0.55, dy: 0.74))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 2 }, debug.label)
        XCTAssertEqual(QAHelpers.intValue(QAHelpers.strokeFacts(QAHelpers.json(debug.label))[1], "fill"), alpha)

        // Open shapes (line, arrow) never fill.
        selectShape(app, named: "Arrow")
        QAHelpers.dragCanvas(app, from: CGVector(dx: 0.28, dy: 0.80), to: CGVector(dx: 0.60, dy: 0.82))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 3 }, debug.label)
        XCTAssertEqual(QAHelpers.intValue(QAHelpers.strokeFacts(QAHelpers.json(debug.label))[2], "fill"), -1)
        let arrowXML = QAHelpers.json(debug.label)["lastStrokeXML"] as? String ?? ""
        XCTAssertFalse(arrowXML.contains("fill="), "SHP-08: an arrow must not be filled: \(arrowXML)")
        selectShape(app, named: "Line")
        QAHelpers.dragCanvas(app, from: CGVector(dx: 0.28, dy: 0.86), to: CGVector(dx: 0.60, dy: 0.87))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 4 }, debug.label)
        XCTAssertEqual(QAHelpers.intValue(QAHelpers.strokeFacts(QAHelpers.json(debug.label))[3], "fill"), -1)

        // Fill off: a new rectangle is unfilled.
        app.buttons["tool-shapes"].tap()
        XCTAssertTrue(fill.waitForExistence(timeout: 5))
        fill.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "shapeFill") == -1 }, debug.label)
        selectShape(app, named: "Rectangle")
        QAHelpers.dragCanvas(app, from: CGVector(dx: 0.62, dy: 0.50), to: CGVector(dx: 0.80, dy: 0.60))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 5 }, debug.label)
        XCTAssertEqual(QAHelpers.intValue(QAHelpers.strokeFacts(QAHelpers.json(debug.label))[4], "fill"), -1)
    }

    /// PEN-06: the Pen options carry the same Fill; a pen stroke that hold-to-snap closes into a circle is filled.
    func testPEN06_PenFillAppliesToHoldToSnapClosedShape() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwStabilizer", "off", "-xwReplay", "hold-circle"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 25))
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 25) { QAHelpers.settledReady($0) }, debug.label)
        app.buttons["tool-pen"].tap()
        if !app.buttons["shape-fill"].waitForExistence(timeout: 3) { app.buttons["tool-pen"].tap() }
        let fill = app.buttons["shape-fill"]
        XCTAssertTrue(fill.waitForExistence(timeout: 5), "PEN-06: Pen options must expose the Fill toggle")
        fill.tap()
        XCTAssertTrue(app.sliders["fill-opacity"].waitForExistence(timeout: 5))
        app.sliders["fill-opacity"].adjust(toNormalizedSliderPosition: 1.0)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "shapeFill") >= 250 }, debug.label)
        let alpha = QAHelpers.intValue(QAHelpers.json(debug.label), "shapeFill")
        app.buttons["tool-pen"].tap()
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { QAHelpers.strokeFacts($0).count == 1 }, debug.label)
        let fact = QAHelpers.strokeFacts(QAHelpers.json(debug.label))[0]
        XCTAssertEqual(QAHelpers.intValue(fact, "points"), 73, "hold-to-snap must make a circle: \(fact)")
        XCTAssertEqual(QAHelpers.intValue(fact, "fill"), alpha, "PEN-06: a snapped closed shape takes the fill: \(fact)")
    }

    // MARK: - HLT-03, HLT-06 (Highlighter Straight, Box + Fill, Freehand)

    func testHLT03_HLT06_HighlighterStraightBoxWithFillAndFreehand() {
        let (app, debug) = QAHelpers.launchCanvas()
        // Run in Portrait to verify Straight, Box (fill=120), and Freehand independently of Landscape Issue #34.
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(QAHelpers.waitForOrientation(app, landscape: false))
        QAHelpers.enableFingerDraws(app, debug: debug)

        // Straight highlighter
        selectHighlightMode(app, label: "Highlight straight")
        QAHelpers.dragCanvas(app, from: CGVector(dx: 0.25, dy: 0.48), to: CGVector(dx: 0.68, dy: 0.50))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 1 }, debug.label)
        let straight = QAHelpers.strokeFacts(QAHelpers.json(debug.label))[0]
        XCTAssertEqual(straight["tool"] as? String, "highlighter")
        XCTAssertEqual(QAHelpers.intValue(straight, "points"), 2, "HLT-03 Straight highlighter should have 2 points")

        // Box highlighter (filled)
        selectHighlightMode(app, label: "Highlight box")
        QAHelpers.dragCanvas(app, from: CGVector(dx: 0.25, dy: 0.56), to: CGVector(dx: 0.62, dy: 0.66))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 2 }, debug.label)
        let box = QAHelpers.strokeFacts(QAHelpers.json(debug.label))[1]
        XCTAssertEqual(box["tool"] as? String, "highlighter")
        XCTAssertEqual(QAHelpers.intValue(box, "points"), 5, "HLT-03 Box highlighter should be 5-point closed rect")
        XCTAssertEqual(QAHelpers.intValue(box, "fill"), 120, "HLT-06 Box highlighter must save fill=120")
        let xml = QAHelpers.json(debug.label)["lastStrokeXML"] as? String ?? ""
        XCTAssertTrue(xml.contains("fill=\"120\""), "HLT-06 XML missing fill attribute: \(xml)")

        // Freehand highlighter
        selectHighlightMode(app, label: "Highlight freehand")
        QAHelpers.dragCanvas(app, from: CGVector(dx: 0.25, dy: 0.72), to: CGVector(dx: 0.65, dy: 0.78))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 3 }, debug.label)
        let free = QAHelpers.strokeFacts(QAHelpers.json(debug.label))[2]
        XCTAssertEqual(free["tool"] as? String, "highlighter")
        XCTAssertGreaterThan(QAHelpers.intValue(free, "points"), 2)
    }

    func testHLT03_LandscapeReopenHighlighterPopoverAfterBoxMode() {
        let (app, _) = QAHelpers.launchCanvas()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(QAHelpers.waitForOrientation(app, landscape: true))

        // Switch to Highlighter and open popover.
        app.buttons["tool-highlighter"].tap()
        app.buttons["tool-highlighter"].tap()
        let boxBtn = app.buttons["Highlight box"]
        XCTAssertTrue(boxBtn.waitForExistence(timeout: 5))
        // Pick Box (hides line-style row and triggers ToolPopover relayout), then close popover.
        boxBtn.tap()
        app.buttons["tool-highlighter"].tap()
        let closed = NSPredicate(format: "exists == false")
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: closed, object: boxBtn)], timeout: 4),
            .completed
        )

        // Tapping Highlighter again in Landscape must reopen the popover (not be blocked by PenPresetsBar).
        app.buttons["tool-highlighter"].tap()
        XCTAssertTrue(
            app.buttons["Highlight freehand"].waitForExistence(timeout: 3),
            "HLT-03: Highlighter button must remain tappable in Landscape after closing Box mode popover"
        )
    }

    // MARK: - HLT-05 (Highlighter uses configured stabiliser)

    func testHLT05_HighlighterFreehandRespectsStabiliserLevel() {
        let (offApp, offDebug) = QAHelpers.launchCanvas(extra: ["-xwStabilizer", "off", "-xwReplay", "highlighter-noisy"])
        offApp.buttons["run-replay"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(offDebug, timeout: 20) {
            $0["replayDone"] as? Bool == true && QAHelpers.strokeFacts($0).count == 1
        }, offDebug.label)
        let offFact = QAHelpers.strokeFacts(QAHelpers.json(offDebug.label))[0]
        let offSpread = QAHelpers.number(offFact, "ySpread")
        offApp.terminate()

        let (strongApp, strongDebug) = QAHelpers.launchCanvas(extra: ["-xwStabilizer", "strong", "-xwReplay", "highlighter-noisy"])
        strongApp.buttons["run-replay"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(strongDebug, timeout: 20) {
            $0["replayDone"] as? Bool == true && QAHelpers.strokeFacts($0).count == 1
        }, strongDebug.label)
        let strongFact = QAHelpers.strokeFacts(QAHelpers.json(strongDebug.label))[0]
        let strongSpread = QAHelpers.number(strongFact, "ySpread")

        XCTAssertEqual(strongFact["tool"] as? String, "highlighter")
        XCTAssertGreaterThan(offSpread, 4.0, "Baseline off-stabiliser stroke should preserve jitter")
        XCTAssertLessThan(strongSpread, offSpread * 0.65, "HLT-05 Strong stabiliser should smooth highlighter jitter (off=\(offSpread), strong=\(strongSpread))")
        XCTAssertEqual(QAHelpers.number(strongFact, "x1"), 380, accuracy: 2.0, "HLT-05 Stabilised highlighter must end at lift point")
    }

    // MARK: - PEN-08 (Mouse / trackpad drawing)

    func testPEN08_MousePipelineProducesConstantWidthLightSmoothedStroke() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwPenType", "fountain", "-xwReplay", "mouse-stroke"])
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokeFacts($0).count == 1 }, debug.label)
        let fact = QAHelpers.strokeFacts(QAHelpers.json(debug.label))[0]
        let width = fact["width"] as? String ?? ""
        XCTAssertFalse(width.contains(" "), "PEN-08 Mouse stroke must have constant width even in Fountain mode: \(width)")
        XCTAssertLessThan(QAHelpers.number(fact, "ySpread"), 3.2, "PEN-08 Mouse stroke should apply light smoothing")
    }

    func testPEN08_StrokeRecognizerAcceptsIndirectPointerMouseTrackpad() {
        let (_, debug) = QAHelpers.launchCanvas()
        let acceptsMouse = QAHelpers.json(debug.label)["allowsIndirectPointer"] as? Bool ?? false
        XCTAssertTrue(acceptsMouse, "PEN-08: StrokeGestureRecognizer must accept UITouch.TouchType.indirectPointer for iPad mouse/trackpad drawing")
    }

    // MARK: - Helpers

    private func selectShape(_ app: XCUIApplication, named label: String) {
        let button = app.buttons[label]
        if !button.exists {
            app.buttons["tool-shapes"].tap()
            if !button.waitForExistence(timeout: 2) {
                app.buttons["tool-shapes"].tap()
            }
        }
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Missing shape button: \(label)")
        button.tap()
        // Close shapes popover so canvas drag is unobstructed.
        app.buttons["tool-shapes"].tap()
    }

    private func selectHighlightMode(_ app: XCUIApplication, label: String) {
        let button = app.buttons[label]
        for _ in 0..<3 {
            if button.exists { break }
            app.buttons["tool-highlighter"].tap()
            if button.waitForExistence(timeout: 2) { break }
        }
        XCTAssertTrue(button.waitForExistence(timeout: 4), "Missing highlighter button: \(label)")
        button.tap()
        // Close highlighter popover so canvas drag is unobstructed.
        if button.exists {
            app.buttons["tool-highlighter"].tap()
        }
    }
}
