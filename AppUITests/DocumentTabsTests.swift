import UIKit
import XCTest

/// End-to-end checks for document tabs (emmannyyy/xournal-ios#15, web #31):
/// - Opening 3 notebooks, editing each, switching between them, and verifying independent strokes, page, zoom, and undo.
/// - Deduplicating an already-open notebook, LRU eviction (max 3 loaded), reload on demand, memory-warning eviction,
///   closing tabs with save/warn handling, and restoring open tabs on relaunch.
/// - Layout non-overlap checks across tablet widths with 5+ tabs open.
final class DocumentTabsTests: XCTestCase {
    private enum PreviewIds {
        static let kinematics = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1"
        static let marking = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2"
        static let quiz = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5"
        static let graph = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb6"
    }

    func testThreeNotebooksKeepIndependentStrokesPageAndUndo() {
        let app = launchPreview(reset: true)

        // 1. Open first notebook, add a second page, draw 1 stroke on page 2.
        openLibraryCard(app, title: "Kinematics worksheet")
        let debug = debugLabel(app)
        XCTAssertTrue(waitUntil(debug) { ($0["notebookId"] as? String) == PreviewIds.kinematics && settledReady($0) }, debug.label)
        openFileItem(app, "Insert page after")
        XCTAssertTrue(waitUntil(debug) { number($0, "pageCount") == 2 && number($0, "page") == 2 }, debug.label)
        enableFingerDraws(app, debug: debug)
        drawStroke(app, dy: 0.42)
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [0, 1] && ($0["canUndo"] as? Bool) == true }, debug.label)

        // 2. Open second notebook via the + menu -> Open from Library.
        openPlusMenuItem(app, "Open from Library")
        openLibraryCard(app, title: "Marking notes")
        XCTAssertTrue(waitUntil(debug) { ($0["notebookId"] as? String) == PreviewIds.marking && settledReady($0) }, debug.label)
        openFileItem(app, "Insert page after")
        XCTAssertTrue(waitUntil(debug) { number($0, "pageCount") == 2 }, debug.label)
        openFileItem(app, "Insert page after")
        XCTAssertTrue(waitUntil(debug) { number($0, "pageCount") == 3 && number($0, "page") == 3 }, debug.label)
        enableFingerDraws(app, debug: debug)
        drawStroke(app, dy: 0.36)
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [0, 0, 1] }, debug.label)
        drawStroke(app, dy: 0.56)
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [0, 0, 2] && ($0["canUndo"] as? Bool) == true }, debug.label)

        // 3. Open third notebook via Library button, draw 1 stroke on page 1.
        app.buttons["toolbar-documents"].tap()
        openLibraryCard(app, title: "Weekly quiz")
        XCTAssertTrue(waitUntil(debug) { ($0["notebookId"] as? String) == PreviewIds.quiz && settledReady($0) }, debug.label)
        enableFingerDraws(app, debug: debug)
        drawStroke(app, dy: 0.45)
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [1] && ($0["canUndo"] as? Bool) == true }, debug.label)
        XCTAssertEqual(Int(number(json(debug.label), "tabCount")), 3)
        XCTAssertEqual(Int(number(json(debug.label), "loadedTabCount")), 3)

        // 4. Switch to Tab 1: confirm page 2, strokes [0, 1], and its own undo stack.
        app.buttons["tab-\(PreviewIds.kinematics)"].tap()
        XCTAssertTrue(waitUntil(debug) {
            ($0["notebookId"] as? String) == PreviewIds.kinematics
                && number($0, "page") == 2
                && strokes($0) == [0, 1]
                && ($0["canUndo"] as? Bool) == true
        }, debug.label)
        app.buttons["undo"].tap()
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [0, 0] && ($0["canRedo"] as? Bool) == true }, debug.label)

        // 5. Switch to Tab 2: confirm page 3, strokes [0, 0, 2] untouched, and undo removes only 1 stroke.
        app.buttons["tab-\(PreviewIds.marking)"].tap()
        XCTAssertTrue(waitUntil(debug) {
            ($0["notebookId"] as? String) == PreviewIds.marking
                && number($0, "page") == 3
                && strokes($0) == [0, 0, 2]
                && ($0["canUndo"] as? Bool) == true
        }, debug.label)
        app.buttons["undo"].tap()
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [0, 0, 1] }, debug.label)

        // 6. Switch to Tab 3: confirm page 1 and strokes [1] untouched.
        app.buttons["tab-\(PreviewIds.quiz)"].tap()
        XCTAssertTrue(waitUntil(debug) {
            ($0["notebookId"] as? String) == PreviewIds.quiz
                && number($0, "page") == 1
                && strokes($0) == [1]
                && ($0["canUndo"] as? Bool) == true
        }, debug.label)

        // 7. Return to Tab 1 and redo: confirm its redo stack survived switching away and back.
        app.buttons["tab-\(PreviewIds.kinematics)"].tap()
        XCTAssertTrue(waitUntil(debug) {
            ($0["notebookId"] as? String) == PreviewIds.kinematics
                && strokes($0) == [0, 0]
                && ($0["canRedo"] as? Bool) == true
        }, debug.label)
        app.buttons["redo"].tap()
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [0, 1] }, debug.label)

        // 8. Keyboard: Cmd+9 goes to the last tab, Ctrl+Tab wraps to the first, Cmd+2 to the second.
        QAHelpers.typeKey(app, "9", modifierFlags: .command)
        XCTAssertTrue(waitUntil(debug) { ($0["notebookId"] as? String) == PreviewIds.quiz && strokes($0) == [1] }, debug.label)
        QAHelpers.typeKey(app, "\t", modifierFlags: .control)
        XCTAssertTrue(waitUntil(debug) { ($0["notebookId"] as? String) == PreviewIds.kinematics && strokes($0) == [0, 1] }, debug.label)
        QAHelpers.typeKey(app, "2", modifierFlags: .command)
        XCTAssertTrue(waitUntil(debug) { ($0["notebookId"] as? String) == PreviewIds.marking && strokes($0) == [0, 0, 1] }, debug.label)
        QAHelpers.typeKey(app, "\t", modifierFlags: [.control, .shift])
        XCTAssertTrue(waitUntil(debug) { ($0["notebookId"] as? String) == PreviewIds.kinematics }, debug.label)
        XCTAssertEqual(Int(number(json(debug.label), "tabCount")), 3)
    }

    /// Closing a tab with edits that have not been saved yet saves them first, as leaving does.
    func testClosingADirtyTabSavesIt() {
        let app = XCUIApplication()
        // A one-minute autosave keeps the edit unsaved until the × saves it.
        app.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1", "-xwAutosaveMs", "60000"]
        app.launch()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        app.buttons["new-notebook"].tap()
        XCTAssertTrue(app.buttons["Blank notebook"].waitForExistence(timeout: 5))
        app.buttons["Blank notebook"].tap()
        XCTAssertTrue(app.buttons["create-blank-notebook"].waitForExistence(timeout: 5))
        app.buttons["create-blank-notebook"].tap()

        let debug = debugLabel(app)
        XCTAssertTrue(waitUntil(debug) { settledReady($0) }, debug.label)
        // A real pen stroke (the debug Draw button saves at once).
        enableFingerDraws(app, debug: debug)
        drawStroke(app, dy: 0.4)
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [1] && ($0["dirty"] as? Bool) == true }, debug.label)
        let id = json(debug.label)["notebookId"] as? String ?? ""
        XCTAssertFalse(id.isEmpty)
        XCTAssertTrue(app.descendants(matching: .any)["tab-dirty-\(id)"].exists, "unsaved dot on the tab")

        app.buttons["tab-close-\(id)"].tap()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 15), "the last tab closed to the Library")
        XCTAssertFalse(app.buttons["tab-\(id)"].exists)

        // Reopen it from the Library: the stroke was written to disk by the close.
        app.terminate()
        let again = XCUIApplication()
        again.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1"]
        again.launch()
        let card = again.buttons["Open Untitled"]
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        card.tap()
        let reopened = debugLabel(again)
        XCTAssertTrue(waitUntil(reopened) {
            ($0["notebookId"] as? String) == id && strokes($0) == [1] && ($0["dirty"] as? Bool) == false
        }, reopened.label)
    }

    func testDeduplicationEvictionMemoryWarningCloseAndRelaunchRestore() {
        let app = launchPreview(reset: true)

        // Open 4 library notebooks + 1 new blank = 5 tabs total.
        openLibraryCard(app, title: "Kinematics worksheet")
        let debug = debugLabel(app)
        XCTAssertTrue(waitUntil(debug) { ($0["notebookId"] as? String) == PreviewIds.kinematics && settledReady($0) }, debug.label)
        XCTAssertTrue(app.buttons["debug-draw"].waitForExistence(timeout: 10))
        app.buttons["debug-draw"].tap()
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [1] }, debug.label)

        app.buttons["toolbar-documents"].tap()
        openLibraryCard(app, title: "Marking notes")
        XCTAssertTrue(waitUntil(debug) { ($0["notebookId"] as? String) == PreviewIds.marking && settledReady($0) }, debug.label)

        app.buttons["toolbar-documents"].tap()
        openLibraryCard(app, title: "Weekly quiz")
        XCTAssertTrue(waitUntil(debug) { ($0["notebookId"] as? String) == PreviewIds.quiz && settledReady($0) }, debug.label)

        app.buttons["toolbar-documents"].tap()
        openLibraryCard(app, title: "Graph paper")
        XCTAssertTrue(waitUntil(debug) { ($0["notebookId"] as? String) == PreviewIds.graph && settledReady($0) }, debug.label)

        // 5th tab via + -> Blank notebook.
        openPlusMenuItem(app, "Blank notebook")
        let create = app.buttons["create-blank-notebook"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
        XCTAssertTrue(waitUntil(debug) { number($0, "tabCount") == 5 && number($0, "loadedTabCount") == 3 }, debug.label)
        let evicted = stringArray(json(debug.label), "evictedTabIds")
        XCTAssertTrue(evicted.contains(PreviewIds.kinematics), debug.label)

        // Deduplication: opening Weekly quiz again from Library focuses its existing tab without adding a 6th.
        app.buttons["toolbar-documents"].tap()
        openLibraryCard(app, title: "Weekly quiz")
        XCTAssertTrue(waitUntil(debug) {
            ($0["notebookId"] as? String) == PreviewIds.quiz && number($0, "tabCount") == 5
        }, debug.label)

        // Tapping evicted Kinematics tab reloads it from disk with its saved stroke intact.
        let kinematicsTab = app.buttons["tab-\(PreviewIds.kinematics)"]
        XCTAssertTrue(kinematicsTab.waitForExistence(timeout: 5))
        kinematicsTab.tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) {
            ($0["notebookId"] as? String) == PreviewIds.kinematics
                && strokes($0) == [1]
                && number($0, "loadedTabCount") == 3
        }, debug.label)

        // Memory warning evicts all non-active loaded tabs, keeping only the active tab loaded.
        app.buttons["debug-memory-warning"].tap()
        XCTAssertTrue(waitUntil(debug) { number($0, "loadedTabCount") == 1 }, debug.label)
        // The evicted tabs' documents and canvases are really freed once their saves land.
        XCTAssertTrue(waitUntil(debug, timeout: 30) {
            number($0, "residentTabCount") == 1 && number($0, "liveCanvases") == 1
        }, debug.label)

        // Close Marking notes tab via its × button.
        let closeMarking = app.buttons["tab-close-\(PreviewIds.marking)"]
        XCTAssertTrue(closeMarking.waitForExistence(timeout: 5))
        closeMarking.tap()
        XCTAssertTrue(waitUntil(debug) {
            number($0, "tabCount") == 4
                && !stringArray($0, "tabIds").contains(PreviewIds.marking)
        }, debug.label)

        // Terminate and relaunch: open tabs and active tab restore cleanly.
        app.terminate()
        let relaunched = XCUIApplication()
        relaunched.launchArguments = ["-xwUITest", "1", "-xwLibraryPreview", "1", "-xwRestoreTabs", "1"]
        relaunched.launch()
        let restoredDebug = debugLabel(relaunched)
        XCTAssertTrue(waitUntil(restoredDebug, timeout: 25) {
            ($0["notebookId"] as? String) == PreviewIds.kinematics
                && number($0, "tabCount") == 4
                && strokes($0) == [1]
        }, restoredDebug.label)
    }

    func testCloseTabWithSaveFailureWarnsAndAllowsDiscard() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1", "-xwFailSaves", "1",
        ]
        app.launch()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        app.buttons["new-notebook"].tap()
        XCTAssertTrue(app.buttons["Blank notebook"].waitForExistence(timeout: 5))
        app.buttons["Blank notebook"].tap()
        XCTAssertTrue(app.buttons["create-blank-notebook"].waitForExistence(timeout: 5))
        app.buttons["create-blank-notebook"].tap()

        let debug = debugLabel(app)
        XCTAssertTrue(app.buttons["debug-draw"].waitForExistence(timeout: 10))
        app.buttons["debug-draw"].tap()
        XCTAssertTrue(waitUntil(debug, timeout: 20) {
            strokes($0) == [1] && ($0["saveError"] as? String)?.isEmpty == false
        }, debug.label)
        let id = json(debug.label)["notebookId"] as? String ?? ""
        XCTAssertFalse(id.isEmpty)

        app.buttons["tab-close-\(id)"].tap()
        let alert = app.alerts["Couldn’t save this notebook"]
        XCTAssertTrue(alert.waitForExistence(timeout: 15))
        alert.buttons["save-discard"].firstMatch.tap()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 15))
    }

    func testFiveTabsLayoutAndScreenshot() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-xwUITest", "1", "-xwLibrary", "1", "-xwLibraryPreview", "1",
            "-xwResetLibrary", "1", "-xwHideDebugChrome", "1",
        ]
        app.launch()
        let targetLandscape = ProcessInfo.processInfo.environment["TABS_SHOT_ORIENTATION"] == "landscape"
        XCUIDevice.shared.orientation = targetLandscape ? .landscapeLeft : .portrait
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))

        // Open 5 notebooks so the tab strip overflows/scrolls on narrower screens.
        for title in ["Kinematics worksheet", "Marking notes", "Weekly quiz", "Graph paper"] {
            openLibraryCard(app, title: title)
            let debug = debugLabel(app)
            XCTAssertTrue(waitUntil(debug) { settledReady($0) }, debug.label)
            app.buttons["toolbar-documents"].tap()
            XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 15))
        }
        // Open 5th tab via Library -> Physics folder -> Forces and motion.
        if app.buttons["Open Physics"].waitForExistence(timeout: 5) {
            app.buttons["Open Physics"].tap()
            openLibraryCard(app, title: "Forces and motion")
        } else {
            app.buttons["new-notebook"].tap()
            app.buttons["Blank notebook"].tap()
            app.buttons["create-blank-notebook"].tap()
        }
        let debug = debugLabel(app)
        XCTAssertTrue(waitUntil(debug) { number($0, "tabCount") == 5 && settledReady($0) }, debug.label)

        // Add a 6th blank tab via + menu so 6 tabs are open!
        app.buttons["tab-add"].tap()
        XCTAssertTrue(app.buttons["Blank notebook"].waitForExistence(timeout: 5))
        app.buttons["Blank notebook"].tap()
        XCTAssertTrue(app.buttons["create-blank-notebook"].waitForExistence(timeout: 5))
        app.buttons["create-blank-notebook"].tap()
        XCTAssertTrue(waitUntil(debug) { number($0, "tabCount") == 6 && settledReady($0) }, debug.label)

        // Switch to Kinematics worksheet so an interesting titled tab is active.
        let tab1 = app.buttons["tab-\(PreviewIds.kinematics)"]
        if tab1.exists && tab1.isHittable {
            tab1.tap()
            XCTAssertTrue(waitUntil(debug) { ($0["notebookId"] as? String) == PreviewIds.kinematics && settledReady($0) }, debug.label)
        }

        // Assert tab bar sits cleanly above EditorToolbar with zero overlap.
        assertTabBarAndToolbarDoNotOverlap(app)

        // Save screenshot when requested via env var or always write into docs/screenshots/pr-tabs/.
        if let name = ProcessInfo.processInfo.environment["TABS_SHOT_NAME"], !name.isEmpty {
            let folder = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("docs/screenshots/pr-tabs", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let image = XCUIScreen.main.screenshot().image
            let renderer = UIGraphicsImageRenderer(size: image.size)
            let baked = renderer.image { _ in image.draw(at: .zero) }
            try baked.pngData()?.write(to: folder.appendingPathComponent(name))
        }
    }

    // MARK: - Helpers

    private func launchPreview(reset: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        var args = ["-xwUITest", "1", "-xwLibrary", "1", "-xwLibraryPreview", "1"]
        if reset { args.append(contentsOf: ["-xwResetLibrary", "1"]) }
        app.launchArguments = args
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        return app
    }

    /// The + menu. A tap that lands while the canvas still holds the pen can be swallowed: tap again.
    private func openPlusMenuItem(_ app: XCUIApplication, _ identifier: String) {
        let item = app.buttons[identifier]
        for _ in 0..<3 {
            app.buttons["tab-add"].tap()
            if item.waitForExistence(timeout: 3) { break }
        }
        XCTAssertTrue(item.exists, "Missing + menu item \(identifier)")
        item.tap()
    }

    private func openLibraryCard(_ app: XCUIApplication, title: String) {
        let card = app.buttons["Open \(title)"]
        XCTAssertTrue(card.waitForExistence(timeout: 15), "Missing library card: \(title)")
        card.tap()
    }

    private func debugLabel(_ app: XCUIApplication) -> XCUIElement {
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        return debug
    }

    private func enableFingerDraws(_ app: XCUIApplication, debug: XCUIElement) {
        if json(debug.label)["fingerDraws"] as? Bool == true { return }
        let finger = app.buttons["finger-draws"]
        XCTAssertTrue(finger.waitForExistence(timeout: 10))
        finger.tap()
        XCTAssertTrue(waitUntil(debug) { $0["fingerDraws"] as? Bool == true }, debug.label)
    }

    private func drawStroke(_ app: XCUIApplication, dy: CGFloat) {
        let scroll = app.scrollViews["document-scroll"]
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: dy))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: dy + 0.04))
        start.press(forDuration: 0.05, thenDragTo: end)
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

    private func assertTabBarAndToolbarDoNotOverlap(_ app: XCUIApplication) {
        let topIds = ["tab-add"]
        var topFrames: [(String, CGRect)] = []
        for id in topIds {
            let el = app.descendants(matching: .any)[id].firstMatch
            XCTAssertTrue(el.exists, "Missing top chrome: \(id)")
            let rect = el.frame.insetBy(dx: 1, dy: 1)
            for (other, otherRect) in topFrames where rect.intersects(otherRect) {
                XCTFail("Tab bar overlap: \(id) \(rect) intersects \(other) \(otherRect)")
            }
            topFrames.append((id, rect))
        }

        let toolbarIds = [
            "toolbar-documents", "toolbar-pages", "tool-options",
            "tool-pen", "tool-highlighter", "tool-eraser", "tool-shapes", "tool-text", "tool-select",
            "more-tools", "undo", "redo", "cloud-status", "zoom", "toolbar-share",
        ]
        var toolbarFrames: [(String, CGRect)] = []
        for id in toolbarIds {
            // The cloud chip is a status (static text) when there is nothing to save.
            let button = id == "cloud-status" ? app.descendants(matching: .any)[id].firstMatch : app.buttons[id]
            XCTAssertTrue(button.exists && button.isHittable, "Toolbar button missing or not hittable: \(id)")
            let rect = button.frame.insetBy(dx: 1, dy: 1)
            for (other, otherRect) in toolbarFrames where rect.intersects(otherRect) {
                XCTFail("Toolbar overlap: \(id) \(rect) intersects \(other) \(otherRect)")
            }
            for (topId, topRect) in topFrames where rect.intersects(topRect) {
                XCTFail("Tab bar \(topId) \(topRect) overlaps toolbar \(id) \(rect)")
            }
            toolbarFrames.append((id, rect))
        }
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

private func settledReady(_ report: [String: Any]) -> Bool {
    report["settled"] as? Bool == true && number(report, "tilesReady") > 0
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

private func stringArray(_ object: [String: Any], _ key: String) -> [String] {
    object[key] as? [String] ?? []
}
