import XCTest

/// Tests the editor Share button/menu, Share as PDF, Save a copy, Export for Xournal++ (.zip/.xopp),
/// and the library card Save a copy action (`docs/SHARING.md`).
final class ShareExportTests: XCTestCase {
    func testToolbarShareMenuOrderHintsAndBlankPaperExport() {
        let app = launchLibrary()
        app.newBlankNotebook()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))

        let share = app.buttons["toolbar-share"]
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        XCTAssertEqual(share.label, "Share")
        share.tap()

        let pdfItem = app.buttons["share-action-pdf"]
        let printItem = app.buttons["share-action-print"]
        let copyItem = app.buttons["share-action-copy"]
        let xournalItem = app.buttons["share-action-xournal"]
        XCTAssertTrue(pdfItem.waitForExistence(timeout: 5))
        XCTAssertEqual(pdfItem.label, "Share as PDF")
        XCTAssertEqual(pdfItem.value as? String, "Your pages with your writing on them")
        XCTAssertEqual(printItem.label, "Print")
        XCTAssertEqual(printItem.value as? String, "Send your pages to a printer")
        XCTAssertEqual(copyItem.label, "Save a copy")
        XCTAssertEqual(copyItem.value as? String, "Keep a backup of this notebook on your device")
        XCTAssertEqual(xournalItem.label, "Export for Xournal++")
        XCTAssertEqual(xournalItem.value as? String, "The .xopp file")

        // Verify top-to-bottom visual order.
        XCTAssertLessThan(pdfItem.frame.minY, printItem.frame.minY)
        XCTAssertLessThan(printItem.frame.minY, copyItem.frame.minY)
        XCTAssertLessThan(copyItem.frame.minY, xournalItem.frame.minY)

        // Blank paper exports bare .xopp.
        xournalItem.tap()
        XCTAssertTrue(waitForShareSheet(app))
        XCTAssertTrue(waitUntil(debug, timeout: 15) { report in
            report["shareName"] as? String == "Untitled.xopp"
                && (report["shareEntries"] as? String ?? "").isEmpty
        }, debug.label)

        dismissShareSheet(app)

        // Save a copy on blank paper produces dated .xopp.
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        share.tap()
        XCTAssertTrue(copyItem.waitForExistence(timeout: 5))
        copyItem.tap()
        XCTAssertTrue(waitForShareSheet(app))
        let expectedDated = "Untitled (\(todayStamp())).xopp"
        XCTAssertTrue(waitUntil(debug, timeout: 15) { report in
            report["shareName"] as? String == expectedDated
                && (report["shareEntries"] as? String ?? "").isEmpty
        }, debug.label)
    }

    func testPdfNotebookShareMenuExportsZipAndFlattenedPdf() {
        let app = launchLibrary()
        app.newNotebookFromPdf()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 25) { report in
            report["pdfAttached"] as? Bool == true && number(report, "pageCount") == 3
        }, debug.label)

        // Draw a stroke so the exported notebook has ink.
        XCTAssertTrue(app.buttons["debug-draw"].waitForExistence(timeout: 10))
        app.buttons["debug-draw"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 15) { report in
            strokes(report).reduce(0, +) >= 1
        }, debug.label)

        let share = app.buttons["toolbar-share"]
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        share.tap()

        let xournalItem = app.buttons["share-action-xournal"]
        XCTAssertTrue(xournalItem.waitForExistence(timeout: 5))
        XCTAssertEqual(xournalItem.value as? String, "A .zip with the .xopp file and its PDF")
        xournalItem.tap()

        XCTAssertTrue(waitForShareSheet(app))
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["shareName"] as? String == "three-pages.zip"
                && report["shareEntries"] as? String == "three-pages.xopp|three-pages.pdf"
        }, debug.label)

        dismissShareSheet(app)

        // Share as PDF produces <name>.pdf.
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        share.tap()
        let pdfItem = app.buttons["share-action-pdf"]
        XCTAssertTrue(pdfItem.waitForExistence(timeout: 5))
        pdfItem.tap()
        XCTAssertTrue(waitForShareSheet(app))
        XCTAssertTrue(waitUntil(debug, timeout: 20) { report in
            report["shareName"] as? String == "three-pages.pdf"
        }, debug.label)
    }

    func testLibraryCardSaveACopyOpensShareSheet() {
        let app = launchLibrary()
        app.newBlankNotebook()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        let back = app.buttons["toolbar-documents"]
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        back.tap()

        let actions = app.buttons["Actions for Untitled"]
        XCTAssertTrue(actions.waitForExistence(timeout: 20))
        actions.tap()

        let saveCopy = app.buttons["Save a copy"]
        XCTAssertTrue(saveCopy.waitForExistence(timeout: 5))
        saveCopy.tap()

        XCTAssertTrue(waitForShareSheet(app))
    }

    private func launchLibrary() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1"]
        app.launch()
        return app
    }

    private func waitForShareSheet(_ app: XCUIApplication) -> Bool {
        let predicate = NSPredicate { _, _ in
            app.otherElements["ActivityListView"].exists
                || app.buttons["Copy"].exists
                || app.buttons["Save to Files"].exists
                || app.navigationBars.buttons["Close"].exists
        }
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: 20) == .completed
    }

    private func dismissShareSheet(_ app: XCUIApplication) {
        let close = app.navigationBars.buttons["Close"]
        if close.exists && close.isHittable {
            close.tap()
        } else {
            // Tap far left of canvas to dismiss the iPad share popover.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        }
        let gone = NSPredicate { _, _ in
            !app.otherElements["ActivityListView"].exists
        }
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: nil)], timeout: 8)
    }

    private func todayStamp() -> String {
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d-%02d-%02d", comps.year ?? 1980, comps.month ?? 1, comps.day ?? 1)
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
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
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
