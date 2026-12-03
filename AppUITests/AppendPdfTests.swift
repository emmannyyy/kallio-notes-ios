import XCTest

/// PDF-08: File → Pages → Append PDF pages… (Xournal++ "Append new PDF pages").
/// `-xwAppendPdf <n>` stands in for the Files picker with a generated n-page text PDF,
/// `-xwAppendPdf same` for the notebook's own PDF.
final class AppendPdfTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    /// Pages sidebar → a page's ⋯ menu → Append PDF pages… (the same command as File → Pages).
    private func appendPdfPages(_ app: XCUIApplication) {
        if !app.buttons["Close pages"].exists {
            app.buttons["toolbar-pages"].tap()
        }
        let menu = app.buttons["Page 1 menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        let item = app.buttons["Append PDF pages…"]
        XCTAssertTrue(item.waitForExistence(timeout: 3))
        item.tap()
    }

    private func backgrounds(_ debug: XCUIElement) -> [String] {
        (QAHelpers.json(debug.label)["pageBackgrounds"] as? String ?? "").split(separator: "|").map(String.init)
    }

    func testPDF08_AnotherPdfJoinsTheBackgroundAndUndoRemovesItsPages() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "2", "-xwAppendPdf", "3"])
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "pdfPageCount") == 2 }, debug.label)
        appendPdfPages(app)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { report in
            QAHelpers.intValue(report, "pageCount") == 5 && QAHelpers.intValue(report, "pdfPageCount") == 5
                && QAHelpers.intValue(report, "page") == 3 && QAHelpers.settledReady(report)
        }, debug.label)
        XCTAssertTrue(backgrounds(debug).allSatisfy { $0.hasPrefix("pdf:") }, debug.label)
        XCTAssertEqual(QAHelpers.json(debug.label)["pdfPageIndexes"] as? [Int], [0, 1, 2, 3, 4], debug.label)
        // The added pages are the new PDF's: its text is found on pages 3–5 only.
        QAHelpers.typeKey(app, "f", modifierFlags: .command)
        let field = app.textFields["find-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("momentum")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["findMatchPages"] as? [Int]) == [2, 3, 4] }, debug.label)
        app.buttons["find-close"].tap()

        // One undo removes the three pages; redo brings them back.
        app.buttons.matching(identifier: "undo").element(boundBy: 0).tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "pageCount") == 2 }, debug.label)
        app.buttons.matching(identifier: "redo").element(boundBy: 0).tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "pageCount") == 5 }, debug.label)
    }

    func testPDF08_BlankNotebookTakesThePdfAsItsBackground() {
        let (app, debug) = QAHelpers.launchCanvas(blank: true, extra: ["-xwAppendPdf", "2"])
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["pdfAttached"] as? Bool == false }, debug.label)
        appendPdfPages(app)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { report in
            QAHelpers.intValue(report, "pageCount") == 3 && report["pdfAttached"] as? Bool == true
                && QAHelpers.intValue(report, "pdfPageCount") == 2
        }, debug.label)
        let list = backgrounds(debug)
        XCTAssertTrue(list.first?.hasPrefix("solid:") == true, debug.label)
        XCTAssertTrue(list.dropFirst().allSatisfy { $0.hasPrefix("pdf:") }, debug.label)
    }

    func testPDF08_SamePdfAddsOnlyPagesNotInTheNotebook() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "3", "-xwAppendPdf", "same"])
        // Nothing new yet.
        appendPdfPages(app)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["appendMessage"] as? String) == "Every page of this PDF is already in the notebook." }, debug.label)
        app.alerts.buttons["OK"].tap()
        // Delete the last page, then append: PDF page 3 comes back as page 3.
        if !app.buttons["Close pages"].exists {
            app.buttons["toolbar-pages"].tap()
        }
        let menu = app.buttons["Page 3 menu"]
        if !menu.waitForExistence(timeout: 3) || !menu.isHittable {
            app.descendants(matching: .any)["page-thumbs"].swipeUp()
        }
        menu.tap()
        app.buttons["Delete page…"].tap()
        let confirm = app.buttons["Delete page"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "pageCount") == 2 }, debug.label)
        appendPdfPages(app)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { report in
            QAHelpers.intValue(report, "pageCount") == 3 && QAHelpers.intValue(report, "pdfPageCount") == 3
        }, debug.label)
        XCTAssertEqual(QAHelpers.json(debug.label)["pdfPageIndexes"] as? [Int], [0, 1, 2], debug.label)
    }
}
