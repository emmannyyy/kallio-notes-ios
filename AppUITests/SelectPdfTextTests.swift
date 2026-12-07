import XCTest

/// PDF-11 / PDF-12 on iPad: no Read mode. The Select tool selects and copies PDF text after a hold,
/// follows links on a tap, and a plain drag still selects ink written over the text.
/// `-xwPdfText` lines are at y = 96 + 48 × row from x 72; page 2 on has "Go to page 1" as a link.
final class SelectPdfTextTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch() -> (XCUIApplication, XCUIElement) {
        let (app, debug) = QAHelpers.launchCanvas(
            blank: false, extra: ["-xwPdfPages", "3", "-xwPdfText", "-xwFingerDraws", "-xwStabilizer", "off"]
        )
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["pdfAttached"] as? Bool) == true }, debug.label)
        return (app, debug)
    }

    private func screen(_ app: XCUIApplication, _ debug: XCUIElement, _ x: Double, _ y: Double) -> XCUICoordinate {
        let report = QAHelpers.json(debug.label)
        let zoom = QAHelpers.number(report, "zoom")
        return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: QAHelpers.number(report, "pageScreenX") + x * zoom,
            dy: QAHelpers.number(report, "pageScreenY") + y * zoom
        ))
    }

    private func selected(_ debug: XCUIElement) -> String {
        QAHelpers.json(debug.label)["pdfSelection"] as? String ?? ""
    }

    func testPDF11_ThereIsNoReadModeAndRSelects() {
        let (app, debug) = launch()
        app.buttons["more-tools"].tap()
        XCTAssertTrue(app.buttons["tool-laser"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["tool-read"].exists)
        app.buttons["more-tools"].tap()
        QAHelpers.typeKey(app, "r")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["tool"] as? String == "select" }, debug.label)
    }

    func testPDF12_HoldOnTextSelectsDragExtendsAndCopies() {
        let (app, debug) = launch()
        app.buttons["tool-select"].tap()
        // Hold on "Momentum" (line 2), then drag along the line.
        screen(app, debug, 90, 155).press(forDuration: 0.9, thenDragTo: screen(app, debug, 240, 155))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            (report["pdfSelection"] as? String ?? "").hasPrefix("Momentum is") && report["pdfCopyShown"] as? Bool == true
        }, debug.label)
        app.buttons["pdf-copy"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            (report["pdfCopied"] as? String ?? "").hasPrefix("Momentum") && QAHelpers.intValue(report, "pdfSelectionBoxes") == 0
        }, debug.label)

        // A still hold takes the word; Cmd+C copies it and Esc clears it.
        screen(app, debug, 90, 107).press(forDuration: 0.9)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["pdfSelection"] as? String) == "Chapter" }, debug.label)
        QAHelpers.typeKey(app, "c", modifierFlags: .command)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["pdfCopied"] as? String) == "Chapter" }, debug.label)
        QAHelpers.pressSystemKey(app, .escape)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "pdfSelectionBoxes") == 0 }, debug.label)
        XCTAssertEqual(QAHelpers.strokes(QAHelpers.json(debug.label)).reduce(0, +), 0, debug.label)
    }

    func testSEL01_ADragOverPdfTextStillSelectsInk() {
        let (app, debug) = launch()
        screen(app, debug, 100, 150).press(forDuration: 0.05, thenDragTo: screen(app, debug, 220, 160))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0).first == 1 }, debug.label)
        app.buttons["tool-select"].tap()
        screen(app, debug, 80, 135).press(forDuration: 0.05, thenDragTo: screen(app, debug, 260, 180))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "selected") == 1 }, debug.label)
        XCTAssertEqual(selected(debug), "", debug.label)
    }

    func testPDF11_TappingALinkJumps() {
        let (app, debug) = launch()
        app.buttons["tool-select"].tap()
        app.buttons["toolbar-pages"].tap()
        let thumb = app.descendants(matching: .any)["page-thumb-2"]
        XCTAssertTrue(thumb.waitForExistence(timeout: 5))
        thumb.tap()
        app.buttons["Close pages"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "page") == 2 }, debug.label)
        let link = app.descendants(matching: .any)["pdf-link-2-0"]
        XCTAssertTrue(link.waitForExistence(timeout: 5), debug.label)
        link.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            report["pdfLastLink"] as? String == "page:0" && QAHelpers.intValue(report, "page") == 1
        }, debug.label)
    }
}
