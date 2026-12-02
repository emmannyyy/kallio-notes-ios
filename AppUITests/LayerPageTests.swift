import XCTest

/// Layers and page actions. Port of the M4i checks.
final class LayerPageTests: XCTestCase {
    func testAddLayerHideInkAndSaveWithoutVisibility() {
        let app = launch(["-xwUITest", "1"])
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(waitUntil(debug) { number($0, "tilesReady") > 0 })
        app.buttons["force-rerender"].tap()
        XCTAssertTrue(waitUntil(debug) { !tileHashes($0).isEmpty })
        let before = tileHashes(json(debug.label))
        let beforeVisible = ints(json(debug.label), "visibleStrokes")
        XCTAssertGreaterThan(beforeVisible.first ?? 0, 0)

        openFileItem(app, "Layers")
        XCTAssertTrue(app.buttons["Add layer"].waitForExistence(timeout: 5))
        app.buttons["Add layer"].tap()
        app.buttons["Rename layer 2"].tap()
        let field = app.textFields["Layer name"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("Marks\n")
        XCTAssertTrue(waitUntil(debug) {
            ($0["layerDump"] as? String ?? "").contains("name=\"Marks\"")
        })
        let saved = json(debug.label)["layerDump"] as? String ?? ""
        XCTAssertFalse(saved.contains("visible"), saved)
        XCTAssertEqual((json(debug.label)["layerDump"] as? String ?? "").components(separatedBy: "<layer").count - 1, 2)

        app.buttons["Hide layer 1"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 12) { report in
            ints(report, "visibleStrokes").first == 0 && tileHashes(report) != before && !tileHashes(report).isEmpty
        }, debug.label)
    }

    func testSecondNotebookStillHasLayersAndTheSidebar() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1"]
        app.launch()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        app.buttons["new-notebook"].tap()
        XCTAssertTrue(app.buttons["Blank notebook"].waitForExistence(timeout: 5))
        app.buttons["Blank notebook"].tap()
        XCTAssertTrue(app.buttons["create-blank-notebook"].waitForExistence(timeout: 5))
        app.buttons["create-blank-notebook"].tap()
        let first = app.staticTexts["xw-debug"]
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(first) { number($0, "pageCount") >= 1 })
        app.buttons["toolbar-documents"].tap()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        app.buttons["new-notebook"].tap()
        XCTAssertTrue(app.buttons["Blank notebook"].waitForExistence(timeout: 5))
        app.buttons["Blank notebook"].tap()
        XCTAssertTrue(app.buttons["create-blank-notebook"].waitForExistence(timeout: 5))
        app.buttons["create-blank-notebook"].tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug) { number($0, "pageCount") >= 1 && ($0["settled"] as? Bool) == true })

        openFileItem(app, "Layers")
        XCTAssertTrue(app.buttons["Add layer"].waitForExistence(timeout: 5))
        app.buttons["Add layer"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 12) { report in
            (report["layerDump"] as? String ?? "").components(separatedBy: "<layer").count - 1 == 2
        }, debug.label)

        app.buttons["toolbar-pages"].tap()
        XCTAssertTrue(
            app.otherElements["page-sidebar"].waitForExistence(timeout: 5)
                || app.descendants(matching: .any)["page-sidebar"].waitForExistence(timeout: 3)
        )
        XCTAssertTrue(app.descendants(matching: .any)["page-thumb-1"].waitForExistence(timeout: 5))
    }

    func testInsertLinedPageAfterPdfAndDeleteUndoRedo() {
        let app = launch(["-xwUITest", "1"])
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(app.buttons["new-from-pdf"].waitForExistence(timeout: 8))
        app.buttons["new-from-pdf"].tap()
        XCTAssertTrue(waitUntil(debug) { number($0, "pageCount") == 3 && ($0["pdfAttached"] as? Bool) == true })
        let sourcePage = Int(number(json(debug.label), "page"))
        let source = backgrounds(json(debug.label))[sourcePage - 1]
        XCTAssertTrue(source.hasPrefix("pdf:"), source)

        openFileItem(app, "Insert page after")
        XCTAssertTrue(waitUntil(debug) { number($0, "pageCount") == 4 })
        let pages = backgrounds(json(debug.label))
        XCTAssertEqual(pages.count, 4)
        let inserted = pages[sourcePage]
        XCTAssertTrue(inserted.hasPrefix("solid:lined:#ffffffff:"), inserted)
        XCTAssertEqual(inserted.split(separator: ":").last, source.split(separator: ":").last)

        let indicator = app.staticTexts["page-indicator"]
        let countBeforeDelete = indicator.label
        openFileItem(app, "Delete page…")
        let confirm = app.buttons["Delete page"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(waitUntil(debug) { number($0, "pageCount") == 3 })
        XCTAssertTrue(indicator.label.hasSuffix(" / 3"), indicator.label)
        XCTAssertNotEqual(indicator.label, countBeforeDelete)

        app.buttons["undo"].tap()
        XCTAssertTrue(waitUntil(debug) { number($0, "pageCount") == 4 })
        XCTAssertTrue(indicator.label.hasSuffix(" / 4"), indicator.label)
        app.buttons["redo"].tap()
        XCTAssertTrue(waitUntil(debug) { number($0, "pageCount") == 3 })
        XCTAssertTrue(indicator.label.hasSuffix(" / 3"), indicator.label)
    }

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        XCTAssertTrue(app.staticTexts["xw-debug"].waitForExistence(timeout: 20))
        return app
    }
}

