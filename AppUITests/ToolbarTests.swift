import UIKit
import XCTest

/// Presets, a stable bar, and a toolbar that stays hidden. Port of `e2e/presets.pw.ts`.
final class ToolbarTests: XCTestCase {
    func testPresetColourAndSizeSurviveRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug) { $0["settled"] as? Bool == true && number($0, "tilesReady") > 0 })

        revealPresets(app)
        let colour = app.buttons["preset-color-1"]
        colour.tap()
        colour.tap()
        let red = app.buttons["Red"]
        XCTAssertTrue(red.waitForExistence(timeout: 3))
        red.tap()
        // The selected size slot opens its editor. The default width matches slot 1 only
        // when that slot is the live width, so a second tap opens it otherwise.
        let sizeSlot = app.buttons["preset-size-1"]
        sizeSlot.tap()
        let field = app.textFields["Slot size value"]
        if !field.waitForExistence(timeout: 1) {
            sizeSlot.tap()
        }
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6))
        field.typeText("1.4\n")

        app.terminate()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwKeepPrefs", "1"]
        app.launch()
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug) { $0["settled"] as? Bool == true && number($0, "tilesReady") > 0 })
        revealPresets(app)
        app.buttons["preset-color-0"].tap()
        app.buttons["preset-color-1"].tap()
        app.buttons["preset-size-0"].tap()
        app.buttons["preset-size-1"].tap()

        app.buttons["finger-draws"].tap()
        XCTAssertTrue(waitUntil(debug) { $0["fingerDraws"] as? Bool == true })
        let scroll = app.scrollViews["document-scroll"]
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [1] }, debug.label)
        let xml = json(debug.label)["lastStrokeXML"] as? String ?? ""
        XCTAssertTrue(xml.contains("color=\"#ff0000ff\""), xml)
        XCTAssertTrue(xml.contains("width=\"1.4\""), xml)
    }

    func testSwitchingToolsDoesNotMoveThePage() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug) { $0["settled"] as? Bool == true && number($0, "tilesReady") > 0 })
        let before = json(debug.label)
        for identifier in ["tool-eraser", "tool-select", "tool-pen"] {
            app.buttons[identifier].tap()
        }
        XCTAssertTrue(waitUntil(debug) { $0["tool"] as? String == "pen" })
        let after = json(debug.label)
        XCTAssertEqual(number(after, "pageScreenX"), number(before, "pageScreenX"), accuracy: 0.5)
        XCTAssertEqual(number(after, "pageScreenY"), number(before, "pageScreenY"), accuracy: 0.5)
        XCTAssertEqual(number(after, "offsetY"), number(before, "offsetY"), accuracy: 0.5)
        XCTAssertEqual(number(after, "tileRenders"), number(before, "tileRenders"), accuracy: 0.1)
    }

    func testHideToolbarSurvivesRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1"]
        app.launch()
        // Hide toolbar lives in the File menu (UI_SPEC §5).
        XCTAssertTrue(app.buttons["tool-options"].waitForExistence(timeout: 20))
        app.buttons["tool-options"].tap()
        let hide = app.buttons["Hide toolbar"]
        XCTAssertTrue(hide.waitForExistence(timeout: 5))
        hide.tap()
        XCTAssertTrue(app.buttons["show-toolbar"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["tool-pen"].isHittable)
        app.terminate()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwKeepPrefs", "1"]
        app.launch()
        XCTAssertTrue(app.buttons["show-toolbar"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["tool-pen"].exists)
    }

    func testPortraitControlsDoNotOverlap() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1"]
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.buttons["tool-pen"].waitForExistence(timeout: 20))
        assertControlsDoNotOverlap(app)
    }

    func testPenAndHighlighterKeepTheirOwnInk() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug) { $0["settled"] as? Bool == true && number($0, "tilesReady") > 0 })
        app.buttons["finger-draws"].tap()
        drawStroke(app)
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [1] }, debug.label)
        var xml = json(debug.label)["lastStrokeXML"] as? String ?? ""
        XCTAssertTrue(xml.contains("#3333cc"), xml)
        XCTAssertTrue(xml.contains("width=\"0.85\""), xml)
        app.buttons["undo"].tap()
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [0] })
        app.buttons["tool-highlighter"].tap()
        drawStroke(app)
        XCTAssertTrue(waitUntil(debug) { strokes($0) == [1] }, debug.label)
        xml = json(debug.label)["lastStrokeXML"] as? String ?? ""
        XCTAssertTrue(xml.contains("#ffff00"), xml)
        XCTAssertTrue(xml.contains("width=\"8.5\""), xml)
        app.buttons["tool-pen"].tap()
        XCTAssertEqual(json(debug.label)["penWidth"] as? Double ?? -1, 0.85, accuracy: 0.001)
    }

    func testEraserPresetsDoNotChangeTheEraserSize() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["preset-size-0"].waitForExistence(timeout: 8))
        app.buttons["tool-eraser"].tap()
        let before = number(json(debug.label), "eraserWidth")
        let penBefore = number(json(debug.label), "penWidth")
        // UI_SPEC §5: the pen favourites are not shown (or tappable) for the Eraser, so they
        // can't change either width; the slot keeps its space.
        XCTAssertTrue(waitUntil(debug) { $0["tool"] as? String == "eraser" }, debug.label)
        let size = app.buttons["preset-size-2"]
        XCTAssertFalse(size.exists && size.isHittable, "Pen size favourites must be hidden for the Eraser")
        XCTAssertEqual(number(json(debug.label), "eraserWidth"), before, accuracy: 0.001)
        XCTAssertEqual(number(json(debug.label), "penWidth"), penBefore, accuracy: 0.001)
    }

    func testCaptureToolbarScreenshots() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwHideDebugChrome", "1"]
        app.launch()
        XCTAssertTrue(app.buttons["tool-pen"].waitForExistence(timeout: 20))
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs/screenshots", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(waitForOrientation(app, landscape: true))
        try writeShot(folder, "toolbar-landscape.png")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(waitForOrientation(app, landscape: false))
        try writeShot(folder, "toolbar-portrait.png")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(waitForOrientation(app, landscape: true))
        app.buttons["tool-pen"].tap()
        XCTAssertTrue(app.buttons["pen-fountain"].waitForExistence(timeout: 3))
        try writeShot(folder, "toolbar-pen-options.png")

        app.terminate()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwHideDebugChrome", "1", "-xwDark", "1"]
        app.launch()
        XCTAssertTrue(app.buttons["tool-pen"].waitForExistence(timeout: 20))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(waitForOrientation(app, landscape: true))
        try writeShot(folder, "toolbar-landscape-dark.png")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(waitForOrientation(app, landscape: false))
        try writeShot(folder, "toolbar-portrait-dark.png")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(waitForOrientation(app, landscape: true))
        app.buttons["tool-pen"].tap()
        XCTAssertTrue(app.buttons["pen-fountain"].waitForExistence(timeout: 3))
        try writeShot(folder, "toolbar-pen-options-dark.png")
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

    private func drawStroke(_ app: XCUIApplication) {
        let scroll = app.scrollViews["document-scroll"]
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    private func revealPresets(_ app: XCUIApplication) {
        let slot = app.buttons["preset-color-1"]
        if slot.waitForExistence(timeout: 2), slot.isHittable { return }
        app.buttons["tool-pen"].tap()
        XCTAssertTrue(slot.waitForExistence(timeout: 3))
    }

    private func assertControlsDoNotOverlap(_ app: XCUIApplication) {
        let identifiers = [
            "toolbar-documents", "tool-options", "tool-pen", "tool-highlighter", "tool-eraser",
            "tool-shapes", "tool-text", "tool-select", "more-tools", "undo", "redo",
            "cloud-status", "zoom", "toolbar-find", "toolbar-share",
        ]
        // Every control must be there and must not overlap (Ruler is behind More, Hide in File).
        let optional: Set<String> = []
        var frames: [(String, CGRect)] = []
        for identifier in identifiers {
            // The cloud chip is a status (static text) when there is nothing to save.
            let button = identifier == "cloud-status"
                ? app.descendants(matching: .any)[identifier].firstMatch : app.buttons[identifier]
            if optional.contains(identifier), !button.exists { continue }
            XCTAssertTrue(button.exists && button.isHittable, identifier)
            let frame = button.frame.insetBy(dx: 1, dy: 1)
            for (other, rect) in frames where frame.intersects(rect) {
                XCTFail("\(identifier) overlaps \(other)")
            }
            frames.append((identifier, frame))
        }
        let jump = app.textFields["Go to page"]
        XCTAssertTrue(jump.exists && jump.isHittable, "page jump")
        let jumpFrame = jump.frame.insetBy(dx: 1, dy: 1)
        for (other, rect) in frames where jumpFrame.intersects(rect) {
            XCTFail("page-jump overlaps \(other)")
        }
    }
}

private func json(_ raw: String) -> [String: Any] {
    guard let data = raw.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
    return object
}

private func number(_ object: [String: Any], _ key: String) -> Double {
    (object[key] as? NSNumber)?.doubleValue ?? -1
}

private func strokes(_ object: [String: Any]) -> [Int] {
    (object["strokes"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
}

private func waitUntil(_ debug: XCUIElement, timeout: TimeInterval = 15, _ match: @escaping ([String: Any]) -> Bool) -> Bool {
    let predicate = NSPredicate { _, _ in match(json(debug.label)) }
    return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout) == .completed
}
