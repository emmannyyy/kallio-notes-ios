import UIKit
import XCTest

/// Issue #5: laser pointer tool.
/// Picked from More tools, draws a red fading trail on the overlay only (1.5 s linear fade),
/// respects Finger draws, stops its CADisplayLink when clear, and never changes undo or saved XML.
final class LaserUITests: XCTestCase {
    func testLaserTrailShowsFadesAfter1_5sAndLeavesDocumentUnchanged() {
        let app = XCUIApplication()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1"]
        app.launch()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntil(debug, timeout: 30) { report in
            report["settled"] as? Bool == true && number(report, "tilesReady") > 0
        }, debug.label)

        // Pick Laser pointer via More tools.
        let more = app.buttons["more-tools"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()

        let laserButton = app.buttons["tool-laser"]
        XCTAssertTrue(laserButton.waitForExistence(timeout: 5))
        laserButton.tap()

        XCTAssertTrue(waitUntil(debug) { $0["tool"] as? String == "laser" }, debug.label)
        XCTAssertEqual(more.value as? String, "selected")
        XCTAssertFalse(laserButton.isHittable)

        // Capture baseline document, undo, dirty, and XML state.
        let before = json(debug.label)
        let xmlHashBefore = before["documentXMLHash"] as? String ?? ""
        XCTAssertFalse(xmlHashBefore.isEmpty, debug.label)
        let strokesBefore = strokes(before)
        let undoBefore = number(before, "undoDepth")
        let generationBefore = number(before, "generation")
        let tileRendersBefore = number(before, "tileRenders")
        let wetBefore = number(before, "wetFullRedraws")

        // With Finger draws off, a finger drag must not draw a laser trail.
        let scroll = app.scrollViews["document-scroll"]
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.45))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.50))
        start.press(forDuration: 0.05, thenDragTo: end)
        let afterOff = json(debug.label)
        XCTAssertEqual(afterOff["laserActive"] as? Bool, false, debug.label)
        XCTAssertEqual(number(afterOff, "laserFrames"), 0, accuracy: 0.1, debug.label)

        // Turn on Finger draws and draw a laser trail across the blank white page.
        let finger = app.buttons["finger-draws"]
        XCTAssertTrue(finger.waitForExistence(timeout: 5))
        finger.tap()
        XCTAssertTrue(waitUntil(debug) { $0["fingerDraws"] as? Bool == true }, debug.label)

        start.press(forDuration: 0.05, thenDragTo: end)

        // Immediately after lifting, the trail should still be visible and animating.
        let during = json(debug.label)
        XCTAssertEqual(during["laserActive"] as? Bool, true, debug.label)
        XCTAssertEqual(during["laserAnimating"] as? Bool, true, debug.label)
        XCTAssertGreaterThanOrEqual(number(during, "laserTrails"), 1, debug.label)
        XCTAssertGreaterThanOrEqual(number(during, "laserPoints"), 2, debug.label)
        XCTAssertGreaterThanOrEqual(number(during, "laserFrames"), 1, debug.label)

        // Verify red laser pixels are visibly rendered on screen while the trail is alive.
        let activeShot = XCUIScreen.main.screenshot().image
        XCTAssertTrue(hasRedPixels(in: activeShot, inside: scroll.frame), "Expected visible red laser trail on screen")

        // Wait for the 1.5 s linear fade to finish and stop the CADisplayLink.
        XCTAssertTrue(waitUntil(debug, timeout: 5) { report in
            report["laserActive"] as? Bool == false && report["laserAnimating"] as? Bool == false
        }, debug.label)

        let after = json(debug.label)
        XCTAssertEqual(number(after, "laserTrails"), 0, accuracy: 0.1, debug.label)
        XCTAssertGreaterThanOrEqual(number(after, "laserLastFadeMs"), 1400, debug.label)
        XCTAssertLessThan(number(after, "laserLastFadeMs"), 3000, debug.label)

        // Confirm animation stopped (no more frames painted after fade completes).
        let framesAtStop = number(after, "laserFrames")
        Thread.sleep(forTimeInterval: 0.25)
        XCTAssertEqual(number(json(debug.label), "laserFrames"), framesAtStop, accuracy: 0.1, debug.label)

        // Verify the red pixels are gone from the canvas after the fade.
        let fadedShot = XCUIScreen.main.screenshot().image
        XCTAssertFalse(hasRedPixels(in: fadedShot, inside: scroll.frame), "Expected laser trail to be gone after fade")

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

    /// Scans the middle band of `region` (where the drag runs) for bright red laser pixels.
    private func hasRedPixels(in image: UIImage, inside region: CGRect) -> Bool {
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
        let minX = max(0, Int((region.minX + region.width * 0.20) * scaleX))
        let maxX = min(width - 1, Int((region.minX + region.width * 0.78) * scaleX))
        let minY = max(0, Int((region.minY + region.height * 0.35) * scaleY))
        let maxY = min(height - 1, Int((region.minY + region.height * 0.60) * scaleY))
        guard minX < maxX, minY < maxY else { return false }

        var y = minY
        while y <= maxY {
            var x = minX
            while x <= maxX {
                let offset = y * bytesPerRow + x * 4
                let r = Int(buffer[offset])
                let g = Int(buffer[offset + 1])
                let b = Int(buffer[offset + 2])
                if r > 200 && r - g > 70 && r - b > 70 {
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
