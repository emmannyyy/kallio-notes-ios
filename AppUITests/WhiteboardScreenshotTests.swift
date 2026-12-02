import XCTest

/// Whiteboard toolbar overlap check in portrait and landscape, plus PR screenshots.
/// Screenshots are written only when the runner has `XW_SHOT_DIR`
/// (`TEST_RUNNER_XW_SHOT_DIR=… scripts/xcb.sh test …`), named after the simulator.
final class WhiteboardScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testWhiteboardToolbarDoesNotOverlapAndScreenshots() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwWhiteboardDemo", "1", "-xwHideDebugChrome", "1"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        let device = UIDevice.current.name
            .lowercased()
            .replacingOccurrences(of: "(", with: "")
            .replacingOccurrences(of: ")", with: "")
            .replacingOccurrences(of: " ", with: "-")

        for landscape in [false, true] {
            XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
            XCTAssertTrue(waitForOrientation(app, landscape: landscape))
            XCTAssertTrue(waitUntil(debug, timeout: 20) { r in
                r["isWhiteboard"] as? Bool == true && r["settled"] as? Bool == true && number(r, "boardInkTiles") > 0
            }, debug.label)
            assertControlsDoNotOverlap(app)
            let side = landscape ? "landscape" : "portrait"
            try writeShot("whiteboard-\(device)-\(side).png")
            app.buttons["fit-to-content"].tap()
            XCTAssertTrue(waitUntil(debug, timeout: 15) { r in
                number(r, "zoom") < 0.9 && r["settled"] as? Bool == true && number(r, "boardInkTiles") >= 2
            }, debug.label)
            try writeShot("whiteboard-\(device)-\(side)-fit.png")
            // Back to 100 % at the start for the other orientation.
            app.terminate()
            app.launch()
            XCTAssertTrue(debug.waitForExistence(timeout: 20))
        }
    }

    private func assertControlsDoNotOverlap(_ app: XCUIApplication) {
        let identifiers = [
            "toolbar-documents", "tool-options", "tool-pen", "tool-highlighter", "tool-eraser",
            "tool-shapes", "tool-text", "tool-select", "more-tools", "undo", "redo",
            "cloud-status", "fit-to-content", "zoom", "toolbar-share",
        ]
        // Every control must be there and must not overlap (UI_SPEC §5: Ruler is behind More,
        // Hide toolbar is in the File menu).
        let optional: Set<String> = []
        var frames: [(String, CGRect)] = []
        for identifier in identifiers {
            // The cloud chip is a status (static text) when there is nothing to save.
            let button = identifier == "cloud-status"
                ? app.descendants(matching: .any)[identifier].firstMatch : app.buttons[identifier]
            if optional.contains(identifier), !button.exists { continue }
            XCTAssertTrue(button.exists && button.isHittable, identifier)
            let frame = button.frame.insetBy(dx: 1, dy: 1)
            XCTAssertTrue(app.windows.firstMatch.frame.contains(frame), "\(identifier) is off screen")
            for (other, rect) in frames where frame.intersects(rect) {
                XCTFail("\(identifier) overlaps \(other)")
            }
            frames.append((identifier, frame))
        }
        XCTAssertFalse(app.buttons["toolbar-pages"].exists, "no page sidebar button on a whiteboard")
        XCTAssertFalse(app.textFields["Go to page"].exists, "no page jump on a whiteboard")
        XCTAssertFalse(app.staticTexts["page-indicator"].exists, "no page number on a whiteboard")
    }

    private func writeShot(_ name: String) throws {
        guard let dir = ProcessInfo.processInfo.environment["XW_SHOT_DIR"], !dir.isEmpty else { return }
        let folder = URL(fileURLWithPath: dir, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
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
    (object["\(key)"] as? NSNumber)?.doubleValue ?? -1
}
