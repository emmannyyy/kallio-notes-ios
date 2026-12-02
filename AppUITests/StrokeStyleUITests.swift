import UIKit
import XCTest

/// Line style (issue #13, web #29): pick Dotted, draw, save, reopen, per-tool memory, and the
/// pen options layout. `testCapturePenOptionsScreenshots` only runs with `XW_SCREENSHOT_DIR` set
/// (pass `TEST_RUNNER_XW_SCREENSHOT_DIR` to xcodebuild).
final class StrokeStyleUITests: XCTestCase {
    func testPickDottedDrawSaveReopenAndCheckStyle() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwLibrary", "1", "-xwResetLibrary", "1"]
        app.launch()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))

        app.buttons["new-notebook"].tap()
        let blank = app.buttons["Blank notebook"]
        XCTAssertTrue(blank.waitForExistence(timeout: 5))
        blank.tap()
        let create = app.buttons["create-blank-notebook"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 20) {
            $0["settled"] as? Bool == true && number($0, "tilesReady") > 0
        }, debug.label)

        // Open Pen options and pick Dotted.
        app.buttons["tool-pen"].tap()
        let dotted = app.buttons["line-style-dot"]
        XCTAssertTrue(dotted.waitForExistence(timeout: 5))
        assertPenOptionsDoNotOverlap(app)
        dotted.tap()
        XCTAssertTrue(waitUntil(debug) { $0["penStyle"] as? String == "dot" }, debug.label)
        XCTAssertEqual(dotted.value as? String, "selected")

        // Close popover, enable Finger draws, and draw a dotted stroke.
        app.buttons["tool-pen"].tap()
        let finger = app.buttons["finger-draws"]
        XCTAssertTrue(finger.waitForExistence(timeout: 10))
        finger.tap()
        XCTAssertTrue(waitUntil(debug) { $0["fingerDraws"] as? Bool == true }, debug.label)

        let scroll = app.scrollViews["document-scroll"]
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.45))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.48))
        start.press(forDuration: 0.05, thenDragTo: end)

        XCTAssertTrue(waitUntil(debug) { strokes($0) == [1] }, debug.label)
        let beforeSave = json(debug.label)
        let xml = beforeSave["lastStrokeXML"] as? String ?? ""
        XCTAssertTrue(xml.contains("style=\"dot\""), xml)
        XCTAssertEqual(firstStrokeStyle(beforeSave), "dot", debug.label)
        XCTAssertEqual(firstStrokeDashes(beforeSave), [0.5, 3], debug.label)

        // Leave to library (saves .xopp) and reopen the notebook.
        app.buttons["toolbar-documents"].tap()
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 20))
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'notebook-'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()

        let reopened = app.staticTexts["xw-debug"]
        XCTAssertTrue(reopened.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(reopened, timeout: 20) { report in
            strokes(report) == [1] && firstStrokeStyle(report) == "dot"
        }, reopened.label)
        XCTAssertEqual(firstStrokeDashes(json(reopened.label)), [0.5, 3], reopened.label)
    }

    func testPenAndHighlighterRememberStylePerToolAcrossRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1"]
        app.launch()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug) { $0["settled"] as? Bool == true && number($0, "tilesReady") > 0 })

        // Pick Dashed for Pen.
        openOptions(app, "tool-pen")
        let dashed = app.buttons["line-style-dash"]
        XCTAssertTrue(dashed.waitForExistence(timeout: 5))
        dashed.tap()
        XCTAssertTrue(waitUntil(debug) { $0["penStyle"] as? String == "dash" }, debug.label)

        // Switch to Highlighter and pick Dash-dot.
        openOptions(app, "tool-highlighter")
        XCTAssertTrue(waitUntil(debug) { $0["tool"] as? String == "highlighter" })
        let dashdot = app.buttons["line-style-dashdot"]
        XCTAssertTrue(dashdot.waitForExistence(timeout: 5))
        dashdot.tap()
        XCTAssertTrue(waitUntil(debug) { $0["highlighterStyle"] as? String == "dashdot" }, debug.label)
        XCTAssertEqual(json(debug.label)["penStyle"] as? String, "dash")

        // The highlighter's Box is always solid, so it has no line style row (as on the web).
        app.buttons["Highlight box"].tap()
        XCTAssertTrue(waitUntil(debug) { _ in !app.buttons["line-style-dashdot"].exists })
        app.buttons["Highlight freehand"].tap()
        XCTAssertTrue(app.buttons["line-style-dashdot"].waitForExistence(timeout: 5))

        // Relaunch with saved prefs and verify both tools remembered their styles.
        app.terminate()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwKeepPrefs", "1"]
        app.launch()
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug) { $0["settled"] as? Bool == true && number($0, "tilesReady") > 0 })
        XCTAssertEqual(json(debug.label)["penStyle"] as? String, "dash", debug.label)
        XCTAssertEqual(json(debug.label)["highlighterStyle"] as? String, "dashdot", debug.label)

        openOptions(app, "tool-pen")
        XCTAssertTrue(app.buttons["line-style-dash"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["line-style-dash"].value as? String, "selected")

        openOptions(app, "tool-highlighter")
        XCTAssertTrue(app.buttons["line-style-dashdot"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["line-style-dashdot"].value as? String, "selected")

        // Leave both tools on Solid so later -xwKeepPrefs tests start from the default.
        app.buttons["line-style-solid"].tap()
        XCTAssertTrue(waitUntil(debug) { $0["highlighterStyle"] as? String == "solid" }, debug.label)
        openOptions(app, "tool-pen")
        app.buttons["line-style-solid"].tap()
        XCTAssertTrue(waitUntil(debug) { $0["penStyle"] as? String == "solid" }, debug.label)
    }

    func testCapturePenOptionsScreenshots() throws {
        guard let outputDir = ProcessInfo.processInfo.environment["XW_SCREENSHOT_DIR"], !outputDir.isEmpty else {
            return
        }
        let prefix = ProcessInfo.processInfo.environment["XW_SCREENSHOT_PREFIX"] ?? "ipad"
        let orientations = (ProcessInfo.processInfo.environment["XW_SCREENSHOT_ORIENTATIONS"] ?? "portrait,landscape")
            .split(separator: ",")
            .map(String.init)
        let folder = URL(fileURLWithPath: outputDir, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwHideDebugChrome", "1", "-xwFingerDraws", "1"]
        app.launch()
        XCTAssertTrue(app.buttons["tool-pen"].waitForExistence(timeout: 20))

        // Draw four sample strokes (Solid, Dotted, Dashed, Dash-dot) so the screenshots show real ink too.
        let scroll = app.scrollViews["document-scroll"]
        let styles = ["line-style-solid", "line-style-dot", "line-style-dash", "line-style-dashdot"]
        for (index, id) in styles.enumerated() {
            app.buttons["tool-pen"].tap()
            let button = app.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 5), id)
            button.tap()
            app.buttons["tool-pen"].tap()
            let y = 0.56 + CGFloat(index) * 0.06
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: y))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: y))
            start.press(forDuration: 0.05, thenDragTo: end)
        }

        // Leave Dotted selected and open Pen options for the layout screenshots.
        app.buttons["tool-pen"].tap()
        XCTAssertTrue(app.buttons["line-style-dot"].waitForExistence(timeout: 5))
        app.buttons["line-style-dot"].tap()

        for mode in orientations {
            let landscape = mode == "landscape"
            XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
            XCTAssertTrue(waitForOrientation(app, landscape: landscape), "\(prefix)-\(mode)")
            if !app.buttons["line-style-dot"].exists {
                app.buttons["tool-pen"].tap()
                XCTAssertTrue(app.buttons["line-style-dot"].waitForExistence(timeout: 5))
            }
            assertPenOptionsDoNotOverlap(app)
            try writeShot(folder, "\(prefix)-\(mode).png")
        }
    }

    /// Taps the tool until its options card shows. The first tap only selects a tool that is not
    /// active yet; with another tool's card open it switches the card straight away.
    private func openOptions(_ app: XCUIApplication, _ tool: String) {
        let probe = app.buttons["line-style-solid"]
        for _ in 0..<3 {
            app.buttons[tool].tap()
            if probe.waitForExistence(timeout: 2) && toolIsActive(app, tool) { return }
        }
        XCTFail("\(tool) options did not open")
    }

    private func toolIsActive(_ app: XCUIApplication, _ tool: String) -> Bool {
        let debug = app.staticTexts["xw-debug"]
        guard debug.exists else { return true }
        let name = tool.replacingOccurrences(of: "tool-", with: "")
        return json(debug.label)["tool"] as? String == name
    }

    private func assertPenOptionsDoNotOverlap(_ app: XCUIApplication) {
        let window = app.windows.firstMatch.frame
        let identifiers = [
            "preset-color-0", "preset-color-1", "preset-color-2", "preset-color-3", "preset-color-4",
            "preset-size-0", "preset-size-1", "preset-size-2",
            "colour-button",
            "line-style-solid", "line-style-dot", "line-style-dash", "line-style-dashdot",
            "pen-ball", "pen-fountain",
        ]
        var frames: [(String, CGRect)] = []
        for id in identifiers {
            let button = app.buttons[id]
            XCTAssertTrue(button.exists && button.isHittable, "missing or not hittable: \(id)")
            let rect = button.frame
            XCTAssertGreaterThanOrEqual(rect.minX, window.minX, "\(id) clipped left")
            XCTAssertLessThanOrEqual(rect.maxX, window.maxX, "\(id) clipped right")
            XCTAssertGreaterThanOrEqual(rect.minY, window.minY, "\(id) clipped top")
            XCTAssertLessThanOrEqual(rect.maxY, window.maxY, "\(id) clipped bottom")
            let inset = rect.insetBy(dx: 0.5, dy: 0.5)
            for (other, otherRect) in frames where inset.intersects(otherRect) {
                XCTFail("\(id) (\(rect)) overlaps \(other) (\(otherRect))")
            }
            frames.append((id, inset))
        }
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

private func firstStrokeStyle(_ object: [String: Any]) -> String? {
    guard let facts = object["strokeFacts"] as? [[String: Any]], let first = facts.first else { return nil }
    return first["style"] as? String
}

private func firstStrokeDashes(_ object: [String: Any]) -> [Double] {
    guard let facts = object["strokeFacts"] as? [[String: Any]], let first = facts.first else { return [] }
    return (first["dashes"] as? [Any])?.compactMap { ($0 as? NSNumber)?.doubleValue } ?? []
}

private func waitUntil(_ debug: XCUIElement, timeout: TimeInterval = 15, _ match: @escaping ([String: Any]) -> Bool) -> Bool {
    let predicate = NSPredicate { _, _ in match(json(debug.label)) }
    return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout) == .completed
}