/// Page sidebar, reorder, and paper templates.
final class PageSidebarTests: XCTestCase {
    func testSidebarRendersFewThumbnailsAndJumps() {
        let app = launch(["-xwUITest", "1", "-xwPages", "20"])
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(waitUntil(debug) { number($0, "pageCount") == 20 && ($0["settled"] as? Bool) == true })
        app.buttons["toolbar-pages"].tap()
        XCTAssertTrue(app.otherElements["page-sidebar"].waitForExistence(timeout: 5)
            || app.descendants(matching: .any)["page-sidebar"].waitForExistence(timeout: 3))
        XCTAssertTrue(waitUntil(debug, timeout: 10) { number($0, "previewRenders") > 0 }, debug.label)
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        XCTAssertLessThanOrEqual(number(json(debug.label), "previewRenders"), 12, debug.label)
        let shown = app.descendants(matching: .any)["page-thumb-15"]
        var swipes = 0
        while !shown.exists && swipes < 14 {
            app.descendants(matching: .any)["page-thumbs"].swipeUp()
            swipes += 1
        }
        XCTAssertTrue(shown.waitForExistence(timeout: 3))
        shown.tap()
        let indicator = app.staticTexts["page-indicator"]
        XCTAssertTrue(waitUntil(debug) { number($0, "page") == 15 })
        XCTAssertTrue(indicator.label.hasPrefix("15 /"), indicator.label)
    }

    func testDragReorderUndoAndGraphPage() {
        let app = launch(["-xwUITest", "1", "-xwMarkedPages", "1", "-xwSampleRuling", "1"])
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(waitUntil(debug) { ($0["writtenMarks"] as? String) == "1,2,3" })
        app.buttons["toolbar-pages"].tap()
        let third = app.descendants(matching: .any)["page-thumb-3"]
        let first = app.descendants(matching: .any)["page-thumb-1"]
        XCTAssertTrue(third.waitForExistence(timeout: 5))
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        third.press(forDuration: 0.7, thenDragTo: first)
        XCTAssertTrue(waitUntil(debug, timeout: 8) { ($0["writtenMarks"] as? String) == "3,1,2" }, debug.label)
        app.buttons["undo"].tap()
        XCTAssertTrue(waitUntil(debug) { ($0["writtenMarks"] as? String) == "1,2,3" }, debug.label)

        app.buttons["add-page"].tap()
        XCTAssertTrue(app.buttons["Graph"].waitForExistence(timeout: 5))
        app.buttons["Graph"].tap()
        app.buttons["Insert template"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 8) { report in
            number(report, "pageCount") == 4
                && (report["pageBackgrounds"] as? String ?? "").contains("solid:graph:#ffffffff:")
                && number(report, "rulingPixels") > 30
        }, debug.label)
    }

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        XCTAssertTrue(app.staticTexts["xw-debug"].waitForExistence(timeout: 20))
        return app
    }
}

private func openFileItem(_ app: XCUIApplication, _ title: String) {
    app.buttons["tool-options"].tap()
    let button = app.buttons[title]
    let item = app.menuItems[title]
    if button.waitForExistence(timeout: 3) {
        button.tap()
    } else {
        XCTAssertTrue(item.waitForExistence(timeout: 3), title)
        item.tap()
    }
}

private func json(_ raw: String) -> [String: Any] {
    guard let data = raw.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
    return object
}

private func number(_ report: [String: Any], _ key: String) -> Double {
    (report[key] as? NSNumber)?.doubleValue ?? 0
}

private func ints(_ report: [String: Any], _ key: String) -> [Int] {
    (report[key] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
}

private func tileHashes(_ report: [String: Any]) -> [String: String] {
    report["tileHashes"] as? [String: String] ?? [:]
}

private func backgrounds(_ report: [String: Any]) -> [String] {
    (report["pageBackgrounds"] as? String ?? "").split(separator: "|").map(String.init)
}

@discardableResult
private func waitUntil(
    _ debug: XCUIElement,
    timeout: TimeInterval = 8,
    _ body: @escaping ([String: Any]) -> Bool
) -> Bool {
    let predicate = NSPredicate { _, _ in body(json(debug.label)) }
    return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout) == .completed
}
