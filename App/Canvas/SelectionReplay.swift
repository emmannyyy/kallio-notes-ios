#if DEBUG
import KallioEditor
import UIKit
import XoppCore

/// UI-test scripts for select. They run on the main thread when Replay is tapped.
enum SelectionReplay {
    static func isScript(_ name: String) -> Bool {
        switch name {
        case "select-drag", "select-ready", "lasso-dense", "select-move-undo", "select-palm",
             "select-tap", "select-pick-existing", "select-lasso", "select-resize-flat", "select-resize-corner", "select-rotate-handle":
            return true
        default:
            return false
        }
    }

    static func run(_ name: String, on canvas: CanvasViewController) {
        switch name {
        case "select-drag":
            drag(canvas)
        case "select-ready":
            ready(canvas)
        case "lasso-dense":
            dense(canvas)
        case "select-move-undo":
            moveUndo(canvas)
        case "select-palm":
            palm(canvas)
        case "select-tap":
            tapSelect(canvas)
        case "select-pick-existing":
            canvas.setEditorTool(.select)
            canvas.selection.replayRectangle(page: 0, from: CGPoint(x: 50, y: 170), to: CGPoint(x: 220, y: 250))
        case "select-lasso":
            lassoSelect(canvas)
        case "select-resize-flat":
            resizeFlat(canvas)
        case "select-resize-corner":
            resizeCorner(canvas)
        case "select-rotate-handle":
            rotateHandle(canvas)
        default:
            break
        }
    }

    /// Move a stroke 300 pt at zoom 2, then undo. The tiles at both positions are what the test samples.
    private static func moveUndo(_ canvas: CanvasViewController) {
        seedLine(canvas, x0: 80, y0: 200, x1: 180, y1: 220)
        canvas.scrollView.setZoomScale(2, animated: false)
        canvas.markFrameDirty()
        canvas.sync(.settled)
        if let pageView = canvas.scrollView.pageViews.first {
            let indexes = Array(pageView.tiles.records.keys)
            _ = canvas.renderTilesNow(pageIndex: 0, indexes: indexes)
        }
        canvas.setEditorTool(.select)
        canvas.selection.replaySelectAndDrag(
            page: 0,
            from: CGPoint(x: 40, y: 160),
            to: CGPoint(x: 220, y: 260),
            drag: CGPoint(x: 300, y: 0),
            steps: 8
        )
        canvas.performUndo()
        canvas.inkProbes = [(x: 130, y: 210), (x: 430, y: 210)]
        canvas.publishHashes = true
    }

    /// A resting palm is ignored, and a palm during a pencil drag does not cancel the select.
    private static func palm(_ canvas: CanvasViewController) {
        seedLine(canvas, x0: 80, y0: 200, x1: 180, y1: 220)
        canvas.setEditorTool(.select)
        let resting = canvas.selection.debugContacts(["palm", "pencil"])
        let during = canvas.selection.debugContacts(["pencil", "palm"])
        canvas.selection.recordGate(resting + "|" + during)
        canvas.selection.replayRectangle(page: 0, from: CGPoint(x: 50, y: 170), to: CGPoint(x: 220, y: 250))
    }

    private static func drag(_ canvas: CanvasViewController) {
        seedLine(canvas, x0: 80, y0: 200, x1: 180, y1: 220)
        canvas.setEditorTool(.select)
        canvas.selection.replaySelectAndDrag(
            page: 0,
            from: CGPoint(x: 50, y: 170),
            to: CGPoint(x: 220, y: 250),
            drag: CGPoint(x: 50, y: 0),
            steps: 8
        )
    }

    private static func ready(_ canvas: CanvasViewController) {
        seedLine(canvas, x0: 80, y0: 200, x1: 180, y1: 220)
        canvas.setEditorTool(.select)
        canvas.selection.replayRectangle(page: 0, from: CGPoint(x: 50, y: 170), to: CGPoint(x: 220, y: 250))
    }

    private static func tapSelect(_ canvas: CanvasViewController) {
        seedLine(canvas, x0: 80, y0: 200, x1: 180, y1: 200)
        canvas.setEditorTool(.select)
        canvas.selection.replayTap(page: 0, at: CGPoint(x: 130, y: 200))
    }

    private static func lassoSelect(_ canvas: CanvasViewController) {
        seedLine(canvas, x0: 80, y0: 200, x1: 180, y1: 220)
        seedLine(canvas, x0: 360, y0: 420, x1: 440, y1: 440)
        canvas.setEditorTool(.select)
        canvas.selection.replayLasso(page: 0, points: [
            CGPoint(x: 60, y: 170),
            CGPoint(x: 210, y: 170),
            CGPoint(x: 210, y: 250),
            CGPoint(x: 60, y: 250),
        ])
    }

    private static func resizeFlat(_ canvas: CanvasViewController) {
        seedLine(canvas, x0: 80, y0: 200, x1: 180, y1: 200)
        canvas.setEditorTool(.select)
        canvas.selection.replayResize(
            page: 0,
            from: CGPoint(x: 50, y: 170),
            to: CGPoint(x: 210, y: 230),
            handle: "se",
            toPoint: CGPoint(x: 280, y: 200)
        )
    }

    private static func resizeCorner(_ canvas: CanvasViewController) {
        seedLine(canvas, x0: 80, y0: 200, x1: 180, y1: 300)
        canvas.setEditorTool(.select)
        canvas.selection.replayResize(
            page: 0,
            from: CGPoint(x: 50, y: 170),
            to: CGPoint(x: 210, y: 330),
            handle: "se",
            toPoint: CGPoint(x: 280, y: 400)
        )
    }

    private static func rotateHandle(_ canvas: CanvasViewController) {
        seedLine(canvas, x0: 100, y0: 240, x1: 220, y1: 240)
        canvas.setEditorTool(.select)
        canvas.selection.replayRotate(
            page: 0,
            from: CGPoint(x: 80, y: 210),
            to: CGPoint(x: 240, y: 270),
            angleRadians: Double.pi / 2
        )
    }

    private static func dense(_ canvas: CanvasViewController) {
        guard let page = canvas.document.pages.first else { return }
        let (layer, _) = editingLayer(page)
        for index in 0..<2000 {
            let x = Double(index % 50) * 10 + 20
            let y = Double(index / 50) * 16 + 40
            let stroke = Stroke(
                tool: "pen",
                color: Rgba(r: 0, g: 0, b: 0),
                width: 1,
                points: [
                    StrokePoint(x: x, y: y, z: -1),
                    StrokePoint(x: x + 6, y: y + 2, z: -1),
                ]
            )
            layer.elements.append(.stroke(stroke))
        }
        page.touch()
        canvas.cachedStrokeCounts = nil
        let poly = [
            Pt(x: 10, y: 30),
            Pt(x: 40, y: 30),
            Pt(x: 40, y: 70),
            Pt(x: 10, y: 70),
        ]
        canvas.selection.timeLasso(page: 0, poly: poly)
    }

    private static func seedLine(_ canvas: CanvasViewController, x0: Double, y0: Double, x1: Double, y1: Double) {
        let stroke = Stroke(
            tool: "pen",
            color: canvas.penColor,
            width: 1.5,
            points: [
                StrokePoint(x: x0, y: y0, z: -1),
                StrokePoint(x: x1, y: y1, z: -1),
            ]
        )
        canvas.commitStroke(stroke, pageIndex: 0)
    }
}
#endif
