#if DEBUG
import UIKit
import XoppCore

/// Screenshots of the ruler without XCUITest (SHP-10): `-xwRulerDemo` turns the ruler on at 30° and
/// draws one line along its top edge. `-xwRulerZoom 3` zooms to 300% first. Combine with the
/// `ShotHarness` arguments (`-xwShow editor -xwOrient landscape -xwSplitWidth 320`) or with
/// `-xwUITest 1 -xwBlank 1`.
enum RulerDemo {
    private static var started = false

    static func startIfRequested(_ canvas: CanvasViewController) {
        let args = LaunchArgs.current
        let check = args.contains("-xwRulerCheck")
        guard !started, check || args.contains("-xwRulerDemo"), canvas.view.window != nil else { return }
        started = true
        Task { @MainActor in
            if check {
                await RulerCheck.run(canvas)
            } else {
                await run(canvas)
            }
        }
    }

    @MainActor
    private static func run(_ canvas: CanvasViewController) async {
        // Past the opening layout, and any rotation or window resize the harness asked for.
        await pause(1.5)
        if let raw = value("-xwRulerZoom"), let zoom = Double(raw) {
            canvas.zoom(by: zoom / max(Double(canvas.scrollView.zoomScale), 0.01))
            await pause(0.8)
        }
        canvas.setRuler(true)
        canvas.rulerController.setAngle(-30 * .pi / 180)
        drawAlongTheRuler(canvas)
        canvas.publishDebug()
    }

    /// One locked line along the top edge, through the same path a Pencil stroke takes.
    private static func drawAlongTheRuler(_ canvas: CanvasViewController) {
        guard let ruler = canvas.rulerController.model else { return }
        let zoom = canvas.scrollView.zoomScale
        let top = toPage(ruler.screenModel, ruler.length * 0.1, -4)
        let end = toPage(ruler.screenModel, ruler.length * 0.7, -4)
        guard let pageView = canvas.pageView(atScreen: CGPoint(x: top.x, y: top.y)),
              let onPage = canvas.rulerPageRuler(pageView) else { return }
        let from = canvas.pagePointOnPage(CGPoint(x: top.x, y: top.y), pageView)
        let to = canvas.pagePointOnPage(CGPoint(x: end.x, y: end.y), pageView)
        guard let side = canvas.rulerController.beginLock(onPage, point: from, zoom: zoom, onBodyLocks: true),
              let ends = canvas.rulerController.lockedEnds(start: from, current: to, side: side, width: 2.26) else { return }
        let stroke = pathStroke(.pen, [ends.0, ends.1], canvas.penColor, 2.26, kind: "line")
        canvas.rulerController.endLock()
        canvas.commitStroke(stroke, pageIndex: pageView.index)
    }

    private static func value(_ name: String) -> String? {
        let args = LaunchArgs.current
        guard let index = args.firstIndex(of: name), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }

    private static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}
#endif
