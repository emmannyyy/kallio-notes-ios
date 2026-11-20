import XCTest

/// Sign-in entry. These launches do not sign in and do not call Supabase.
final class AccessGateTests: XCTestCase {
    func testUnconfiguredShowsTheLocalLibrary() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1", "-xwUnconfigured", "1",
        ]
        app.launch()
        let open = app.buttons["open-a-file"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        XCTAssertEqual(open.label, "Open a file")
        XCTAssertTrue(app.buttons["new-blank"].exists)
        XCTAssertFalse(app.buttons["sign-in-google"].exists)
        XCTAssertFalse(app.staticTexts["access-checking"].exists)
    }

    func testConfiguredShowsGoogleSignInWithoutStartingIt() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1",
        ]
        app.launch()
        let signIn = app.buttons["sign-in-google"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 20))
        XCTAssertEqual(signIn.label, "Sign in with Google")
        XCTAssertTrue(app.buttons["open-a-file"].exists)
        XCTAssertTrue(app.buttons["new-blank"].exists)
        XCTAssertFalse(app.staticTexts["access-checking"].exists)
    }
}
