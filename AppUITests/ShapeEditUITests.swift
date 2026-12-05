import XCTest

/// Shape edit handles: vertices, axes, endpoints and the bend handle (SHP-12..17).
/// Contract: kallio-qa `specs/shape-edit-handles.md` §9.3. Real finger input through the app,
/// and every geometry check reads the saved `.xopp` back from disk (`debug-save-read`).
/// Covers: SHP-12, SHP-13, SHP-14, SHP-15, SHP-16, SHP-17.
final class ShapeEditUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    // MARK: - SHP-12, SHP-13, SHP-16: triangle vertex drag + one undo

    func testSHP13_TriangleVertexDragMovesExactlyThatVertexAndOneUndoRestores() throws {
        let (app, debug) = launch(["-xwStabilizer", "off", "-xwReplay", "hold-triangle"])
        // Draw-and-hold a rough triangle through the real ink pipeline: it snaps to a hinted polygon.
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { hints($0) == ["poly"] && QAHelpers.intValue(QAHelpers.strokeFacts($0).first ?? [:], "points") == 4 }, debug.label)
        let before = try savedPoints(app, debug, expect: 4)

        selectTool(app, debug)
        tapPage(app, debug, x: 255, y: 450) // the A–B edge
        XCTAssertTrue(waitShape(debug, mode: "points", kind: "poly", handles: 3), debug.label)
        let undoBefore = QAHelpers.intValue(report(debug), "undoDepth")
        let vertex = try nearestHandle(debug, x: 295, y: 640)
        let id = QAHelpers.intValue(vertex, "id")
        drag(app, debug, handle: vertex, by: (40, 30))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "undoDepth") == undoBefore + 1 }, "one undo step per drag: \(debug.label)")
        XCTAssertTrue(waitShape(debug, mode: "points", kind: "poly", handles: 3), "still selected after the drag: \(debug.label)")

        let after = try savedPoints(app, debug, expect: 4, kshape: "poly")
        for i in 0..<4 {
            let moved = i == id || (id == 0 && i == 3)
            if moved {
                XCTAssertEqual(after[i].x, before[i].x + 40, accuracy: 0.6, "vertex \(i) x")
                XCTAssertEqual(after[i].y, before[i].y + 30, accuracy: 0.6, "vertex \(i) y")
            } else {
                XCTAssertEqual(after[i], before[i], "point \(i) must not move")
            }
        }
        XCTAssertEqual(after[0], after[3], "the closing point follows the first")

        app.buttons["undo"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "undoDepth") == undoBefore }, debug.label)
        let restored = try savedPoints(app, debug, expect: 4, kshape: "poly")
        XCTAssertEqual(restored, before, "one undo restores the exact points")
    }

    // MARK: - SHP-14: ellipse axis drag

    func testSHP14_EllipseAxisDragMovesThatSideAndKeepsTheOppositeHandle() throws {
        let (app, debug) = launch()
        QAHelpers.enableFingerDraws(app, debug: debug)
        selectShape(app, "Ellipse")
        drawPage(app, debug, from: (160, 380), to: (420, 520))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { hints($0) == ["ellipse"] }, debug.label)

        selectTool(app, debug)
        tapPage(app, debug, x: 420, y: 450) // the right end of the major axis, on the outline
        XCTAssertTrue(waitShape(debug, mode: "points", kind: "ellipse", handles: 4), debug.label)
        let start = handles(report(debug))
        let plus = try XCTUnwrap(start.first { QAHelpers.intValue($0, "id") == 0 })
        let minus = try XCTUnwrap(start.first { QAHelpers.intValue($0, "id") == 1 })
        let minor = try XCTUnwrap(start.first { QAHelpers.intValue($0, "id") == 2 })
        XCTAssertEqual(QAHelpers.number(plus, "px"), 420, accuracy: 1.5)
        XCTAssertEqual(QAHelpers.number(minus, "px"), 160, accuracy: 1.5)
        let target = QAHelpers.number(plus, "px") + 40

        drag(app, debug, handle: plus, by: (40, 0))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            let moved = handles(report).first { QAHelpers.intValue($0, "id") == 0 }
            return abs(QAHelpers.number(moved ?? [:], "px") - target) < 0.6
        }, debug.label)
        let end = handles(report(debug))
        let fixed = try XCTUnwrap(end.first { QAHelpers.intValue($0, "id") == 1 })
        XCTAssertEqual(QAHelpers.number(fixed, "px"), QAHelpers.number(minus, "px"), accuracy: 0.01, "the opposite handle stays fixed")
        XCTAssertEqual(QAHelpers.number(fixed, "py"), QAHelpers.number(minus, "py"), accuracy: 0.01)
        let newMinor = try XCTUnwrap(end.first { QAHelpers.intValue($0, "id") == 2 })
        // The other semi-axis and θ stay: the minor handle only follows the centre (+20 pt in x).
        XCTAssertEqual(QAHelpers.number(newMinor, "py"), QAHelpers.number(minor, "py"), accuracy: 0.6)
        XCTAssertEqual(QAHelpers.number(newMinor, "px"), QAHelpers.number(minor, "px") + 20, accuracy: 0.6)

        let saved = try savedPoints(app, debug, expect: 73, kshape: "ellipse")
        XCTAssertEqual(saved[0].x, target, accuracy: 0.6, "t = 0 sample sits on the dragged handle")
        XCTAssertEqual(saved[0].y, QAHelpers.number(plus, "py"), accuracy: 0.6)
        XCTAssertEqual(saved[0], saved[72])
    }

    // MARK: - SHP-13: line endpoint drag

    func testSHP13_LineEndpointDragMovesOnlyThatEnd() throws {
        let (app, debug) = launch()
        QAHelpers.enableFingerDraws(app, debug: debug)
        selectShape(app, "Line")
        drawPage(app, debug, from: (150, 400), to: (400, 410))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { hints($0) == ["line"] }, debug.label)
        let before = try savedPoints(app, debug, expect: 2, kshape: "line")

        selectTool(app, debug)
        tapPage(app, debug, x: 210, y: 402.4)
        XCTAssertTrue(waitShape(debug, mode: "points", kind: "line", handles: 3), debug.label)
        let end = try XCTUnwrap(handles(report(debug)).first { QAHelpers.intValue($0, "id") == 1 })
        drag(app, debug, handle: end, by: (40, 110))
        let after = try savedPoints(app, debug, expect: 2, kshape: "line")
        XCTAssertEqual(after[0], before[0], "the other end stays")
        XCTAssertEqual(after[1].x, before[1].x + 40, accuracy: 0.6)
        XCTAssertEqual(after[1].y, before[1].y + 110, accuracy: 0.6)
    }

    // MARK: - SHP-15, SHP-16: bend a line, save, reopen, bend again

    func testSHP15_SHP16_LineBendSavesACurveThatStaysEditableAfterReopening() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1", "-xwStabilizer", "off"]
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        app.buttons["new-notebook"].tap()
        XCTAssertTrue(app.buttons["Blank notebook"].waitForExistence(timeout: 5))
        app.buttons["Blank notebook"].tap()
        XCTAssertTrue(app.buttons["create-blank-notebook"].waitForExistence(timeout: 5))
        app.buttons["create-blank-notebook"].tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 25) { QAHelpers.settledReady($0) }, debug.label)
        waitPortrait(debug)

        QAHelpers.enableFingerDraws(app, debug: debug)
        selectShape(app, "Line")
        drawPage(app, debug, from: (150, 450), to: (400, 450))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { hints($0) == ["line"] }, debug.label)
        let line = try savedPoints(app, debug, expect: 2, kshape: "line")

        selectTool(app, debug)
        tapPage(app, debug, x: 200, y: 450)
        XCTAssertTrue(waitShape(debug, mode: "points", kind: "line", handles: 3), debug.label)
        let bend = try XCTUnwrap(handles(report(debug)).first { ($0["role"] as? String) == "bend" })
        drag(app, debug, handle: bend, by: (0, -80))
        XCTAssertTrue(waitShape(debug, mode: "points", kind: "curve", handles: 3), "bending makes a curve: \(debug.label)")
        let curve = try savedPoints(app, debug, expect: nil, kshape: "curve")
        XCTAssertEqual(curve.count % 2, 1, "a curve has an odd point count")
        XCTAssertGreaterThanOrEqual(curve.count, 17)
        XCTAssertEqual(curve.first, line.first)
        XCTAssertEqual(curve.last, line.last)
        let mid = curve[(curve.count - 1) / 2]
        XCTAssertEqual(mid.x, (line[0].x + line[1].x) / 2, accuracy: 0.6)
        XCTAssertEqual(mid.y, (line[0].y + line[1].y) / 2 - 80, accuracy: 0.6)
        let id = try XCTUnwrap(report(debug)["notebookId"] as? String)

        // Reopen from disk in a new app process.
        app.terminate()
        let again = XCUIApplication()
        again.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwStabilizer", "off"]
        again.launch()
        XCUIDevice.shared.orientation = .portrait
        let card = again.buttons["Open Untitled"]
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        card.tap()
        let reopened = again.staticTexts["xw-debug"]
        XCTAssertTrue(reopened.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(reopened, timeout: 25) {
            ($0["notebookId"] as? String) == id && hints($0) == ["curve"] && QAHelpers.settledReady($0)
        }, reopened.label)
        waitPortrait(reopened)

        selectTool(again, reopened)
        tapPage(again, reopened, x: mid.x, y: mid.y)
        XCTAssertTrue(waitShape(reopened, mode: "points", kind: "curve", handles: 3), reopened.label)
        let bendAgain = try XCTUnwrap(handles(report(reopened)).first { ($0["role"] as? String) == "bend" })
        XCTAssertEqual(QAHelpers.number(bendAgain, "px"), mid.x, accuracy: 0.01)
        XCTAssertEqual(QAHelpers.number(bendAgain, "py"), mid.y, accuracy: 0.01)
        drag(again, reopened, handle: bendAgain, by: (0, -40))
        let bentAgain = try savedPoints(again, reopened, expect: nil, kshape: "curve")
        let mid2 = bentAgain[(bentAgain.count - 1) / 2]
        XCTAssertEqual(mid2.x, mid.x, accuracy: 0.6)
        XCTAssertEqual(mid2.y, mid.y - 40, accuracy: 0.6)
        XCTAssertEqual(bentAgain.first, line.first)
        XCTAssertEqual(bentAgain.last, line.last)
    }

    // MARK: - SHP-12: Points/Box toggle

    func testSHP12_TapOnTheBodyAndTheEditPointsButtonToggleBoxAndPoints() throws {
        let (app, debug) = launch()
        QAHelpers.enableFingerDraws(app, debug: debug)
        selectShape(app, "Rectangle")
        drawPage(app, debug, from: (160, 380), to: (400, 520))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { hints($0) == ["poly"] }, debug.label)

        selectTool(app, debug)
        tapPage(app, debug, x: 280, y: 380)
        XCTAssertTrue(waitShape(debug, mode: "points", kind: "poly", handles: 4), debug.label)
        let undo = QAHelpers.intValue(report(debug), "undoDepth")
        let button = app.buttons["selection-edit-points"]
        XCTAssertTrue(button.waitForExistence(timeout: 5), "the Edit points toggle shows for one editable shape")
        XCTAssertEqual(button.value as? String, "on")

        // A tap on the body without moving switches to Box mode (the 8 resize squares) …
        tapPage(app, debug, x: 280, y: 450)
        XCTAssertTrue(waitShape(debug, mode: "box", kind: "poly", handles: 0), debug.label)
        XCTAssertEqual(button.value as? String, "off")
        // … and the action-bar toggle switches back. Neither adds an undo step.
        button.tap()
        XCTAssertTrue(waitShape(debug, mode: "points", kind: "poly", handles: 4), debug.label)
        tapPage(app, debug, x: 280, y: 450)
        XCTAssertTrue(waitShape(debug, mode: "box", kind: "poly", handles: 0), debug.label)
        tapPage(app, debug, x: 280, y: 450)
        XCTAssertTrue(waitShape(debug, mode: "points", kind: "poly", handles: 4), debug.label)
        XCTAssertEqual(QAHelpers.intValue(report(debug), "undoDepth"), undo)
        XCTAssertFalse(shapeFacts(report(debug))["barCoversHandles"] as? Bool ?? true, "the action bar never covers the handles")

        // Escape leaves the edit.
        QAHelpers.pressSystemKey(app, .escape)
        XCTAssertTrue(waitShape(debug, mode: "none", kind: "", handles: 0), debug.label)
    }

    // MARK: - SHP-16: a legacy file without kshape is still editable

    func testSHP16_LegacyRectangleWithoutHintIsDetectedAndEditable() throws {
        let (app, debug) = launch(["-xwShapeFixture", "legacy-rect"])
        XCTAssertTrue(QAHelpers.waitUntil(debug) { hints($0) == [""] }, "fixture has no kshape: \(debug.label)")
        let before = try savedPoints(app, debug, expect: 5, kshape: "")
        XCTAssertEqual(before, [P(160, 420), P(360, 420), P(360, 540), P(160, 540), P(160, 420)])

        selectTool(app, debug)
        tapPage(app, debug, x: 260, y: 420)
        XCTAssertTrue(waitShape(debug, mode: "points", kind: "poly", handles: 4), debug.label)
        let corner = try nearestHandle(debug, x: 360, y: 540)
        XCTAssertEqual(QAHelpers.intValue(corner, "id"), 2)
        drag(app, debug, handle: corner, by: (60, 25))
        let after = try savedPoints(app, debug, expect: 5, kshape: "poly")
        XCTAssertEqual(after[0], before[0])
        XCTAssertEqual(after[1], before[1])
        XCTAssertEqual(after[2].x, 420, accuracy: 0.6)
        XCTAssertEqual(after[2].y, 565, accuracy: 0.6)
        XCTAssertEqual(after[3], before[3])
        XCTAssertEqual(after[4], before[4])
    }

    // MARK: - SHP-17: a finger tap in Pen mode opens the handles; the tool stays Pen

    func testSHP17_FingerTapInPenModeOpensHandlesAndTheToolStaysPen() throws {
        let (app, debug) = launch(["-xwShapeFixture", "legacy-rect"])
        QAHelpers.setFingerDraws(app, debug: debug, on: false)
        if (report(debug)["tool"] as? String) != "pen" { app.buttons["tool-pen"].tap() }
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["tool"] as? String) == "pen" }, debug.label)

        tapPage(app, debug, x: 260, y: 420)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            let facts = shapeFacts(report)
            return facts["mode"] as? String == "points" && facts["temp"] as? Bool == true && (report["tool"] as? String) == "pen"
        }, debug.label)
        XCTAssertEqual(QAHelpers.strokes(report(debug)), [1], "a finger tap draws nothing")
        let undo = QAHelpers.intValue(report(debug), "undoDepth")

        // A finger drag on a handle moves it, and the tool is still Pen afterwards.
        let corner = try nearestHandle(debug, x: 360, y: 420)
        drag(app, debug, handle: corner, by: (60, -25))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "undoDepth") == undo + 1 }, debug.label)
        XCTAssertEqual(report(debug)["tool"] as? String, "pen")
        let after = try savedPoints(app, debug, expect: 5, kshape: "poly")
        XCTAssertEqual(after[1].x, 420, accuracy: 0.6)
        XCTAssertEqual(after[1].y, 395, accuracy: 0.6)
        XCTAssertEqual(after[0], P(160, 420))
        XCTAssertEqual(after[2], P(360, 540))
        XCTAssertEqual(QAHelpers.strokes(report(debug)), [1])

        // A finger tap away from the shape closes the edit; still Pen, still no ink.
        tapPage(app, debug, x: 470, y: 640)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { shapeFacts($0)["mode"] as? String == "none" }, debug.label)
        XCTAssertEqual(report(debug)["tool"] as? String, "pen")
        XCTAssertEqual(QAHelpers.strokes(report(debug)), [1])
    }

    // MARK: - SHP-15 (§5): hold-to-snap recognises a gentle curve

    func testSHP15_HeldGentleCurveSnapsToAnEditableCurve() throws {
        let (app, debug) = launch(["-xwStabilizer", "off", "-xwReplay", "hold-curve"])
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { hints($0) == ["curve"] }, debug.label)
        let pts = try savedPoints(app, debug, expect: nil, kshape: "curve")
        XCTAssertEqual(pts.count % 2, 1)
        selectTool(app, debug)
        let mid = pts[(pts.count - 1) / 2]
        tapPage(app, debug, x: mid.x, y: mid.y)
        XCTAssertTrue(waitShape(debug, mode: "points", kind: "curve", handles: 3), debug.label)
    }

    // MARK: - Helpers

    private struct P: Equatable, CustomStringConvertible {
        var x: Double
        var y: Double
        init(_ x: Double, _ y: Double) {
            self.x = x
            self.y = y
        }
        var description: String { "(\(x), \(y))" }
    }

    private func launch(_ extra: [String] = []) -> (XCUIApplication, XCUIElement) {
        let (app, debug) = QAHelpers.launchCanvas(extra: extra)
        XCUIDevice.shared.orientation = .portrait
        waitPortrait(debug)
        return (app, debug)
    }

    private func waitPortrait(_ debug: XCUIElement) {
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { report in
            QAHelpers.settledReady(report) && QAHelpers.number(report, "zoom") > 0
        }, debug.label)
        sleep(1)
    }

    private func report(_ debug: XCUIElement) -> [String: Any] {
        QAHelpers.json(debug.label)
    }

    private func screen(_ debug: XCUIElement, _ x: Double, _ y: Double) -> CGVector {
        let r = report(debug)
        let zoom = QAHelpers.number(r, "zoom")
        return CGVector(dx: QAHelpers.number(r, "pageScreenX") + x * zoom, dy: QAHelpers.number(r, "pageScreenY") + y * zoom)
    }

    private func at(_ app: XCUIApplication, _ v: CGVector) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(v)
    }

    private func tapPage(_ app: XCUIApplication, _ debug: XCUIElement, x: Double, y: Double) {
        at(app, screen(debug, x, y)).tap()
        usleep(350_000)
    }

    /// A Shapes-tool drag between two page points (finger draws on).
    private func drawPage(_ app: XCUIApplication, _ debug: XCUIElement, from: (Double, Double), to: (Double, Double)) {
        let a = at(app, screen(debug, from.0, from.1))
        let b = at(app, screen(debug, to.0, to.1))
        a.press(forDuration: 0.1, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 0.2)
        usleep(300_000)
    }

    /// A finger press on a handle, then a slow drag by `delta` page points.
    private func drag(_ app: XCUIApplication, _ debug: XCUIElement, handle: [String: Any], by delta: (Double, Double)) {
        let zoom = QAHelpers.number(report(debug), "zoom")
        let sx = QAHelpers.number(handle, "sx")
        let sy = QAHelpers.number(handle, "sy")
        let a = at(app, CGVector(dx: sx, dy: sy))
        let b = at(app, CGVector(dx: sx + delta.0 * zoom, dy: sy + delta.1 * zoom))
        a.press(forDuration: 0.3, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 0.3)
        usleep(400_000)
    }

    private func selectTool(_ app: XCUIApplication, _ debug: XCUIElement) {
        let select = app.buttons["tool-select"]
        XCTAssertTrue(select.waitForExistence(timeout: 5))
        select.tap()
        if !QAHelpers.waitUntil(debug, timeout: 3, { ($0["tool"] as? String) == "select" }) { select.tap() }
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["tool"] as? String) == "select" }, debug.label)
        // Close a tool popover if the second tap opened one.
        usleep(300_000)
    }

    private func selectShape(_ app: XCUIApplication, _ label: String) {
        let button = app.buttons[label]
        if !button.exists {
            app.buttons["tool-shapes"].tap()
            if !button.waitForExistence(timeout: 2) { app.buttons["tool-shapes"].tap() }
        }
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Missing shape button: \(label)")
        button.tap()
        app.buttons["tool-shapes"].tap()
    }

    /// Save now, read the file back from disk, and return the first stroke's points.
    private func savedPoints(_ app: XCUIApplication, _ debug: XCUIElement, expect count: Int?, kshape: String? = nil) throws -> [P] {
        let reads = QAHelpers.intValue(report(debug), "savedReads")
        let button = app.buttons["debug-save-read"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { QAHelpers.intValue($0, "savedReads") > reads }, debug.label)
        let rows = report(debug)["savedShapes"] as? [[String: Any]] ?? []
        XCTAssertEqual(rows.count, 1, "one stroke on the saved page: \(rows)")
        let row = try XCTUnwrap(rows.first)
        if let kshape { XCTAssertEqual(row["kshape"] as? String, kshape, "saved kshape") }
        let flat = (row["points"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }
        let pts = stride(from: 0, to: flat.count - 1, by: 2).map { P(flat[$0], flat[$0 + 1]) }
        if let count { XCTAssertEqual(pts.count, count, "saved point count: \(pts)") }
        return pts
    }

    private func waitShape(_ debug: XCUIElement, mode: String, kind: String, handles count: Int) -> Bool {
        QAHelpers.waitUntil(debug, timeout: 10) { report in
            let facts = shapeFacts(report)
            return facts["mode"] as? String == mode && facts["kind"] as? String == kind && handles(report).count == count
        }
    }

    private func nearestHandle(_ debug: XCUIElement, x: Double, y: Double) throws -> [String: Any] {
        let all = handles(report(debug))
        return try XCTUnwrap(all.min { a, b in
            hypot(QAHelpers.number(a, "px") - x, QAHelpers.number(a, "py") - y)
                < hypot(QAHelpers.number(b, "px") - x, QAHelpers.number(b, "py") - y)
        })
    }
}

