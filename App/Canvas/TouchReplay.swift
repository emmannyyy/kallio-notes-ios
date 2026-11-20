import UIKit
import XoppCore

/// UI-test scripts for multi-finger commands and image insert. Samples go through the same classifier as a real touch.
enum TouchReplay {
    static func isScript(_ name: String) -> Bool {
        switch name {
        case "touch-undo", "touch-redo", "touch-swipe", "touch-pinch", "insert-image":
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
        default:
            break
        }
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
    private static func swipe(dx: CGFloat, dy: CGFloat) -> [MultiTouchCommandRecognizer.Sample] {
        let start = [
            CGPoint(x: 200, y: 400),
            CGPoint(x: 260, y: 400),
            CGPoint(x: 230, y: 450),
        ]
        let ends = start.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        let mids = zip(start, ends).map { CGPoint(x: ($0.x + $1.x) / 2, y: ($0.y + $1.y) / 2) }
        return start.enumerated().map { sample($0.offset, .began, $0.element, 2000) }
            + mids.enumerated().map { sample($0.offset, .moved, $0.element, 2100) }
            + ends.enumerated().map { sample($0.offset, .ended, $0.element, 2200) }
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
