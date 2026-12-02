import XCTest

/// Before/after screenshots for the polish PR (missing-PDF dialog, reminder strip, PDF covers).
/// Skipped unless `TEST_RUNNER_XW_SHOT_TAG` is set (for example `before` or `after`), so normal
/// UI test runs never rewrite `docs/screenshots/pr-polish/`. iPad Pro 13-inch is shot in
/// landscape, every other iPad in portrait.
final class PolishScreenshotTests: XCTestCase {
    func testCaptureMissingPdfAndCovers() throws {
        let env = ProcessInfo.processInfo.environment
        guard let tag = env["XW_SHOT_TAG"], !tag.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_XW_SHOT_TAG to capture screenshots.")
        }
        continueAfterFailure = false
        let model = env["SIMULATOR_DEVICE_NAME"] ?? UIDevice.current.name
        let landscape = model.contains("13-inch")
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let device = model.contains("mini") ? "mini-portrait" : (landscape ? "pro13-landscape" : "ipad-portrait")
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("docs/screenshots/pr-polish", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func shot(_ name: String) throws {
            sleep(1)
            let data = XCUIScreen.main.screenshot().pngRepresentation
            try data.write(to: folder.appendingPathComponent("\(tag)-\(device)-\(name).png"))
        }

        // A PDF notebook with ink on page 1, then back to the library for its cover.
        let app = XCUIApplication()
        app.launchArguments = [
            "-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1",
            "-xwHideDebugChrome", "1", "-xwFingerDraws", "1",
        ]
        app.launch()
        let newMenu = app.buttons["new-notebook"]
        XCTAssertTrue(newMenu.waitForExistence(timeout: 20))
        newMenu.tap()
        let fromPdf = app.buttons["Notebook from a PDF"]
        XCTAssertTrue(fromPdf.waitForExistence(timeout: 5))
        fromPdf.tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        let opened = NSPredicate { _, _ in debug.label.contains("\"pdfAttached\":true") && debug.label.contains("\"settled\":true") }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: opened, object: nil)], timeout: 25), .completed)
        let scroll = app.scrollViews["document-scroll"]
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.2))
        start.press(forDuration: 0.05, thenDragTo: scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.26)))
        sleep(1)
        app.buttons["toolbar-documents"].tap()
        XCTAssertTrue(newMenu.waitForExistence(timeout: 20))
        sleep(3)
        try shot("3-library-covers")

        // Import a Xournal++ notebook whose PDF is missing: the dialog, then the reminder strip.
        app.terminate()
        app.launchArguments = [
            "-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1",
            "-xwHideDebugChrome", "1", "-xwImportTestMode", "missing",
        ]
        app.launch()
        let more = app.buttons["library-more"]
        XCTAssertTrue(more.waitForExistence(timeout: 20))
        more.tap()
        let importItem = app.buttons["Import from Xournal++"]
        XCTAssertTrue(importItem.waitForExistence(timeout: 5))
        importItem.tap()
        let choose = app.buttons["import-xopp-choose"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        choose.tap()
        let continueBlank = app.buttons["missing-pdf-continue"]
        XCTAssertTrue(continueBlank.waitForExistence(timeout: 20))
        try shot("1-missing-pdf-dialog")
        continueBlank.tap()
        XCTAssertTrue(app.staticTexts["missing-pdf"].waitForExistence(timeout: 8))
        try shot("2-missing-pdf-reminder")
        XCUIDevice.shared.orientation = .portrait
    }
}
