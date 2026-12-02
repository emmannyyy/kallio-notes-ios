import UIKit
import XCTest

/// Shared helpers for Phase 2 Kallio Notes QA XCUITests.
enum QAHelpers {
    /// Keys the iPadOS 26 simulator drops before they reach the app when sent with XCUITest `typeKey`.
    /// The DEBUG build maps Control+Option+Command+E/R/D onto the real Escape/Return/Backspace bindings
    /// (`EditorKeyCommands.debugSystemKeyCommands`).
    enum SystemKey: String {
        case escape = "e"
        case returnKey = "r"
        case delete = "d"
    }

    private static let warmedApps = NSHashTable<XCUIApplication>.weakObjects()

    /// `typeKey` that first wakes the simulated hardware keyboard: on the iPadOS 26 simulator the first
    /// key sent after a launch with a modifier held never reaches the app. "q" has no binding.
    static func typeKey(_ app: XCUIApplication, _ key: String, modifierFlags: XCUIElement.KeyModifierFlags = []) {
        if !warmedApps.contains(app) {
            app.typeKey("q", modifierFlags: [])
            usleep(200_000)
            warmedApps.add(app)
        }
        app.typeKey(key, modifierFlags: modifierFlags)
    }

    static func pressSystemKey(_ app: XCUIApplication, _ key: SystemKey) {
        typeKey(app, key.rawValue, modifierFlags: [.control, .option, .command])
    }

    static func json(_ raw: String) -> [String: Any] {
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return object
    }

    static func number(_ object: [String: Any], _ key: String) -> Double {
        (object[key] as? NSNumber)?.doubleValue ?? -1
    }

    static func intValue(_ object: [String: Any], _ key: String) -> Int {
        (object[key] as? NSNumber)?.intValue ?? -1
    }

