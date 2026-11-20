import UIKit
import XoppCore

/// UI-test scripts for select. They run on the main thread when Replay is tapped.
enum SelectionReplay {
    static func isScript(_ name: String) -> Bool {
        switch name {
        case "select-drag", "select-ready", "lasso-dense":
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
        default:
            break
        }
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