private func shapeFacts(_ report: [String: Any]) -> [String: Any] {
    report["shapeEdit"] as? [String: Any] ?? [:]
}

private func handles(_ report: [String: Any]) -> [[String: Any]] {
    shapeFacts(report)["handles"] as? [[String: Any]] ?? []
}

private func hints(_ report: [String: Any]) -> [String] {
    report["shapeHints"] as? [String] ?? []
}

/// Points-mode screenshots (spec §9.4): a triangle, an ellipse and a curve, light and dark.
/// Skipped unless `TEST_RUNNER_XW_SHOT_TAG` is set, so normal runs never rewrite
/// `docs/screenshots/shape-edit/`. iPad Air 13-inch is shot in landscape and portrait,
/// iPad Pro 11-inch in landscape, every other iPad in portrait.
final class ShapeEditScreenshotTests: XCTestCase {
    func testCapturePointsModeShots() throws {
        let env = ProcessInfo.processInfo.environment
        guard let tag = env["XW_SHOT_TAG"], !tag.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_XW_SHOT_TAG to capture screenshots.")
        }
        continueAfterFailure = false
        let model = env["SIMULATOR_DEVICE_NAME"] ?? UIDevice.current.name
        let orientations: [(UIDeviceOrientation, String)]
        let device: String
        if model.contains("13-inch") {
            device = "ipad13"
            orientations = [(.landscapeLeft, "landscape"), (.portrait, "portrait")]
        } else if model.contains("11-inch") {
            device = "ipad11"
            orientations = [(.landscapeLeft, "landscape")]
        } else {
            device = model.contains("mini") ? "ipad-mini" : "ipad"
            orientations = [(.portrait, "portrait")]
        }
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("docs/screenshots/shape-edit", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (orientation, orientationName) in orientations {
            for (theme, args) in [("light", [String]()), ("dark", ["-xwDark", "1"])] {
                let app = XCUIApplication()
                app.launchArguments = ["-xwUITest", "1", "-xwShapeFixture", "shots", "-xwHideDebugChrome", "1"] + args
                app.launch()
                XCUIDevice.shared.orientation = orientation
                let debug = app.staticTexts["xw-debug"]
                XCTAssertTrue(debug.waitForExistence(timeout: 25))
                XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 25) { QAHelpers.settledReady($0) }, debug.label)
                sleep(2)
                app.buttons["tool-select"].tap()
                XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["tool"] as? String) == "select" }, debug.label)
                for (shape, x, y, kind) in [("triangle", 140.0, 145.0, "poly"), ("ellipse", 500.0, 170.0, "ellipse"), ("curve", 260.0, 300.0, "curve")] {
                    let r = QAHelpers.json(debug.label)
                    let zoom = QAHelpers.number(r, "zoom")
                    let point = CGVector(dx: QAHelpers.number(r, "pageScreenX") + x * zoom, dy: QAHelpers.number(r, "pageScreenY") + y * zoom)
                    app.coordinate(withNormalizedOffset: .zero).withOffset(point).tap()
                    XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
                        let facts = shapeFacts(report)
                        return facts["mode"] as? String == "points" && facts["kind"] as? String == kind
                    }, "\(shape): \(debug.label)")
                    XCTAssertFalse(shapeFacts(QAHelpers.json(debug.label))["barCoversHandles"] as? Bool ?? true, "\(shape): the action bar covers a handle")
                    sleep(1)
                    let data = XCUIScreen.main.screenshot().pngRepresentation
                    try data.write(to: folder.appendingPathComponent("\(shape)-\(device)-\(orientationName)-\(theme).png"))
                }
                app.terminate()
            }
        }
        XCUIDevice.shared.orientation = .portrait
    }
}
