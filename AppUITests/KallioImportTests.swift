import XCTest

/// Card 106: a `.kallio` file opened here. The app cannot read the test bundle's files, so the
/// DEBUG launch argument `-xwImportSample kallio` runs the real import on the bundled spec example
/// (`App/Resources/Sample/example.kallio`) at launch; the editor must then hold that notebook.
final class KallioImportTests: XCTestCase {
    func testOpenKallioFromFiles() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwResetLibrary", "1", "-xwImportSample", "kallio"]
        app.launch()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 40), "The editor did not open")
        XCTAssertTrue(waitUntil(debug, timeout: 40) { report in
            number(report, "pageCount") == 1
                && strokes(report) == [1]
                && report["notebookTitle"] as? String == "Example"
        }, debug.label)
        XCTAssertTrue(app.buttons["toolbar-share"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.otherElements["missing-pdf-dialog"].exists)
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

private func strokes(_ object: [String: Any]) -> [Int] {
    (object["strokes"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
}

private func waitUntil(
    _ debug: XCUIElement,
    timeout: TimeInterval = 15,
    _ match: @escaping ([String: Any]) -> Bool
) -> Bool {
    let predicate = NSPredicate { _, _ in match(json(debug.label)) }
    return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout) == .completed
}
