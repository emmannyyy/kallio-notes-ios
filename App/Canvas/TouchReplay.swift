import UIKit
import XoppCore

/// UI-test scripts for multi-finger commands and image insert. Samples go through the same classifier as a real touch.
enum TouchReplay {
    static func isScript(_ name: String) -> Bool {
        switch name {
        case "touch-undo", "touch-redo", "touch-swipe", "touch-pinch", "insert-image",
             "touch-palm-swipe", "touch-hold-zoom", "insert-normalized":
            return true
        default:
            return false
        }
    }

    static func run(_ name: String, on canvas: CanvasViewController) {
        switch name {
        case "touch-undo":
            seed(canvas)
            canvas.performTouch(tap(fingers: 2, at: CGPoint(x: 200, y: 400), gap: 80))
        case "touch-redo":
            seed(canvas)
            canvas.performUndo()
            canvas.performTouch(tap(fingers: 3, at: CGPoint(x: 200, y: 400), gap: 50))
        case "touch-swipe":
            seed(canvas)
            canvas.performTouch(swipe(dx: -80, dy: 8))
        case "touch-pinch":
            seed(canvas)
            canvas.setEditorTool(.select)
            canvas.selection.replayRectangle(page: 0, from: CGPoint(x: 50, y: 170), to: CGPoint(x: 220, y: 250))
            canvas.performTouch(pinch(from: 90, to: 30))
            canvas.performTouch(pinch(from: 30, to: 110))
        case "insert-image":
            canvas.images.placeBundled(named: "mark")
        case "touch-palm-swipe":
            palmSwipe(canvas)
        case "touch-hold-zoom":
            holdZoom(canvas)
        case "insert-normalized":
            normalizedImage(canvas)
        default:
            break
        }
    }

    /// Three small contacts slide while the pen is down, then again 500 ms after pen-up.
    /// Neither is an undo.
    private static func palmSwipe(_ canvas: CanvasViewController) {
        seed(canvas)
        let start = [
            CGPoint(x: 200, y: 400),
            CGPoint(x: 260, y: 400),
            CGPoint(x: 230, y: 450),
        ]
        canvas.performTouch(samples(start, phase: .began, time: 1_000))
        canvas.lockPage(true)
        let nudged = start.map { CGPoint(x: $0.x - 12, y: $0.y + 2) }
        canvas.performTouch(samples(nudged, phase: .moved, time: 1_100))
        canvas.lockPage(false)
        let ended = start.map { CGPoint(x: $0.x - 90, y: $0.y + 4) }
        canvas.performTouch(samples(ended, phase: .moved, time: 1_200))
        canvas.performTouch(samples(ended, phase: .ended, time: 1_300))
        canvas.palm.notePen(at: 10_000)
        canvas.performTouch(swipe(dx: -80, dy: 4, time: 10_500))
    }

    /// A hold that starts with the pen up and ends with it down must not restore a later hold to that zoom.
    private static func holdZoom(_ canvas: CanvasViewController) {
        canvas.scrollView.setZoomScale(2, animated: false)
        canvas.holdZoomForThreeFingers(true)
        canvas.lockPage(true)
        canvas.scrollView.setZoomScale(1.5, animated: false)
        canvas.holdZoomForThreeFingers(false)
        canvas.holdZoomForThreeFingers(true)
        canvas.lockPage(false)
        canvas.holdZoomForThreeFingers(false)
        canvas.scriptZoom = Double(canvas.scrollView.zoomScale)
    }

    /// A wide bitmap stored with a 90° EXIF flag. The saved pixels are upright and capped at 2400.
    private static func normalizedImage(_ canvas: CanvasViewController) {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 10), format: format)
        let base = renderer.image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 3000, height: 10))
        }
        guard let cg = base.cgImage else { return }
        let turned = UIImage(cgImage: cg, scale: 1, orientation: .right)
        canvas.images.placeImage(turned)
    }

    private static func seed(_ canvas: CanvasViewController) {
        let stroke = Stroke(
            tool: "pen",
            color: canvas.penColor,
            width: 1.5,
            points: [
                StrokePoint(x: 80, y: 200, z: -1),
                StrokePoint(x: 180, y: 220, z: -1),
            ]
        )
        canvas.commitStroke(stroke, pageIndex: 0)
    }

    private static func tap(fingers: Int, at centre: CGPoint, gap: CGFloat) -> [MultiTouchCommandRecognizer.Sample] {
        let points = (0..<fingers).map { id -> CGPoint in
            let angle = CGFloat(id) * 2 * .pi / CGFloat(max(fingers, 1))
            return CGPoint(x: centre.x + cos(angle) * gap, y: centre.y + sin(angle) * gap)
        }
        return points.enumerated().map { sample($0.offset, .began, $0.element, 1000) }
            + points.enumerated().map { sample($0.offset, .ended, $0.element, 1100) }
    }

    /// Three fingers keep their spread and the centroid moves. dx −71 / dy 10 is undo; dx 71 is redo.
    private static func swipe(dx: CGFloat, dy: CGFloat, time: Double = 2000) -> [MultiTouchCommandRecognizer.Sample] {
        let start = [
            CGPoint(x: 200, y: 400),
            CGPoint(x: 260, y: 400),
            CGPoint(x: 230, y: 450),
        ]
        let ends = start.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        let mids = zip(start, ends).map { CGPoint(x: ($0.x + $1.x) / 2, y: ($0.y + $1.y) / 2) }
        return start.enumerated().map { sample($0.offset, .began, $0.element, time) }
            + mids.enumerated().map { sample($0.offset, .moved, $0.element, time + 100) }
            + ends.enumerated().map { sample($0.offset, .ended, $0.element, time + 200) }
    }

    private static func samples(
        _ points: [CGPoint],
        phase: MultiTouchCommandRecognizer.Sample.Phase,
        time: Double
    ) -> [MultiTouchCommandRecognizer.Sample] {
        points.enumerated().map { sample($0.offset, phase, $0.element, time) }
    }

    /// Three fingers on a circle. `from` and `to` are the radius; the mean spread is that radius.
    private static func pinch(from: CGFloat, to: CGFloat) -> [MultiTouchCommandRecognizer.Sample] {
        let centre = CGPoint(x: 300, y: 500)
        let start = (0..<3).map { id -> CGPoint in
            let angle = CGFloat(id) * 2 * .pi / 3
            return CGPoint(x: centre.x + cos(angle) * from, y: centre.y + sin(angle) * from)
        }
        let ends = (0..<3).map { id -> CGPoint in
            let angle = CGFloat(id) * 2 * .pi / 3
            return CGPoint(x: centre.x + cos(angle) * to, y: centre.y + sin(angle) * to)
        }
        let mids = zip(start, ends).map { CGPoint(x: ($0.x + $1.x) / 2, y: ($0.y + $1.y) / 2) }
        return start.enumerated().map { sample($0.offset, .began, $0.element, 3000) }
            + mids.enumerated().map { sample($0.offset, .moved, $0.element, 3100) }
            + ends.enumerated().map { sample($0.offset, .ended, $0.element, 3200) }
    }

    private static func sample(
        _ id: Int,
        _ phase: MultiTouchCommandRecognizer.Sample.Phase,
        _ point: CGPoint,
        _ time: Double
    ) -> MultiTouchCommandRecognizer.Sample {
        MultiTouchCommandRecognizer.Sample(id: id, phase: phase, x: point.x, y: point.y, time: time, major: 12)
    }
}
