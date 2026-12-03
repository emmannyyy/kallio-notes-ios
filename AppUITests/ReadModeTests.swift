import XCTest

/// PDF-11 (Read mode) and PDF-12 (PDF text selection and copy), web Round 13c.
final class ReadModeTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func openRead(_ app: XCUIApplication, _ debug: XCUIElement) {
        app.buttons["more-tools"].tap()
        let read = app.buttons["tool-read"]
        XCTAssertTrue(read.waitForExistence(timeout: 3))
        XCTAssertEqual(read.label, "Read")
        read.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["readMode"] as? Bool == true }, debug.label)
        XCTAssertTrue(app.descendants(matching: .any)["read-chip"].waitForExistence(timeout: 3))
    }

    /// Drag in page points (zoom and page origin from the report).
    private func dragPage(_ app: XCUIApplication, _ debug: XCUIElement, page: Int = 0, from: (Double, Double), to: (Double, Double)) {
        let report = QAHelpers.json(debug.label)
        let zoom = QAHelpers.number(report, "zoom")
        let originX = QAHelpers.number(report, "pageScreenX")
        let originY = QAHelpers.number(report, "pageScreenY")
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: originX + from.0 * zoom, dy: originY + from.1 * zoom))
        let end = origin.withOffset(CGVector(dx: originX + to.0 * zoom, dy: originY + to.1 * zoom))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    func testPDF11_ReadModeNeverDrawsAndPans() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "3", "-xwPdfText", "-xwFingerDraws"])
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["pdfAttached"] as? Bool) == true }, debug.label)
        openRead(app, debug)
        // More tools adopts the Read icon while it is active.
        XCTAssertEqual(app.buttons["more-tools"].value as? String, "selected")

        // A drag on empty paper pans and draws nothing (finger draws is on).
        let before = QAHelpers.number(QAHelpers.json(debug.label), "offsetY")
        app.scrollViews["document-scroll"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            .press(forDuration: 0.05, thenDragTo: app.scrollViews["document-scroll"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            QAHelpers.number(report, "offsetY") > before + 40 && QAHelpers.strokes(report).reduce(0, +) == 0
        }, debug.label)

        // R leaves Read mode; drawing works again.
        QAHelpers.typeKey(app, "r")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["readMode"] as? Bool == false && $0["tool"] as? String == "pen" }, debug.label)
        QAHelpers.typeKey(app, "r")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["readMode"] as? Bool == true }, debug.label)
        app.buttons["read-done"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["readMode"] as? Bool == false }, debug.label)
        XCTAssertFalse(app.descendants(matching: .any)["read-chip"].isHittable)
    }

    func testPDF11_InternalLinkJumps() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "3", "-xwPdfText"])
        openRead(app, debug)
        // Page 2's "Go to page 1" link, shown as a link element over the page.
        app.buttons["toolbar-pages"].tap()
        let thumb = app.descendants(matching: .any)["page-thumb-2"]
        XCTAssertTrue(thumb.waitForExistence(timeout: 5))
        thumb.tap()
        app.buttons["Close pages"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "page") == 2 }, debug.label)
        let link = app.descendants(matching: .any)["read-link-2-0"]
        XCTAssertTrue(link.waitForExistence(timeout: 5), debug.label)
        link.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            report["readLastLink"] as? String == "page:0" && QAHelpers.intValue(report, "page") == 1
        }, debug.label)
    }

    func testPDF12_DragOverTextSelectsAndCopies() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "3", "-xwPdfText", "-xwFingerDraws"])
        openRead(app, debug)
        // Second line: "Momentum is conserved in every collision." at y ≈ 144–166 pt, x from 72.
        dragPage(app, debug, from: (74, 155), to: (230, 155))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            let text = report["readSelection"] as? String ?? ""
            return text.hasPrefix("Momentum") && QAHelpers.intValue(report, "readSelectionBoxes") >= 1
                && report["readCopyShown"] as? Bool == true
        }, debug.label)
        XCTAssertEqual(QAHelpers.strokes(QAHelpers.json(debug.label)).reduce(0, +), 0, debug.label)
        let copy = app.buttons["read-copy"]
        XCTAssertTrue(copy.waitForExistence(timeout: 3))
        copy.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            (report["readCopied"] as? String ?? "").hasPrefix("Momentum") && QAHelpers.intValue(report, "readSelectionBoxes") == 0
        }, debug.label)

        // Cmd+C copies a selection too; Esc clears it, a second Esc leaves Read mode.
        dragPage(app, debug, from: (74, 107), to: (160, 107))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["readSelection"] as? String ?? "").hasPrefix("Chapter") }, debug.label)
        QAHelpers.typeKey(app, "c", modifierFlags: .command)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["readCopied"] as? String ?? "").hasPrefix("Chapter") }, debug.label)
        QAHelpers.pressSystemKey(app, .escape)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "readSelectionBoxes") == 0 && $0["readMode"] as? Bool == true }, debug.label)
        QAHelpers.pressSystemKey(app, .escape)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["readMode"] as? Bool == false }, debug.label)
    }
}