    static func strokes(_ object: [String: Any]) -> [Int] {
        (object["strokes"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
    }

    static func strokeFacts(_ object: [String: Any]) -> [[String: Any]] {
        object["strokeFacts"] as? [[String: Any]] ?? []
    }

    static func settledReady(_ report: [String: Any]) -> Bool {
        report["settled"] as? Bool == true && number(report, "tilesReady") > 0
    }

    @discardableResult
    static func waitUntil(
        _ debug: XCUIElement,
        timeout: TimeInterval = 15,
        _ match: @escaping ([String: Any]) -> Bool
    ) -> Bool {
        let predicate = NSPredicate { _, _ in match(json(debug.label)) }
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout) == .completed
    }

    static func launchCanvas(blank: Bool = true, extra: [String] = []) -> (XCUIApplication, XCUIElement) {
        let app = XCUIApplication()
        var args = ["-xwUITest", "1"]
        if blank { args.append(contentsOf: ["-xwBlank", "1"]) }
        args.append(contentsOf: extra)
        app.launchArguments = args
        app.launch()
        warmedApps.remove(app)
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 25), "Canvas debug bridge did not appear")
        XCTAssertTrue(waitUntil(debug, timeout: 25) { settledReady($0) }, debug.label)
        return (app, debug)
    }

    static func launchLibrary(preview: Bool = false, reset: Bool = true, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        var args = ["-xwUITest", "1", "-xwLibrary", "1"]
        if preview { args.append(contentsOf: ["-xwLibraryPreview", "1"]) }
        if reset { args.append(contentsOf: ["-xwResetLibrary", "1"]) }
        args.append(contentsOf: extra)
        app.launchArguments = args
        app.launch()
        warmedApps.remove(app)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 25), "Library did not appear")
        return app
    }

    static func enableFingerDraws(_ app: XCUIApplication, debug: XCUIElement) {
        if json(debug.label)["fingerDraws"] as? Bool == true { return }
        let finger = app.buttons["finger-draws"]
        XCTAssertTrue(finger.waitForExistence(timeout: 10))
        finger.tap()
        XCTAssertTrue(waitUntil(debug, timeout: 8) { $0["fingerDraws"] as? Bool == true }, debug.label)
    }

    static func setFingerDraws(_ app: XCUIApplication, debug: XCUIElement, on: Bool) {
        if (json(debug.label)["fingerDraws"] as? Bool ?? false) == on { return }
        let finger = app.buttons["finger-draws"]
        XCTAssertTrue(finger.waitForExistence(timeout: 10))
        finger.tap()
        XCTAssertTrue(waitUntil(debug, timeout: 8) { ($0["fingerDraws"] as? Bool) == on }, debug.label)
    }

    static func tapPage(_ app: XCUIApplication, _ debug: XCUIElement, x: Double, y: Double) {
        let report = json(debug.label)
        let sx = number(report, "pageScreenX") + x * number(report, "zoom")
        let sy = number(report, "pageScreenY") + y * number(report, "zoom")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: sx, dy: sy)).tap()
    }

    static func dragCanvas(
        _ app: XCUIApplication,
        from: CGVector = CGVector(dx: 0.28, dy: 0.52),
        to: CGVector = CGVector(dx: 0.62, dy: 0.64),
        duration: TimeInterval = 0.05
    ) {
        let scroll = app.scrollViews["document-scroll"]
        let start = scroll.coordinate(withNormalizedOffset: from)
        let end = scroll.coordinate(withNormalizedOffset: to)
        start.press(forDuration: duration, thenDragTo: end)
    }

    static func runReplayStep(_ app: XCUIApplication, debug: XCUIElement, expectedStep: Int, timeout: TimeInterval = 25) {
        let button = app.buttons["run-replay"]
        XCTAssertTrue(button.waitForExistence(timeout: 8), "Missing run-replay button")
        button.tap()
        XCTAssertTrue(waitUntil(debug, timeout: timeout) {
            intValue($0, "replayStep") >= expectedStep && $0["replayDone"] as? Bool == true
        }, debug.label)
    }

    static func openFileMenuItem(_ app: XCUIApplication, _ title: String) {
        app.buttons["tool-options"].tap()
        let button = app.buttons[title]
        let item = app.menuItems[title]
        if button.waitForExistence(timeout: 3) && button.isHittable {
            button.tap()
            return
        }
        if item.exists && item.isHittable {
            item.tap()
            return
        }
        // Long File UIMenu may scroll on iPad: swipe up inside the menu collection view to reveal lower items.
        let menuScroll = app.collectionViews.firstMatch
        for _ in 0..<4 {
            if menuScroll.exists { menuScroll.swipeUp() }
            if button.waitForExistence(timeout: 1) && button.isHittable {
                button.tap()
                return
            }
            if item.exists && item.isHittable {
                item.tap()
                return
            }
        }
        XCTAssertTrue(button.exists || item.exists, "File menu item not found: \(title)")
        if button.exists { button.tap() } else { item.tap() }
    }

    static func flipToggle(_ toggle: XCUIElement) {
        let knob = toggle.switches.firstMatch
        if knob.exists {
            knob.tap()
        } else {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        }
    }

    static func clearAndType(_ field: XCUIElement, text: String, app: XCUIApplication) {
        field.tap()
        let existing = (field.value as? String) ?? ""
        if !existing.isEmpty {
            field.press(forDuration: 0.7)
            let selectAll = app.menuItems["Select All"]
            if selectAll.waitForExistence(timeout: 2) {
                selectAll.tap()
                field.typeText(XCUIKeyboardKey.delete.rawValue)
            } else {
                // Move cursor to end and delete characters directly.
                field.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5)).tap()
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count + 4))
            }
        }
        field.typeText(text)
    }

    static func waitForOrientation(_ app: XCUIApplication, landscape: Bool) -> Bool {
        let window = app.windows.firstMatch
        let predicate = NSPredicate { _, _ in
            let frame = window.frame
            return landscape ? frame.width > frame.height + 40 : frame.height > frame.width + 40
        }
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: 10) == .completed
    }

    static func parseHexRGB(_ hex: String) -> (r: Double, g: Double, b: Double)? {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard clean.count == 6, let val = Int(clean, radix: 16) else { return nil }
        return (
            Double((val >> 16) & 0xff) / 255.0,
            Double((val >> 8) & 0xff) / 255.0,
            Double(val & 0xff) / 255.0
        )
    }

    static func contrastRatio(_ hex1: String, _ hex2: String) -> Double {
        func luminance(_ c: (r: Double, g: Double, b: Double)) -> Double {
            func channel(_ v: Double) -> Double {
                v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b)
        }
        guard let c1 = parseHexRGB(hex1), let c2 = parseHexRGB(hex2) else { return 0 }
        let l1 = luminance(c1)
        let l2 = luminance(c2)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    /// Samples an RGB pixel from a screenshot in window points (`x`, `y` in pt).
    static func screenshotRGB(atPoint point: CGPoint) -> (r: Int, g: Int, b: Int)? {
        // Redraw through UIImage so its orientation applies: in landscape the raw CGImage
        // is still in portrait pixel order, which sampled the wrong place.
        let shot = XCUIScreen.main.screenshot().image
        let upright = UIGraphicsImageRenderer(size: shot.size, format: {
            let format = UIGraphicsImageRendererFormat()
            format.scale = shot.scale
            return format
        }()).image { _ in shot.draw(at: .zero) }
        guard let cg = upright.cgImage else { return nil }
        let scale = upright.scale
        let px = Int((point.x * scale).rounded())
        let py = Int((point.y * scale).rounded())
        guard px >= 0, py >= 0, px < cg.width, py < cg.height,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cg, in: CGRect(x: -px, y: -(cg.height - 1 - py), width: cg.width, height: cg.height))
        return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
    }
}
