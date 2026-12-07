import XCTest

/// PDF-09 (Contents: the PDF's table of contents) and PDF-10 (page bookmarks): the Pages sidebar and
/// the bookmark ribbon on each page. A pencil on the ribbon cannot be synthesised here; that it never
/// toggles is covered by `PageRibbonTests` (XoppCore).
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
        app.buttons["Contents"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            report["sidebarTab"] as? String == "outline" && (report["outlineRows"] as? [String]) == ["Chapter 1", "Chapter 2"]
        }, debug.label)
        XCTAssertTrue(app.staticTexts["The PDF's own table of contents. Tap a heading to go there."].exists)
        XCTAssertEqual(app.cells["outline-1"].value as? String, "p. 2")
        XCTAssertEqual(QAHelpers.json(debug.label)["outlineCurrent"] as? String, "Chapter 1")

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
        app.buttons["Contents"].tap()
        app.cells["outline-0"].tap()
        // Chapter 1 is PDF page 1, now model page 2.
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "page") == 2 }, debug.label)
    }

    func testPDF09_NotebookWithoutPdfSaysSo() {
        let (app, debug) = QAHelpers.launchCanvas(blank: true)
        app.buttons["toolbar-pages"].tap()
        app.buttons["Contents"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["sidebarTab"] as? String == "outline" }, debug.label)
        XCTAssertTrue(app.staticTexts["No contents"].waitForExistence(timeout: 3))
        XCTAssertEqual(
            app.staticTexts["outline-empty"].label,
            "Contents come from a PDF's built-in table of contents. This notebook has no PDF. To mark pages yourself, use Bookmarks."
        )
        app.buttons["Go to Bookmarks"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["sidebarTab"] as? String == "bookmarks" }, debug.label)
        XCTAssertTrue(app.staticTexts["No bookmarks yet"].waitForExistence(timeout: 3))
        XCTAssertEqual(
            app.staticTexts["bookmark-empty"].label,
            "Tap the ribbon at the top-right corner of any page to bookmark it. Bookmarked pages show up here."
        )
    }

    func testPDF09_PdfWithoutContentsSaysSo() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "3"])
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["pdfAttached"] as? Bool) == true }, debug.label)
        app.buttons["toolbar-pages"].tap()
        app.buttons["Contents"].tap()
        XCTAssertTrue(app.staticTexts["This PDF has no table of contents"].waitForExistence(timeout: 3))
        XCTAssertEqual(
            app.staticTexts["outline-empty"].label,
            "Contents come from a PDF's built-in table of contents. To mark pages yourself, use Bookmarks."
        )
        XCTAssertTrue(app.buttons["Go to Bookmarks"].exists)
    }

    func testPDF10_RibbonTapTogglesAndMarksTheThumbnail() {
        let (app, debug) = QAHelpers.launchCanvas(blank: true)
        let ribbon = app.descendants(matching: .any)["page-ribbon-1"]
        XCTAssertTrue(ribbon.waitForExistence(timeout: 5), debug.label)
        XCTAssertEqual(ribbon.label, "Bookmark page 1")
        XCTAssertEqual(ribbon.value as? String, "off")
        let centre = ribbon.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        centre.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            (report["bookmarks"] as? [Int]) == [0] && report["bookmarkToast"] as? String == "Page 1 bookmarked"
        }, debug.label)
        XCTAssertEqual(ribbon.label, "Remove bookmark from page 1")
        XCTAssertEqual(ribbon.value as? String, "on")
        app.buttons["toolbar-pages"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["page-bookmark-1"].waitForExistence(timeout: 3))
        app.buttons["toolbar-pages"].tap()
        centre.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            (report["bookmarks"] as? [Int]) == [] && report["bookmarkToast"] as? String == "Bookmark removed"
        }, debug.label)
        // The message leaves on its own.
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["bookmarkToast"] as? String == "" }, debug.label)
    }

    func testPDF10_RibbonTapWithFingerDrawsLeavesNoInk() {
        let (app, debug) = QAHelpers.launchCanvas(blank: true)
        QAHelpers.setFingerDraws(app, debug: debug, on: true)
        let before = QAHelpers.json(debug.label)["documentXMLHash"] as? String
        XCTAssertNotNil(before)
        app.descendants(matching: .any)["page-ribbon-1"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["bookmarks"] as? [Int]) == [0] }, debug.label)
        XCTAssertEqual(QAHelpers.json(debug.label)["documentXMLHash"] as? String, before)
    }

    func testPDF10_CommandDAndFileMenuToggleThePageInView() {
        let (app, debug) = QAHelpers.launchCanvas(blank: true)
        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["bookmarks"] as? [Int]) == [0] }, debug.label)
        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["bookmarks"] as? [Int]) == [] }, debug.label)
        QAHelpers.openFileMenuItem(app, "Bookmark this page")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["bookmarks"] as? [Int]) == [0] }, debug.label)
        QAHelpers.openFileMenuItem(app, "Remove bookmark")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["bookmarks"] as? [Int]) == [] }, debug.label)
    }

    func testPDF10_NoRibbonOnAWhiteboard() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwWhiteboard", "1"])
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["ribbons"] as? [Int]) == [] }, debug.label)
        XCTAssertFalse(app.descendants(matching: .any)["page-ribbon-1"].exists)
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
        XCTAssertEqual(toggle.label, "Remove bookmark from page 1")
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
