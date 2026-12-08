import XCTest

/// FND-01..09: Find in the document (web `FindBar`): PDF text and typed text, next / previous,
/// highlights that stay while inking, Esc / ✕ closes; the toolbar button, the results list, the
/// source filter, handwriting, and scanned PDF pages.
final class FindTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func status(_ app: XCUIApplication) -> String {
        app.staticTexts["find-status"].label
    }

    func testFND02_PdfTextMatchesStepWrapAndHighlight() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "3", "-xwPdfText"])
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["pdfAttached"] as? Bool) == true }, debug.label)

        // File → Find… opens the same bar as Cmd+F.
        QAHelpers.openFileMenuItem(app, "Find…")
        let field = app.textFields["find-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.placeholderValue, "Find")
        field.typeText("MOMENTUM is")

        // One match per page; the first is at or after the page in view, current, visible, painted.
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            QAHelpers.intValue(report, "findCount") == 3
                && QAHelpers.intValue(report, "findCurrent") == 0
                && QAHelpers.intValue(report, "findPainted") >= 1
                && report["findCurrentVisible"] as? Bool == true
        }, debug.label)
        XCTAssertEqual(QAHelpers.json(debug.label)["findMatchPages"] as? [Int], [0, 1, 2], debug.label)
        XCTAssertEqual(status(app), "1 of 3")

        // Next scrolls to page 2's match.
        app.buttons["find-next"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            QAHelpers.intValue(report, "findCurrentPage") == 1 && report["findCurrentVisible"] as? Bool == true
        }, debug.label)
        XCTAssertEqual(status(app), "2 of 3")
        // The match box sits over the PDF's second line (drawn at y 144 pt from the top, 18 pt type).
        let box = (QAHelpers.json(debug.label)["findCurrentBox"] as? [Double]) ?? []
        XCTAssertEqual(box.count, 4, debug.label)
        if box.count == 4 {
            XCTAssertEqual(box[0], 72, accuracy: 3, debug.label)
            XCTAssertTrue(box[1] > 135 && box[1] < 160 && box[3] > box[1], debug.label)
        }

        app.buttons["find-next"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "findCurrentPage") == 2 }, debug.label)
        // Wraps round to the first match.
        app.buttons["find-next"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            QAHelpers.intValue(report, "findCurrentPage") == 0 && report["findCurrentVisible"] as? Bool == true
        }, debug.label)
        app.buttons["find-previous"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "findCurrentPage") == 2 }, debug.label)
        XCTAssertEqual(status(app), "3 of 3")

        // Highlights stay while inking.
        QAHelpers.enableFingerDraws(app, debug: debug)
        let before = QAHelpers.strokes(QAHelpers.json(debug.label)).reduce(0, +)
        QAHelpers.dragCanvas(app)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            QAHelpers.strokes(report).reduce(0, +) == before + 1 && QAHelpers.intValue(report, "findPainted") >= 1
        }, debug.label)
        XCTAssertEqual(QAHelpers.intValue(QAHelpers.json(debug.label), "findCount"), 3, debug.label)

        // A query with no match.
        field.tap()
        field.typeText("zzzz")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            QAHelpers.intValue(report, "findCount") == 0 && QAHelpers.intValue(report, "findPainted") == 0
        }, debug.label)
        XCTAssertEqual(status(app), "No matches")

        // ✕ closes the bar and clears the highlights.
        app.buttons["find-close"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            report["findOpen"] as? Bool == false && QAHelpers.intValue(report, "findPainted") == 0
        }, debug.label)
        XCTAssertFalse(app.textFields["find-field"].isHittable)
    }

    func testFND03_TypedTextFoundAndScanHint() {
        // A PDF with no text layer (a scan) plus a typed note.
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "2"])
        app.buttons["tool-text"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["tool"] as? String == "text" }, debug.label)
        QAHelpers.tapPage(app, debug, x: 90, y: 300)
        let editor = app.textViews["text-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5), debug.label)
        editor.typeText("Kinetic energy")
        // Switching tool commits the box (a tap on the page can land under the keyboard).
        app.buttons["tool-pen"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 8) { QAHelpers.number($0, "textCount") >= 1 }, debug.label)

        QAHelpers.typeKey(app, "f", modifierFlags: .command)
        let field = app.textFields["find-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("kinetic")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            QAHelpers.intValue(report, "findCount") == 1
                && QAHelpers.intValue(report, "findCurrentPage") == 0
                && QAHelpers.intValue(report, "findPainted") == 1
                && report["findSearching"] as? Bool == false
        }, debug.label)
        let box = (QAHelpers.json(debug.label)["findCurrentBox"] as? [Double]) ?? []
        XCTAssertEqual(box.first ?? -1, 90, accuracy: 2, debug.label)
        XCTAssertEqual(status(app), "1 of 1")
        // The two blank scanned pages are read, then the reading line goes.
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 90) { report in
            QAHelpers.intValue(report, "findScanTotal") == 2 && QAHelpers.intValue(report, "findScanDone") == 2
        }, debug.label)
        XCTAssertFalse(app.staticTexts["find-hint"].exists && app.staticTexts["find-hint"].isHittable)

        // Undo the note: the match goes with it.
        app.buttons["find-close"].tap()
        app.buttons.matching(identifier: "undo").element(boundBy: 0).tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.number($0, "textCount") == 0 }, debug.label)
        QAHelpers.openFileMenuItem(app, "Find…")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("kinetic")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "findCount") == 0 }, debug.label)
    }

    private func row(_ app: XCUIApplication, _ page: Int) -> XCUIElement {
        app.descendants(matching: .any)["find-result-\(page)"].firstMatch
    }

    func testFND04_ToolbarButtonOpensAndFocuses() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "3", "-xwPdfText"])
        let button = app.buttons["toolbar-find"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertEqual(button.label, "Find")
        XCTAssertGreaterThanOrEqual(button.frame.width, 43.5, "\(button.frame)")
        XCTAssertGreaterThanOrEqual(button.frame.height, 43.5, "\(button.frame)")
        // Immediately left of Share.
        let share = app.buttons["toolbar-share"]
        XCTAssertLessThanOrEqual(button.frame.maxX, share.frame.minX + 0.5, "\(button.frame) \(share.frame)")
        XCTAssertLessThan(share.frame.minX - button.frame.maxX, 12, "\(button.frame) \(share.frame)")

        button.tap()
        XCTAssertTrue(app.textFields["find-field"].waitForExistence(timeout: 5))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            report["findOpen"] as? Bool == true && report["findFieldFocused"] as? Bool == true
        }, debug.label)
        // A second tap keeps the bar open and its field focused.
        app.textFields["find-field"].typeText("momentum")
        button.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            report["findOpen"] as? Bool == true && report["findFieldFocused"] as? Bool == true
                && QAHelpers.intValue(report, "findCount") == 3
        }, debug.label)
    }

    func testFND05_ResultsListShowsPagesAndTapJumps() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "3", "-xwPdfText"])
        app.buttons["toolbar-find"].tap()
        let field = app.textFields["find-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("momentum")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "findCount") == 3 }, debug.label)

        let toggle = app.buttons["find-results-toggle"]
        XCTAssertEqual(toggle.label, "Results")
        toggle.tap()
        XCTAssertTrue(row(app, 1).waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(row(app, 2).exists)
        XCTAssertTrue(row(app, 3).exists)
        XCTAssertEqual(QAHelpers.json(debug.label)["findRowPages"] as? [Int], [0, 1, 2], debug.label)
        XCTAssertEqual(QAHelpers.json(debug.label)["findRowCounts"] as? [Int], [1, 1, 1], debug.label)
        XCTAssertTrue(row(app, 2).label.hasPrefix("Page 2, 1 match, PDF."), row(app, 2).label)
        XCTAssertTrue(row(app, 2).label.contains("Momentum is conserved"), row(app, 2).label)

        // A row goes to that page's first match, which stays clear of the list; the list stays.
        row(app, 3).tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            QAHelpers.intValue(report, "findCurrentPage") == 2
                && report["findCurrentVisible"] as? Bool == true
                && report["findResultsOpen"] as? Bool == true
        }, debug.label)
        XCTAssertEqual(status(app), "3 of 3")
        XCTAssertTrue(row(app, 3).isSelected, "current row is not marked")
        row(app, 1).tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "findCurrentPage") == 0 }, debug.label)

        // No matches, then the toggle closes the list.
        field.tap()
        field.typeText("zzzz")
        let empty = app.staticTexts["find-results-empty"]
        XCTAssertTrue(empty.waitForExistence(timeout: 5))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "findCount") == 0 }, debug.label)
        XCTAssertEqual(empty.label, "No matches")
        toggle.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["findResultsOpen"] as? Bool == false }, debug.label)
    }

    func testFND06_SourceFilterKeepsPdfHitsAndIsRemembered() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "3", "-xwPdfText"])
        app.buttons["toolbar-find"].tap()
        let field = app.textFields["find-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("momentum")
        app.buttons["find-results-toggle"].tap()
        let filter = app.segmentedControls["find-source"]
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        XCTAssertTrue(filter.buttons["All"].isSelected)
        XCTAssertTrue(filter.buttons["Handwriting"].exists)
        filter.buttons["Text"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            report["findSource"] as? String == "text" && QAHelpers.intValue(report, "findCount") == 3
                && QAHelpers.intValue(report, "findPainted") >= 1
        }, debug.label)
        XCTAssertEqual(QAHelpers.json(debug.label)["findRowPages"] as? [Int], [0, 1, 2], debug.label)

        app.buttons["find-close"].tap()
        app.buttons["toolbar-find"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["findSource"] as? String == "text" }, debug.label)
    }

    private func countBySource(_ report: [String: Any]) -> [String: Int] {
        (report["findCountBySource"] as? [String: NSNumber])?.mapValues(\.intValue) ?? [:]
    }

    func testFND07_HandwritingIsFoundAndFiltered() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwHandwriting", "2"])
        // Read in the background from the moment the notebook opens.
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 90) { report in
            QAHelpers.intValue(report, "findInkTotal") == 2 && QAHelpers.intValue(report, "findInkDone") == 2
        }, debug.label)
        app.buttons["toolbar-find"].tap()
        let field = app.textFields["find-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("momentum")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            (self.countBySource(report)["handwriting"] ?? 0) >= 2
                && report["findCurrentVisible"] as? Bool == true
                && QAHelpers.intValue(report, "findPainted") >= 1
        }, debug.label)

        app.buttons["find-results-toggle"].tap()
        let filter = app.segmentedControls["find-source"]
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        filter.buttons["Handwriting"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            report["findSource"] as? String == "handwriting" && Array(self.countBySource(report).keys) == ["handwriting"]
        }, debug.label)
        XCTAssertEqual(QAHelpers.json(debug.label)["findRowPages"] as? [Int], [0, 1], debug.label)
        XCTAssertTrue(row(app, 2).label.contains(", Handwriting."), row(app, 2).label)
        row(app, 2).tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            QAHelpers.intValue(report, "findCurrentPage") == 1 && report["findCurrentVisible"] as? Bool == true
        }, debug.label)
        // Typed and PDF text only: the handwriting is left out.
        filter.buttons["Text"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "findCount") == 0 }, debug.label)

        // One wrong letter is still found.
        filter.buttons["All"].tap()
        QAHelpers.clearAndType(field, text: "mamentum", app: app)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { (self.countBySource($0)["handwriting"] ?? 0) >= 1 }, debug.label)
    }

    func testFND08_ReadingProgressThenAllPages() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwHandwriting", "50"])
        app.buttons["toolbar-find"].tap()
        let field = app.textFields["find-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("momentum")
        let hint = app.staticTexts["find-hint"]
        if QAHelpers.intValue(QAHelpers.json(debug.label), "findInkDone") < 50 {
            XCTAssertTrue(hint.waitForExistence(timeout: 10), debug.label)
            XCTAssertTrue(hint.label.hasPrefix("Reading handwriting…"), hint.label)
        }
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 240) { report in
            QAHelpers.intValue(report, "findInkDone") == 50 && (self.countBySource(report)["handwriting"] ?? 0) >= 50
        }, debug.label)
        XCTAssertFalse(hint.exists && hint.isHittable, "the reading line stayed")
    }

    func testFND09_ScannedPagesAreFoundUnderText() {
        // Page 1 has a text layer; pages 2-4 are pictures.
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfScan", "4"])
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 90) { report in
            QAHelpers.intValue(report, "findScanTotal") == 3 && QAHelpers.intValue(report, "findScanDone") == 3
        }, debug.label)
        app.buttons["toolbar-find"].tap()
        let field = app.textFields["find-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("momentum")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            self.countBySource(report) == ["pdf": 1, "scan": 3] && report["findCurrentVisible"] as? Bool == true
        }, debug.label)
        app.buttons["find-results-toggle"].tap()
        let filter = app.segmentedControls["find-source"]
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        XCTAssertTrue(row(app, 3).label.contains(", Scan."), row(app, 3).label)
        filter.buttons["Text"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "findCount") == 4 }, debug.label)
        filter.buttons["Handwriting"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "findCount") == 0 }, debug.label)
        filter.buttons["All"].tap()
        row(app, 3).tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            QAHelpers.intValue(report, "findCurrentPage") == 2 && report["findCurrentVisible"] as? Bool == true
        }, debug.label)
        // The highlight sits over the picture's second line.
        let box = (QAHelpers.json(debug.label)["findCurrentBox"] as? [Double]) ?? []
        XCTAssertTrue(box.count == 4 && box[0] < 80 && box[1] > 135 && box[3] < 172, debug.label)
    }
}

