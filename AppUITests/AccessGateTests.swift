import XCTest

/// Sign-in entry. These launches do not sign in and do not call Supabase.
final class AccessGateTests: XCTestCase {
    func testUnconfiguredShowsTheLocalLibrary() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1", "-xwUnconfigured", "1",
        ]
        app.launch()
        // Opening a PDF lives in the + New menu (one clean header row, UI_SPEC §7).
        let newMenu = app.buttons["new-notebook"]
        XCTAssertTrue(newMenu.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["sign-in"].exists)
        XCTAssertFalse(app.staticTexts["access-checking"].exists)
        newMenu.tap()
        XCTAssertTrue(app.buttons["Notebook from a PDF"].waitForExistence(timeout: 5))
    }

    func testConfiguredOffersAppleAndGoogleWithoutStartingEither() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1",
            "-xwFakeAccount", "signed-out",
        ]
        app.launch()
        let signIn = app.buttons["sign-in"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["new-notebook"].exists)
        // Sign in sits in the same header row as + New, not on a second row below it.
        XCTAssertEqual(signIn.frame.midY, app.buttons["new-notebook"].frame.midY, accuracy: 4)
        XCTAssertFalse(app.staticTexts["access-checking"].exists)
        signIn.tap()
        let google = app.buttons["sign-in-google"]
        XCTAssertTrue(google.waitForExistence(timeout: 5))
        XCTAssertEqual(google.label, "Sign in with Google")
        XCTAssertTrue(app.buttons["sign-in-apple"].exists)
    }
}
