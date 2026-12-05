import UIKit
import XCTest

/// Issue #5 + TLS-01 (`kallio-qa/specs/laser-session.md`): laser pointer tool.
/// Picked from More tools, draws a red trail on the overlay only, respects Finger draws, and never changes
/// undo or saved XML. All strokes of a writing session stay at full opacity while the pen is down and for
/// 1.2 s after the last lift, then fade together over 0.5 s; the CADisplayLink stops once the session is gone.
final class LaserUITests: XCTestCase {
    /// Real finger strokes write "HI" (4 strokes, one held for 3 s). The first stroke is still drawn at full
    /// opacity after more than 3 s of writing, then everything fades together and the document never changes.
    func testTLS01_WritingSessionStaysVisibleThenFadesTogether() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1"]
        app.launch()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            report["settled"] as? Bool == true && number(report, "tilesReady") > 0
        }, debug.label)

        pickLaser(app, debug: debug)

        // Capture baseline document, undo, dirty, and XML state.
        let before = json(debug.label)
        let xmlHashBefore = before["documentXMLHash"] as? String ?? ""
        XCTAssertFalse(xmlHashBefore.isEmpty, debug.label)
        let strokesBefore = strokes(before)
        let undoBefore = number(before, "undoDepth")
        let generationBefore = number(before, "generation")
        let tileRendersBefore = number(before, "tileRenders")
        let wetBefore = number(before, "wetFullRedraws")
        let sessionsBefore = number(before, "laserSessions")

        // With Finger draws off, a finger drag must not draw a laser trail.
        let scroll = app.scrollViews["document-scroll"]
        func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            scroll.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        at(0.25, 0.45).press(forDuration: 0.05, thenDragTo: at(0.72, 0.50))
        let afterOff = json(debug.label)
        XCTAssertEqual(afterOff["laserActive"] as? Bool, false, debug.label)
        XCTAssertEqual(number(afterOff, "laserFrames"), 0, accuracy: 0.1, debug.label)

        // Turn on Finger draws.
        let finger = app.buttons["finger-draws"]
        XCTAssertTrue(finger.waitForExistence(timeout: 5))
        finger.tap()
        XCTAssertTrue(waitUntil(debug) { $0["fingerDraws"] as? Bool == true }, debug.label)

        // Write "HI": H left, H right, H bar (held still for 3 s before the lift), I.
        let began = Date()
        at(0.25, 0.25).press(forDuration: 0.05, thenDragTo: at(0.25, 0.45))
        let first = json(debug.label)
        XCTAssertEqual(number(first, "laserSessions"), sessionsBefore + 1, accuracy: 0.1, debug.label)
        at(0.38, 0.25).press(forDuration: 0.05, thenDragTo: at(0.38, 0.45))
        at(0.25, 0.35).press(
            forDuration: 0.05,
            thenDragTo: at(0.38, 0.35),
            withVelocity: .default,
            thenHoldForDuration: 3.2
        )
        at(0.52, 0.25).press(forDuration: 0.05, thenDragTo: at(0.52, 0.45))
        let writing = json(debug.label)
        let wroteFor = Date().timeIntervalSince(began)
        let writingShot = XCUIScreen.main.screenshot()
        keep(writingShot, "tls01-1-writing-HI")
        print("TLS01 wroteFor=\(wroteFor) continueAlpha=\(number(writing, "laserContinueAlpha")) phase=\(writing["laserPhase"] ?? "")")

        // One session: every stroke is still there and drawn at full opacity after > 3 s of writing.
        XCTAssertGreaterThanOrEqual(wroteFor, 3.0)
        XCTAssertEqual(number(writing, "laserSessions"), sessionsBefore + 1, accuracy: 0.1, debug.label)
        XCTAssertEqual(number(writing, "laserTrails"), 4, accuracy: 0.1, debug.label)
        XCTAssertEqual(number(writing, "laserAlpha"), 1, accuracy: 1e-9, debug.label)
        XCTAssertEqual(number(writing, "laserFrameTrails"), 4, accuracy: 0.1, debug.label)
        XCTAssertEqual(number(writing, "laserFrameAlpha"), 1, accuracy: 1e-9, debug.label)
        XCTAssertEqual(writing["laserAnimating"] as? Bool, true, debug.label)
        XCTAssertEqual(number(writing, "laserFadeFrames"), 0, accuracy: 0.1, "nothing faded while writing")
        // Pixel check: the first stroke (H left, top part, away from the bar) is still full-opacity red.
        XCTAssertTrue(
            hasRedPixels(in: writingShot.image, inside: scroll.frame, x: 0.23...0.27, y: 0.26...0.32, full: true),
            "TLS-01: the first stroke must still be drawn at full opacity after 3 s of writing"
        )

        // After the last lift: grace (full opacity), then one shared fade, then the session is removed.
        if let fadingReport = waitForPhase(debug, "fading", timeout: 3) {
            keep(XCUIScreen.main.screenshot(), "tls01-2-fading")
            XCTAssertEqual(number(fadingReport, "laserTrails"), 4, accuracy: 0.1, debug.label)
        }
        XCTAssertTrue(waitUntil(debug, timeout: 5) { report in
            report["laserActive"] as? Bool == false && report["laserAnimating"] as? Bool == false
        }, debug.label)

        let after = json(debug.label)
        XCTAssertEqual(number(after, "laserTrails"), 0, accuracy: 0.1, debug.label)
        // Grace: the first frame below full opacity came no sooner than GRACE_MS after the last lift.
        XCTAssertGreaterThanOrEqual(number(after, "laserGraceMs"), 1180, debug.label)
        XCTAssertLessThan(number(after, "laserGraceMs"), 1700, debug.label)
        // Fade together: the last frame painted before removal still held all 4 strokes, at one partial alpha.
        XCTAssertGreaterThanOrEqual(number(after, "laserFadeFrames"), 3, debug.label)
        XCTAssertEqual(number(after, "laserFrameTrails"), 4, accuracy: 0.1, debug.label)
        XCTAssertLessThan(number(after, "laserFrameAlpha"), 0.5, debug.label)
        XCTAssertGreaterThan(number(after, "laserFrameAlpha"), 0, debug.label)
        // Removed GRACE_MS + FADE_MS (1.7 s) after the last lift.
        XCTAssertGreaterThanOrEqual(number(after, "laserLastFadeMs"), 1690, debug.label)
        XCTAssertLessThan(number(after, "laserLastFadeMs"), 2600, debug.label)

        // Confirm animation stopped (no more frames painted after the session is gone).
        let framesAtStop = number(after, "laserFrames")
        Thread.sleep(forTimeInterval: 0.25)
        XCTAssertEqual(number(json(debug.label), "laserFrames"), framesAtStop, accuracy: 0.1, debug.label)

        // The red pixels are gone from the canvas.
        let fadedShot = XCUIScreen.main.screenshot()
        keep(fadedShot, "tls01-3-gone")
        XCTAssertFalse(hasRedPixels(in: fadedShot.image, inside: scroll.frame, x: 0.20...0.56, y: 0.22...0.48, full: false),
                       "Expected the laser session to be gone after the fade")

        assertDocumentUnchanged(after, strokesBefore: strokesBefore, undoBefore: undoBefore, generationBefore: generationBefore,
                                xmlHashBefore: xmlHashBefore, tileRendersBefore: tileRendersBefore, wetBefore: wetBefore, debug: debug)
    }

    /// A pen-down during the fade continues the session: the fading stroke returns to full opacity and stays
    /// while the pen is held; both then fade together 1.7 s after the lift.
    func testTLS01_PenDownDuringFadeRestoresFullOpacity() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwReplayActions", "laser-continue-in-fade,laser-lift"]
        app.launch()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            report["settled"] as? Bool == true && number(report, "tilesReady") > 0
        }, debug.label)
        pickLaser(app, debug: debug)

        let before = json(debug.label)
        let sessionsBefore = number(before, "laserSessions")
        let scroll = app.scrollViews["document-scroll"]

        runReplay(app, debug: debug, step: 1)
        let held = json(debug.label)
        // The pen went down while the first stroke was fading (alpha strictly between 0 and 1)…
        let resumedAt = number(held, "laserContinueAlpha")
        XCTAssertGreaterThan(resumedAt, 0, debug.label)
        XCTAssertLessThan(resumedAt, 1, debug.label)
        // …so it continued the same session and both strokes are drawn at full opacity while the pen is down.
        XCTAssertEqual(number(held, "laserSessions"), sessionsBefore + 1, accuracy: 0.1, debug.label)
        XCTAssertEqual(held["laserPhase"] as? String, "down", debug.label)
        XCTAssertEqual(number(held, "laserTrails"), 2, accuracy: 0.1, debug.label)
        XCTAssertEqual(number(held, "laserAlpha"), 1, accuracy: 1e-9, debug.label)
        XCTAssertEqual(number(held, "laserFrameTrails"), 2, accuracy: 0.1, debug.label)
        XCTAssertEqual(number(held, "laserFrameAlpha"), 1, accuracy: 1e-9, debug.label)
        let heldShot = XCUIScreen.main.screenshot()
        keep(heldShot, "tls01-4-continued-in-fade")
        XCTAssertTrue(hasRedPixels(in: heldShot.image, inside: scroll.frame, x: 0...1, y: 0...1, full: true), debug.label)

        // Holding still keeps it all visible (no clock runs while the pen is down).
        Thread.sleep(forTimeInterval: 2.0)
        let stillHeld = json(debug.label)
        XCTAssertEqual(number(stillHeld, "laserTrails"), 2, accuracy: 0.1, debug.label)
        XCTAssertEqual(number(stillHeld, "laserAlpha"), 1, accuracy: 1e-9, debug.label)

        runReplay(app, debug: debug, step: 2)
        XCTAssertTrue(waitUntil(debug, timeout: 5) { report in
            report["laserActive"] as? Bool == false && report["laserAnimating"] as? Bool == false
        }, debug.label)
        let after = json(debug.label)
        XCTAssertGreaterThanOrEqual(number(after, "laserLastFadeMs"), 1690, debug.label)
        XCTAssertLessThan(number(after, "laserLastFadeMs"), 2600, debug.label)
        XCTAssertEqual(number(after, "laserFrameTrails"), 2, accuracy: 0.1, debug.label)
        XCTAssertEqual(after["dirty"] as? Bool, false, debug.label)
        XCTAssertEqual(after["canUndo"] as? Bool, false, debug.label)
        XCTAssertEqual(strokes(after), strokes(before), debug.label)
        XCTAssertEqual(after["documentXMLHash"] as? String, before["documentXMLHash"] as? String, debug.label)
    }

    private func pickLaser(_ app: XCUIApplication, debug: XCUIElement) {
        let more = app.buttons["more-tools"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        let laserButton = app.buttons["tool-laser"]
        XCTAssertTrue(laserButton.waitForExistence(timeout: 5))
        laserButton.tap()
        XCTAssertTrue(waitUntil(debug) { $0["tool"] as? String == "laser" }, debug.label)
        XCTAssertEqual(more.value as? String, "selected")
        XCTAssertFalse(laserButton.isHittable)
    }

    private func runReplay(_ app: XCUIApplication, debug: XCUIElement, step: Int) {
        let replay = app.buttons["run-replay"]
        XCTAssertTrue(replay.waitForExistence(timeout: 5))
        replay.tap()
        XCTAssertTrue(waitUntil(debug, timeout: 10) { report in
            Int(number(report, "replayStep")) >= step && report["replayDone"] as? Bool == true
        }, debug.label)
    }

    /// Polls the debug report quickly (the fade lasts only 500 ms) until `laserPhase == phase`.
    private func waitForPhase(_ debug: XCUIElement, _ phase: String, timeout: TimeInterval) -> [String: Any]? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let report = json(debug.label)
            if report["laserPhase"] as? String == phase { return report }
            if report["laserActive"] as? Bool == false { return nil }
        }
        return nil
    }

    private func assertDocumentUnchanged(
        _ after: [String: Any], strokesBefore: [Int], undoBefore: Double, generationBefore: Double,
        xmlHashBefore: String, tileRendersBefore: Double, wetBefore: Double, debug: XCUIElement
    ) {
        // Nothing reached the document, undo stack, dirty state, tiles, wet ink, or saved XML.
        XCTAssertEqual(strokes(after), strokesBefore, debug.label)
        XCTAssertEqual(number(after, "undoDepth"), undoBefore, accuracy: 0.1, debug.label)
        XCTAssertEqual(after["canUndo"] as? Bool, false, debug.label)
        XCTAssertEqual(after["dirty"] as? Bool, false, debug.label)
        XCTAssertEqual(number(after, "generation"), generationBefore, accuracy: 0.1, debug.label)
        XCTAssertEqual(after["documentXMLHash"] as? String, xmlHashBefore, debug.label)
        XCTAssertEqual(number(after, "tileRenders"), tileRendersBefore, accuracy: 0.1, debug.label)
        XCTAssertEqual(number(after, "wetFullRedraws"), wetBefore, accuracy: 0.1, debug.label)
    }

    /// Keeps a screenshot in the result bundle and, when `LASER_SHOTS_DIR` is set
    /// (`TEST_RUNNER_LASER_SHOTS_DIR` for xcodebuild), writes it there as a PNG.
    private func keep(_ shot: XCUIScreenshot, _ name: String) {
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["LASER_SHOTS_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    /// Scans the normalised `x`/`y` window of `region` for laser red. `full` asks for the core drawn at (near)
    /// full opacity: on white, `#ff2b2b` at alpha ≥ 0.87 keeps green and blue under 70.
    private func hasRedPixels(
        in image: UIImage, inside region: CGRect, x: ClosedRange<CGFloat>, y: ClosedRange<CGFloat>, full: Bool
    ) -> Bool {
        guard let cgImage = image.cgImage else { return false }
        let width = cgImage.width
        let height = cgImage.height
        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: height * bytesPerRow)
        guard let context = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let scaleX = CGFloat(width) / max(image.size.width, 1)
        let scaleY = CGFloat(height) / max(image.size.height, 1)
        let minX = max(0, Int((region.minX + region.width * x.lowerBound) * scaleX))
        let maxX = min(width - 1, Int((region.minX + region.width * x.upperBound) * scaleX))
        let minY = max(0, Int((region.minY + region.height * y.lowerBound) * scaleY))
        let maxY = min(height - 1, Int((region.minY + region.height * y.upperBound) * scaleY))
        guard minX < maxX, minY < maxY else { return false }

        var y = minY
        while y <= maxY {
            var x = minX
            while x <= maxX {
                let offset = y * bytesPerRow + x * 4
                let r = Int(buffer[offset])
                let g = Int(buffer[offset + 1])
                let b = Int(buffer[offset + 2])
                let red = full ? (r > 200 && g < 70 && b < 70) : (r > 200 && r - g > 70 && r - b > 70)
                if red {
                    return true
                }
                x += 2
            }
            y += 2
        }
        return false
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
