import XCTest

/// Port of `e2e/library.pw.ts`, plus the M5d cover check, against `-xwLibraryPreview`.
final class LibraryPreviewTests: XCTestCase {
    func testGridFolderMoveBreadcrumbAndLayout() {
        let app = launch(reset: true)
        XCTAssertTrue(app.otherElements["library-grid"].waitForExistence(timeout: 15)
            || app.descendants(matching: .any)["library-grid"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Open Physics"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Open Kinematics worksheet"].exists)

        app.buttons["New"].tap()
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
        XCTAssertTrue(app.buttons["2025"].waitForExistence(timeout: 5))
        app.buttons["2025"].tap()
        app.buttons["Move here"].tap()
        XCTAssertFalse(app.buttons["Open Kinematics worksheet"].waitForExistence(timeout: 2))

        app.buttons["Open 2025"].tap()
        XCTAssertTrue(app.buttons["Open Kinematics worksheet"].waitForExistence(timeout: 5))
        app.buttons["Documents"].tap()
        XCTAssertTrue(app.buttons["Open 2025"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Open Kinematics worksheet"].exists)

        app.buttons["List view"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["library-list"].waitForExistence(timeout: 5))
        app.buttons["Grid view"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["library-grid"].waitForExistence(timeout: 5))
    }

    func testLayoutPersistsStarTrashAndSearch() {
        let app = launch(reset: true)
        XCTAssertTrue(app.buttons["Open Marking notes"].waitForExistence(timeout: 15))
        app.buttons["List view"].tap()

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
        let again = launch(reset: false)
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
        app.buttons["back-to-library"].tap()
        XCTAssertTrue(app.buttons["new-blank"].waitForExistence(timeout: 20))
        let updated = app.descendants(matching: .any)["cover-\(PreviewIds.kinematics)"]
        XCTAssertTrue(updated.waitForExistence(timeout: 10))
        let saved = app.staticTexts["Saved"]
        XCTAssertTrue(saved.waitForExistence(timeout: 15))
        let deadline = Date().addingTimeInterval(15)
        while updated.label != "Cover" && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        XCTAssertEqual(updated.label, "Cover")
    }

    func testLibraryScreenshots() {
        let app = launch(reset: true)
        XCTAssertTrue(app.buttons["Open Marking notes"].waitForExistence(timeout: 15))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCUIDevice.shared.appearance = .light
        shot("library-ios-light-landscape")
        XCUIDevice.shared.orientation = .portrait
        shot("library-ios-light-portrait")
        XCUIDevice.shared.appearance = .dark
        shot("library-ios-dark-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        shot("library-ios-dark-landscape")
    }

    private func launch(reset: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        var args = ["-xwUITest", "1", "-xwLibrary", "1", "-xwLibraryPreview", "1"]
        if reset { args.append(contentsOf: ["-xwResetLibrary", "1"]) }
        app.launchArguments = args
        app.launch()
        XCTAssertTrue(app.buttons["new-blank"].waitForExistence(timeout: 20))
        return app
    }

    private func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot()
        let url = URL(fileURLWithPath: "/Users/emmanuel/Desktop/All Repos/xournal-ios/docs/screenshots/\(name).png")
        try? image.pngRepresentation.write(to: url)
    }
}

private enum PreviewIds {
    static let kinematics = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1"
}
