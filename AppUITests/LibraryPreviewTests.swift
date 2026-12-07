import UIKit
import XCTest

/// Port of `e2e/library.pw.ts`, plus the M5d cover check, against `-xwLibraryPreview`.
final class LibraryPreviewTests: XCTestCase {
    func testGridFolderMoveBreadcrumbAndLayout() {
        let app = launch(reset: true)
        XCTAssertTrue(app.descendants(matching: .any)["library-grid"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Open Physics"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Open Kinematics worksheet"].exists)

        app.buttons["new-notebook"].tap()
        let newFolder = app.buttons["New folder"]
        XCTAssertTrue(newFolder.waitForExistence(timeout: 5))
        newFolder.tap()
        let name = app.textFields["Folder name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("2025")
        app.buttons["Create"].tap()
        XCTAssertTrue(app.buttons["Open 2025"].waitForExistence(timeout: 5))

        app.buttons["Actions for Kinematics worksheet"].tap()
        app.buttons["Move to…"].tap()
        let moveTo = app.descendants(matching: .any)["Move to"]
        XCTAssertTrue(moveTo.waitForExistence(timeout: 5))
        moveTo.buttons["2025"].tap()
        moveTo.buttons["Move here"].tap()
        XCTAssertFalse(app.buttons["Open Kinematics worksheet"].waitForExistence(timeout: 2))

        app.buttons["Open 2025"].tap()
        XCTAssertTrue(app.buttons["Open Kinematics worksheet"].waitForExistence(timeout: 5))
        app.buttons["Documents"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Open 2025"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Open Kinematics worksheet"].exists)

        app.buttons["List view"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["library-list"].waitForExistence(timeout: 5))
        app.buttons["Grid view"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["library-grid"].waitForExistence(timeout: 5))
    }

    func testLayoutPersistsStarTrashAndSearch() {
        let app = launch(reset: true, grid: false)
        XCTAssertTrue(app.buttons["Open Marking notes"].waitForExistence(timeout: 15))
        if app.buttons["List view"].waitForExistence(timeout: 2) {
            app.buttons["List view"].tap()
        }

        app.buttons["Favourites"].tap()
        XCTAssertTrue(app.buttons["Open Marking notes"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Open Weekly quiz"].exists)

        app.buttons["Documents"].tap()
        app.buttons["Actions for Weekly quiz"].tap()
        app.buttons["Move to Trash"].tap()
        app.buttons["Trash"].tap()
        XCTAssertTrue(app.buttons["Open Weekly quiz"].waitForExistence(timeout: 5))
        app.buttons["Actions for Weekly quiz"].tap()
        app.buttons["Restore"].tap()
        app.buttons["Documents"].tap()
        XCTAssertTrue(app.buttons["Open Weekly quiz"].waitForExistence(timeout: 5))

        let search = app.textFields["Search"]
        search.tap()
        search.typeText("Kinema")
        XCTAssertTrue(app.buttons["Open Kinematics worksheet"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Open Weekly quiz"].exists)

        app.terminate()
        let again = launch(reset: false, grid: false)
        XCTAssertTrue(again.descendants(matching: .any)["library-list"].waitForExistence(timeout: 15))
    }

    func testDrawThenBackShowsANewCoverAndSaved() {
        let app = launch(reset: true)
        XCTAssertTrue(app.buttons["Open Kinematics worksheet"].waitForExistence(timeout: 15))
        let cover = app.descendants(matching: .any)["cover-\(PreviewIds.kinematics)"]
        XCTAssertTrue(cover.waitForExistence(timeout: 5))
        XCTAssertEqual(cover.label, "No cover")

        app.buttons["Open Kinematics worksheet"].tap()
        XCTAssertTrue(app.buttons["debug-draw"].waitForExistence(timeout: 15))
        app.buttons["debug-draw"].tap()
        app.buttons["toolbar-documents"].tap()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        let updated = app.descendants(matching: .any)["cover-\(PreviewIds.kinematics)"]
        XCTAssertTrue(updated.waitForExistence(timeout: 10))
        let deadline = Date().addingTimeInterval(15)
        while updated.label != "Cover" && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        XCTAssertEqual(updated.label, "Cover")

        // Tabs (#15): the Library's chip never shows the hidden tab, so check the upload on the
        // tab's own chip. Library flushed it before showing the cover.
        let back = app.buttons["return-to-editor"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        let saved = app.descendants(matching: .any)["cloud-status"]
        XCTAssertTrue(saved.waitForExistence(timeout: 15))
        let savedBy = Date().addingTimeInterval(15)
        while !saved.label.contains("Saved") && Date() < savedBy {
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        XCTAssertTrue(saved.label.contains("Saved"), saved.label)
    }

    func testLibraryScreenshots() throws {
        let app = launch(reset: true)
        XCTAssertTrue(app.buttons["Open Marking notes"].waitForExistence(timeout: 15))
        if app.buttons["Grid view"].waitForExistence(timeout: 2) {
            app.buttons["Grid view"].tap()
        }
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs/screenshots", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(waitForOrientation(app, landscape: true))
        try writeShot(folder, "library-ios-light-landscape.png")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(waitForOrientation(app, landscape: false))
        try writeShot(folder, "library-ios-light-portrait.png")

        app.terminate()
        let dark = XCUIApplication()
        dark.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwLibraryPreview", "1", "-xwDark", "1"]
        dark.launch()
        XCTAssertTrue(dark.buttons["Open Marking notes"].waitForExistence(timeout: 20))
        if dark.buttons["Grid view"].waitForExistence(timeout: 2) {
            dark.buttons["Grid view"].tap()
        }
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(waitForOrientation(dark, landscape: false))
        try writeShot(folder, "library-ios-dark-portrait.png")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(waitForOrientation(dark, landscape: true))
        try writeShot(folder, "library-ios-dark-landscape.png")
    }

    private func launch(reset: Bool, grid: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        var args = ["-xwUITest", "1", "-xwLibrary", "1", "-xwLibraryPreview", "1"]
        if reset { args.append(contentsOf: ["-xwResetLibrary", "1"]) }
        app.launchArguments = args
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        if grid, app.buttons["Grid view"].waitForExistence(timeout: 2) {
            app.buttons["Grid view"].tap()
        }
        return app
    }

    private func writeShot(_ folder: URL, _ name: String) throws {
        let image = XCUIScreen.main.screenshot().image
        let renderer = UIGraphicsImageRenderer(size: image.size)
        let baked = renderer.image { _ in image.draw(at: .zero) }
        try baked.pngData()?.write(to: folder.appendingPathComponent(name))
    }

    private func waitForOrientation(_ app: XCUIApplication, landscape: Bool) -> Bool {
        let window = app.windows.firstMatch
        let predicate = NSPredicate { _, _ in
            let frame = window.frame
            return landscape ? frame.width > frame.height + 40 : frame.height > frame.width + 40
        }
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: 8) == .completed
    }
}

private enum PreviewIds {
    static let kinematics = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1"
}
