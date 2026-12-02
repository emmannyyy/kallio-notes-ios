import XCTest

/// Covers Items 5, 6, and 7 (web #5, #6, #7):
/// - Import from Xournal++ with `.xopp` + PDF paired, and with blank-paper `.xopp`.
/// - Missing PDF modal dialog: Choose PDF, page-count mismatch warning ("Use it anyway"),
///   and Continue on blank pages + Dismissable reminder bar.
/// - Re-opening the same PDF: "Continue your notes" vs "Start a fresh copy".
final class XournalImportAndPdfFlowTests: XCTestCase {
    func testImportFromXournalPairedOpensWithPdfBackground() {
        let app = launchLibrary(extra: ["-xwImportTestMode", "paired"])
        openXournalImportAndChoose(app)

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 25) { report in
            number(report, "pageCount") == 3
                && report["pdfAttached"] as? Bool == true
                && strokes(report) == [1, 0, 0]
        }, debug.label)
        XCTAssertFalse(app.otherElements["missing-pdf-dialog"].exists)
    }

    func testImportFromXournalBlankOpensWithoutMissingDialog() {
        let app = launchLibrary(extra: ["-xwImportTestMode", "blank"])
        openXournalImportAndChoose(app)

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            number(report, "pageCount") == 1 && strokes(report) == [12]
        }, debug.label)
        XCTAssertFalse(app.otherElements["missing-pdf-dialog"].exists)
    }

    func testMissingPdfDialogContinueDismissAndChoosePdf() {
        let app = launchLibrary(extra: ["-xwImportTestMode", "missing"])
        openXournalImportAndChoose(app)

        let continueBlank = app.buttons["missing-pdf-continue"]
        XCTAssertTrue(continueBlank.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["missing-pdf-choose"].exists)
        continueBlank.tap()

        // Reminder bar appears with Choose PDF and Dismiss.
        let banner = app.staticTexts["missing-pdf"]
        XCTAssertTrue(banner.waitForExistence(timeout: 8))
        XCTAssertTrue(banner.label.contains("three-pages.pdf is missing"), banner.label)
        let dismiss = app.buttons["dismiss-missing-pdf"]
        XCTAssertTrue(dismiss.waitForExistence(timeout: 5))
        dismiss.tap()
        XCTAssertFalse(banner.exists)

        // Close the tab and reopen: missing PDF dialog returns because nothing was deleted.
        // (Library alone keeps the tab open, dismissed reminder and all — tabs, #15.)
        let openId = json(app.staticTexts["xw-debug"].label)["notebookId"] as? String ?? ""
        XCTAssertFalse(openId.isEmpty)
        let closeTab = app.buttons["tab-close-\(openId)"]
        XCTAssertTrue(closeTab.waitForExistence(timeout: 5))
        closeTab.tap()
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'notebook-'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        card.tap()

        let choosePdf = app.buttons["missing-pdf-choose"]
        XCTAssertTrue(choosePdf.waitForExistence(timeout: 20))
        choosePdf.tap()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 25) { report in
            report["pdfAttached"] as? Bool == true
                && number(report, "pageCount") == 3
                && strokes(report) == [1, 0, 0]
        }, debug.label)
    }

    func testMissingPdfPageCountMismatchWarnsAndAllowsUseAnyway() {
        let app = launchLibrary(extra: ["-xwImportTestMode", "missing-mismatch"])
        openXournalImportAndChoose(app)

        let choosePdf = app.buttons["missing-pdf-choose"]
        XCTAssertTrue(choosePdf.waitForExistence(timeout: 20))
        choosePdf.tap()

        let useAnyway = app.buttons["wrong-pages-use-anyway"]
        XCTAssertTrue(useAnyway.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["wrong-pages-choose-another"].exists)
        useAnyway.tap()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 25) { report in
            report["pdfAttached"] as? Bool == true && number(report, "pageCount") == 2
        }, debug.label)
    }

    func testReopeningSamePdfOffersContinueAndFreshCopy() {
        let app = launchLibrary()
        app.newNotebookFromPdf()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 25) { report in
            number(report, "pageCount") == 3 && report["pdfAttached"] as? Bool == true
        }, debug.label)

        // Draw a stroke on page 2 and go back to the library.
        XCTAssertTrue(app.buttons["debug-draw"].waitForExistence(timeout: 10))
        app.buttons["debug-draw"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 15) { strokes($0) == [0, 1, 0] }, debug.label)
        let firstId = json(debug.label)["notebookId"] as? String ?? ""
        XCTAssertFalse(firstId.isEmpty, debug.label)

        app.buttons["toolbar-documents"].tap()

        // Open the same PDF again -> prompt offers Continue your notes / Start a fresh copy.
        app.newNotebookFromPdf()
        let continueBtn = app.buttons["same-pdf-continue"]
        XCTAssertTrue(continueBtn.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["same-pdf-fresh"].exists)
        continueBtn.tap()

        let reopened = app.staticTexts["xw-debug"]
        XCTAssertTrue(reopened.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(reopened, timeout: 20) { report in
            (report["notebookId"] as? String) == firstId && strokes(report) == [0, 1, 0]
        }, reopened.label)

        // Back again -> pick Start a fresh copy -> new notebook with 0 strokes.
        app.buttons["toolbar-documents"].tap()
        app.newNotebookFromPdf()
        let freshBtn = app.buttons["same-pdf-fresh"]
        XCTAssertTrue(freshBtn.waitForExistence(timeout: 15))
        freshBtn.tap()

        let freshDebug = app.staticTexts["xw-debug"]
        XCTAssertTrue(freshDebug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(freshDebug, timeout: 25) { report in
            let id = report["notebookId"] as? String ?? ""
            return !id.isEmpty && id != firstId && strokes(report) == [0, 0, 0]
        }, freshDebug.label)
    }

    private func launchLibrary(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["library-more"].waitForExistence(timeout: 20))
        return app
    }

    private func openXournalImportAndChoose(_ app: XCUIApplication) {
        app.buttons["library-more"].tap()
        let item = app.buttons["Import from Xournal++"]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
        let choose = app.buttons["import-xopp-choose"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        choose.tap()
    }

    private func waitUntil(
        _ debug: XCUIElement,
        timeout: TimeInterval = 15,
        _ match: @escaping ([String: Any]) -> Bool
    ) -> Bool {
        let predicate = NSPredicate { _, _ in match(json(debug.label)) }
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout) == .completed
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

private func strokes(_ object: [String: Any]) -> [Int] {
    (object["strokes"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
}

private extension XCUIApplication {
    func tapNewMenuItem(_ label: String) {
        let menu = buttons["new-notebook"]
        XCTAssertTrue(menu.waitForExistence(timeout: 20))
        menu.tap()
        let item = buttons[label]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
    }

    func newNotebookFromPdf() { tapNewMenuItem("Notebook from a PDF") }

    func newBlankNotebook() {
        tapNewMenuItem("Blank notebook")
        let create = buttons["create-blank-notebook"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
    }
}
