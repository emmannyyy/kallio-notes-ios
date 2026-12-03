import XCTest

/// PDF-09 (PDF outline) and PDF-10 (page bookmarks) in the Pages sidebar (web Round 9.2 / 9.3).
final class OutlineBookmarkTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func rows(_ debug: XCUIElement) -> [String] {
        QAHelpers.json(debug.label)["outlineRows"] as? [String] ?? []
    }

    private func marks(_ debug: XCUIElement) -> [Int] {
        QAHelpers.json(debug.label)["bookmarks"] as? [Int] ?? []
    }

    func testPDF09_OutlineListsTreeAndJumps() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "3", "-xwPdfText"])
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["pdfAttached"] as? Bool) == true }, debug.label)
        app.buttons["toolbar-pages"].tap()
        app.buttons["Outline"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            report["sidebarTab"] as? String == "outline" && (report["outlineRows"] as? [String]) == ["Chapter 1", "Chapter 2"]
        }, debug.label)

        // Chapter 3 is nested under Chapter 1.
        app.buttons["Expand Chapter 1"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { _ in self.rows(debug) == ["Chapter 1", "Chapter 3", "Chapter 2"] }, debug.label)
        app.cells["outline-0.0"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "page") == 3 }, debug.label)
        app.cells["outline-1"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "page") == 2 }, debug.label)
        app.buttons["Collapse Chapter 1"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { _ in self.rows(debug) == ["Chapter 1", "Chapter 2"] }, debug.label)

        // An outline entry follows its PDF page when the page moves (resolved when tapped).
        app.segmentedControls["sidebar-tabs"].buttons["Pages"].tap()
        QAHelpers.openFileMenuItem(app, "Move page up")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "page") == 1 }, debug.label)
        app.buttons["Outline"].tap()
        app.cells["outline-0"].tap()
        // Chapter 1 is PDF page 1, now model page 2.
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "page") == 2 }, debug.label)
    }

    func testPDF09_NotebookWithoutPdfSaysSo() {
        let (app, debug) = QAHelpers.launchCanvas(blank: true)
        app.buttons["toolbar-pages"].tap()
        app.buttons["Outline"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["sidebarTab"] as? String == "outline" }, debug.label)
        XCTAssertTrue(app.staticTexts["Only PDFs have an outline."].waitForExistence(timeout: 3))
    }

    func testPDF10_BookmarksFollowPagesAndSurviveReload() {
        let args = ["-xwPdfPages", "3", "-xwPdfText"]
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: args)
        app.buttons["toolbar-pages"].tap()

        // From a thumbnail's menu.
        let menu = app.buttons["Page 3 menu"]
        if !menu.waitForExistence(timeout: 3) || !menu.isHittable {
            app.descendants(matching: .any)["page-thumbs"].swipeUp()
        }
        XCTAssertTrue(menu.waitForExistence(timeout: 3))
        menu.tap()
        app.buttons["Bookmark"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { _ in self.marks(debug) == [2] }, debug.label)
        XCTAssertTrue(app.staticTexts["page-bookmark-3"].exists || app.descendants(matching: .any)["page-bookmark-3"].exists)

        // From the Bookmarks tab, for the page in view, with a label.
        app.buttons["Bookmarks"].tap()
        let toggle = app.buttons["bookmark-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        XCTAssertEqual(toggle.label, "Bookmark page 1")
        toggle.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { _ in self.marks(debug) == [0, 2] }, debug.label)
        XCTAssertEqual(toggle.label, "Remove bookmark on page 1")
        let label = app.textFields["bookmark-label-3"]
        XCTAssertTrue(label.waitForExistence(timeout: 3))
        label.tap()
        label.typeText("Momentum\n")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            (report["bookmarkLabels"] as? [String]) == ["", "Momentum"]
        }, debug.label)

        // A bookmark follows its page through a move and its undo.
        QAHelpers.openFileMenuItem(app, "Move page down")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { _ in self.marks(debug) == [1, 2] }, debug.label)
        app.buttons.matching(identifier: "undo").element(boundBy: 0).tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { _ in self.marks(debug) == [0, 2] }, debug.label)

        // Jump from the list.
        app.buttons["bookmark-go-3"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "page") == 3 }, debug.label)

        // Reload: the bookmarks and the label come back.
        app.terminate()
        let (again, debug2) = QAHelpers.launchCanvas(blank: false, extra: args + ["-xwKeepPrefs"])
        XCTAssertTrue(QAHelpers.waitUntil(debug2) { report in
            (report["bookmarks"] as? [Int]) == [0, 2] && (report["bookmarkLabels"] as? [String]) == ["", "Momentum"]
        }, debug2.label)

        // Remove one from the list.
        again.buttons["toolbar-pages"].tap()
        again.buttons["Bookmarks"].tap()
        again.buttons["bookmark-remove-1"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug2) { ($0["bookmarks"] as? [Int]) == [2] }, debug2.label)
    }
}
