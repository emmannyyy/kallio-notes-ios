#if DEBUG
import UIKit
import XoppCore

/// SHP-10 in-app check for when XCUITest cannot run: `-xwUITest 1 -xwBlank 1 -xwRulerCheck`.
/// Does, through the canvas's own calls, each thing that used to lose the ruler, and writes one
/// PASS/FAIL line per step to `Library/Caches/xw-ruler-check.txt`. It sends no touches, so the
/// ruler gestures are not covered here.
@MainActor
enum RulerCheck {
    private static var lines: [String] = []
    private static var failures = 0
    private static var steps = 0

    static func run(_ canvas: CanvasViewController) async {
        await pause(2)
        canvas.setRuler(true)
        guard let placed = canvas.rulerController.model else { return write("FAIL the ruler did not turn on") }
        canvas.rulerController.apply(placed.moved(dx: 40, dy: 170), turning: false)
        canvas.rulerController.setAngle(-30 * .pi / 180)
        guard let kept = canvas.rulerController.model else { return write("FAIL no ruler after moving it") }

        func step(_ name: String, _ action: () -> Void) async {
            action()
            await pause(0.8)
            check(canvas, name, kept)
        }

        await step("turned on, moved and turned") {}
        await step("zoom in 2x") { canvas.zoom(by: 2) }
        await step("zoom out 0.5x") { canvas.zoom(by: 0.5) }
        await step("add a page") { canvas.runPageCommand(.insertAfter) }
        await step("go to page 2") { canvas.jumpToPage(1) }
        await step("repaint every tile") {
            canvas.forceRerender()
            // The UI-test pixel hashing it turns on is too slow to leave running.
            canvas.publishHashes = false
        }
        await step("zoom in 3x (new tile layers)") { canvas.zoom(by: 3) }
        await step("zoom back") { canvas.zoom(by: 1.0 / 3) }
        await step("back to page 1") { canvas.jumpToPage(0) }
        await step("undo the new page") { canvas.performUndo() }
        await step("redo") { canvas.performRedo() }
        await step("duplicate a page") { canvas.runPageCommand(.duplicate) }
        await step("move a page down") { canvas.runPageCommand(.moveDown) }
        await step("rebuild every page view") { canvas.flushPageIndexCaches() }
        await step("open the page sidebar") { canvas.runPageCommand(.sidebar) }
        await step("close the page sidebar") { canvas.runPageCommand(.sidebar) }
        await step("dark appearance") { canvas.overrideUserInterfaceStyle = .dark }
        await step("light appearance") { canvas.overrideUserInterfaceStyle = .light }
        await step("leave the tab and come back") {
            canvas.willDeactivateTab()
            canvas.becomeActiveTab()
        }

        await splitAndBack(canvas, kept)
        await lockedLine(canvas, kept)

        canvas.setRuler(false)
        await pause(0.5)
        record(
            canvas.rulerController.view.isHidden && !canvas.rulerController.isOn && buttonValue(canvas) == "off",
            "put away: hidden, button says \(buttonValue(canvas))"
        )
        canvas.setRuler(true)
        await pause(0.5)
        record(
            !canvas.rulerController.view.isHidden && buttonValue(canvas) == "on",
            "turned on again: button says \(buttonValue(canvas))"
        )
        lines.append("RESULT \(steps - failures)/\(steps) passed")
        write(nil)
    }

    private static func check(_ canvas: CanvasViewController, _ name: String, _ kept: ScreenRuler) {
        guard let now = canvas.rulerController.model else { return record(false, "\(name): ruler is off") }
        let view = canvas.rulerController.view
        let onTop = canvas.view.hitTest(CGPoint(x: now.cx, y: now.cy), with: nil) === view
        let visible = view.window != nil && !view.isHidden && view.alpha > 0 && view.frame.intersects(canvas.view.bounds)
        let unmoved = abs(now.cx - kept.cx) <= 1 && abs(now.cy - kept.cy) <= 1 && abs(now.angle - kept.angle) <= 0.009
        record(
            visible && onTop && unmoved && view.superview === canvas.view && buttonValue(canvas) == "on",
            "\(name): visible=\(visible) onTop=\(onTop) unmoved=\(unmoved) \(describe(now)) "
                + "zoom=\(String(format: "%.2f", Double(canvas.scrollView.zoomScale))) pages=\(canvas.document.pages.count)"
        )
    }

