import XCTest

/// Cloud listing, download progress, account switch, and delete confirmation.
/// Uses `-xwLibraryPreview` so nothing talks to Supabase.
final class LibraryCloudTests: XCTestCase {
    func testCloudNotebookDownloadsWithProgressThenShowsThePage() {
        let app = launch()
        XCTAssertTrue(app.buttons["Open Remote lecture"].waitForExistence(timeout: 15))
        app.buttons["Open Remote lecture"].tap()
        let progress = app.descendants(matching: .any)["opening-progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        let sawProgress = progress.label.contains("Downloading") || progress.label.contains("Opening")
        XCTAssertTrue(sawProgress, progress.label)
        XCTAssertTrue(app.buttons["debug-draw"].waitForExistence(timeout: 15))
    }

    func testAccountSwitchClearsThePreviousTitles() {
        let app = launch(switchAccount: true)
        XCTAssertTrue(app.buttons["Open Kinematics worksheet"].waitForExistence(timeout: 15))
        app.buttons["switch-preview-account"].tap()
        let gone = NSPredicate(format: "exists == false")
        let title = app.buttons["Open Kinematics worksheet"]
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: title)], timeout: 8),
            .completed
        )
        XCTAssertFalse(app.buttons["Open Physics"].exists)
    }

    func testDeleteForeverAsksBeforeRemoving() {
        let app = launch()
        XCTAssertTrue(app.buttons["Trash"].waitForExistence(timeout: 15))
        app.buttons["Trash"].tap()
        XCTAssertTrue(app.buttons["Open Old draft"].waitForExistence(timeout: 5))
        app.buttons["Actions for Old draft"].tap()
        app.buttons["Delete forever"].tap()
        // On iPad the dialog is a popover whose action shows up twice (UIKit action
        // wrapping the SwiftUI button). Both are the same control.
        let confirm = app.buttons.matching(identifier: "confirm-delete-forever").firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Open Old draft"].exists)
        confirm.tap()
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: app.buttons["Open Old draft"])], timeout: 5),
            .completed
        )
    }

    func testDeepLinkDownloadsANotebookThatIsNotOnDisk() {
        let app = launch()
        XCTAssertTrue(app.buttons["Open Remote lecture"].waitForExistence(timeout: 15))
        app.open(URL(string: "xournal://notebook/\(PreviewIds.remote)")!)
        XCTAssertTrue(app.buttons["debug-draw"].waitForExistence(timeout: 15))
    }

    private func launch(switchAccount: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        var args = ["-xwUITest", "1", "-xwLibrary", "1", "-xwLibraryPreview", "1", "-xwResetLibrary", "1"]
        if switchAccount { args.append(contentsOf: ["-xwAccountSwitch", "1"]) }
        app.launchArguments = args
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        if app.buttons["Grid view"].waitForExistence(timeout: 2) {
            app.buttons["Grid view"].tap()
        }
        return app
    }
}

private enum PreviewIds {
    static let remote = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb9"
}
