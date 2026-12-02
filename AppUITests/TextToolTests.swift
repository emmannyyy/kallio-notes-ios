import XCTest

/// M4g: tap, type, return, tap away, edit again, clear, undo.
final class TextToolTests: XCTestCase {
    override func setUp() {
        super.setUp()
        // The page coordinates below assume portrait. Earlier suite tests leave the simulator in
        // landscape, where these taps land under the software keyboard.
        XCUIDevice.shared.orientation = .portrait
    }

    func testTypeHelloThereThenClearAndUndo() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            report["settled"] as? Bool == true && number(report, "tilesReady") > 0
        }, debug.label)

        app.buttons["tool-text"].tap()
        XCTAssertTrue(waitUntil(debug) { $0["tool"] as? String == "text" }, debug.label)

        let tapX = 80.0
        let tapY = 180.0
        tapPage(app, debug, x: tapX, y: tapY)
        let editor = app.textViews["text-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5), debug.label)
        editor.typeText("Hello")
        editor.typeText("\n")
        editor.typeText("there")

        tapPage(app, debug, x: 320, y: 220)
        XCTAssertTrue(waitUntil(debug, timeout: 8) { report in
            number(report, "textCount") == 1 && report["textBody"] as? String == "Hello\nthere"
        }, debug.label)
        let saved = json(debug.label)
        XCTAssertEqual(number(saved, "textX"), tapX, accuracy: 0.6, debug.label)
        XCTAssertEqual(number(saved, "textY"), tapY, accuracy: 0.6, debug.label)

        tapPage(app, debug, x: tapX + 8, y: tapY + 8)
        XCTAssertTrue(editor.waitForExistence(timeout: 5), debug.label)
        XCTAssertEqual(editor.value as? String, "Hello\nthere", debug.label)

        clear(editor, app)
        tapPage(app, debug, x: 320, y: 260)
        XCTAssertTrue(waitUntil(debug) { number($0, "textCount") == 0 }, debug.label)
        let depth = number(json(debug.label), "undoDepth")
        // The tap above opens a fresh empty box, so the keyboard is up and its own
        // "undo" key matches by label. Take the toolbar button by identifier.
        app.buttons.matching(identifier: "undo").element(boundBy: 0).tap()
        XCTAssertTrue(waitUntil(debug) { report in
            number(report, "textCount") == 1
                && report["textBody"] as? String == "Hello\nthere"
                && number(report, "undoDepth") == depth - 1
        }, debug.label)
    }

    private func tapPage(_ app: XCUIApplication, _ debug: XCUIElement, x: Double, y: Double) {
        let report = json(debug.label)
        let sx = number(report, "pageScreenX") + x * number(report, "zoom")
        let sy = number(report, "pageScreenY") + y * number(report, "zoom")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: sx, dy: sy)).tap()
    }

    private func clear(_ editor: XCUIElement, _ app: XCUIApplication) {
        editor.tap()
        editor.press(forDuration: 0.6)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) {
            app.menuItems["Select All"].tap()
            editor.typeText(XCUIKeyboardKey.delete.rawValue)
            return
        }
        let count = (editor.value as? String)?.count ?? 0
        if count > 0 {
            editor.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count))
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

private func json(_ raw: String) -> [String: Any] {
    guard let data = raw.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return [:]
    }
    return object
}

private func number(_ object: [String: Any], _ key: String) -> Double {
    (object[key] as? NSNumber)?.doubleValue ?? -1
}