    private static func splitAndBack(_ canvas: CanvasViewController, _ kept: ScreenRuler) async {
        guard let window = canvas.view.window else { return record(false, "no window") }
        let full = window.frame
        window.frame = CGRect(x: 0, y: 0, width: 320, height: full.height)
        window.layoutIfNeeded()
        await pause(1)
        let narrow = canvas.rulerController.model
        let inside = narrow.map { $0.cx >= 0 && $0.cx <= 320 && $0.cy >= 0 && $0.cy <= Double(full.height) } ?? false
        record(
            inside && abs((narrow?.length ?? 0) - 256) < 0.5 && !canvas.rulerController.view.isHidden,
            "window 320 pt wide: \(narrow.map(describe) ?? "off")"
        )
        window.frame = full
        window.layoutIfNeeded()
        await pause(1)
        check(canvas, "window full width again", kept)
    }

    /// A Pencil-path stroke starting on the ruler body: a straight two-point line, ruler unmoved.
    private static func lockedLine(_ canvas: CanvasViewController, _ kept: ScreenRuler) async {
        canvas.jumpToPage(0)
        canvas.zoom(by: 2)
        await pause(0.8)
        let model = kept.screenModel
        let start = toPage(model, kept.length * 0.3, 10)
        let end = toPage(model, kept.length * 0.7, 30)
        let from = CGPoint(x: start.x, y: start.y)
        guard let pageView = canvas.pageView(atScreen: from),
              let onPage = canvas.rulerPageRuler(pageView) else { return record(false, "no page under the ruler") }
        let zoom = canvas.scrollView.zoomScale
        let a = canvas.pagePointOnPage(from, pageView)
        let b = canvas.pagePointOnPage(CGPoint(x: end.x, y: end.y), pageView)
        guard let side = canvas.rulerController.beginLock(onPage, point: a, zoom: zoom, onBodyLocks: true),
              let ends = canvas.rulerController.lockedEnds(start: a, current: b, side: side, width: 2) else {
            return record(false, "a stroke starting on the ruler did not lock")
        }
        canvas.rulerController.endLock()
        // The line is 1 page point (half the width) outside the top edge, all the way along.
        let first = toLocal(onPage, ends.0.x, ends.0.y)
        let last = toLocal(onPage, ends.1.x, ends.1.y)
        record(
            side == -1 && abs(first.t + 1) < 0.01 && abs(last.t + 1) < 0.01 && last.s - first.s > 10,
            "stroke on the ruler after zoom locks to the top edge: length \(formatCm(last.s - first.s))"
        )
        canvas.zoom(by: 0.5)
        await pause(0.8)
        check(canvas, "after the locked stroke", kept)
    }

    private static func buttonValue(_ canvas: CanvasViewController) -> String {
        var queue: [UIView] = [canvas.toolbar.morePopover]
        while let view = queue.popLast() {
            if view.accessibilityIdentifier == "tool-ruler" { return view.accessibilityValue ?? "?" }
            queue.append(contentsOf: view.subviews)
        }
        return "missing"
    }

    private static func describe(_ ruler: ScreenRuler) -> String {
        String(format: "centre=(%.1f,%.1f) angle=%.1f length=%.0f", ruler.cx, ruler.cy, -ruler.angle * 180 / .pi, ruler.length)
    }

    private static func record(_ passed: Bool, _ text: String) {
        steps += 1
        if !passed { failures += 1 }
        lines.append("\(passed ? "PASS" : "FAIL") \(text)")
    }

    private static func write(_ extra: String?) {
        if let extra { lines.append(extra) }
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("xw-ruler-check.txt")
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    private static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}
#endif
