import XCTest

/// Export PDF opens the system share sheet.
final class ExportPdfTests: XCTestCase {
    func testExportPdfPresentsTheShareSheet() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1"]
        app.launch()

        let export = app.buttons["export-pdf"]
        XCTAssertTrue(export.waitForExistence(timeout: 20))
        export.tap()

        let predicate = NSPredicate { _, _ in
            app.otherElements["ActivityListView"].exists
                || app.popovers.element.exists
                || app.buttons["Copy"].exists
                || app.buttons["Save to Files"].exists
        }
        expectation(for: predicate, evaluatedWith: nil)
        waitForExpectations(timeout: 20)
    }
}
