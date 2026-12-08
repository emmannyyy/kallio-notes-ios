#if DEBUG
import KallioEditor
import UIKit
import XoppCore
import XoppSync

/// UI-test scripts for multi-finger commands, Pencil hooks, clipboard/cloud fixtures, and image insert.
/// Samples go through the same classifiers and controllers as real user input.
enum TouchReplay {
    static func isScript(_ name: String) -> Bool {
        switch name {
        case "touch-undo", "touch-redo", "touch-swipe", "touch-swipe-right", "touch-pinch", "insert-image",
             "touch-palm-swipe", "touch-hold-zoom", "insert-normalized",
             "pencil-tap-eraser", "pencil-tap-previous", "pencil-tap-color", "pencil-tap-ink", "pencil-tap-ignore",
             "pencil-squeeze", "pencil-squeeze-ignore",
             "shape-constrain-rect", "shape-constrain-line",
             "mouse-stroke", "whiteboard-dense",
             "seed-external-image", "seed-external-text",
             "cloud-offline", "cloud-online", "cloud-save-now", "cloud-remote-bump", "cloud-check-now",
             "cloud-check-race", "cloud-check-then-edit",
             "end-editing", "space-down", "space-up",
             "laser-continue-in-fade", "laser-lift":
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
        case "touch-swipe-right":
            seed(canvas)
            canvas.performTouch(swipe(dx: -80, dy: 8))
            canvas.performTouch(swipe(dx: 80, dy: 6, time: 4000))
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
        case "pencil-tap-eraser":
            #if DEBUG
            canvas.pencil.debugTriggerTap(.switchEraser)
            #endif
        case "pencil-tap-previous":
            #if DEBUG
            canvas.pencil.debugTriggerTap(.switchPrevious)
            #endif
        case "pencil-tap-color":
            #if DEBUG
            canvas.pencil.debugTriggerTap(.showColorPalette)
            #endif
        case "pencil-tap-ink":
            #if DEBUG
            canvas.pencil.debugTriggerTap(.showInkAttributes)
            #endif
        case "pencil-tap-ignore":
            #if DEBUG
            canvas.pencil.debugTriggerTap(.ignore)
            #endif
        case "pencil-squeeze":
            #if DEBUG
            canvas.pencil.debugTriggerSqueeze(ignore: false)
            #endif
        case "pencil-squeeze-ignore":
            #if DEBUG
            canvas.pencil.debugTriggerSqueeze(ignore: true)
            #endif
        case "shape-constrain-rect":
            constrainShape(canvas, kind: .rect, from: CGPoint(x: 100, y: 150), to: CGPoint(x: 260, y: 210))
        case "shape-constrain-line":
            constrainShape(canvas, kind: .line, from: CGPoint(x: 100, y: 200), to: CGPoint(x: 260, y: 265))
        case "mouse-stroke":
            mouseStroke(canvas)
        case "whiteboard-dense":
            denseWhiteboard(canvas)
        case "seed-external-image":
            seedExternalImage()
        case "seed-external-text":
            seedExternalText()
        case "cloud-offline":
            MainActor.assumeIsolated { CloudSession.shared.setOnline(false) }
        case "cloud-online":
            MainActor.assumeIsolated { CloudSession.shared.setOnline(true) }
        case "cloud-save-now":
            MainActor.assumeIsolated { CloudSession.shared.saveToCloud() }
        case "cloud-remote-bump":
            remoteCloudBump(canvas)
        case "cloud-check-now":
            MainActor.assumeIsolated { CloudSession.shared.checkStale() }
        case "cloud-check-race":
            // #79: a stroke lands after the stale check left for the sync queue, before its answer.
            MainActor.assumeIsolated { CloudSession.shared.checkStale() }
            mouseStroke(canvas)
        case "cloud-check-then-edit":
            // #79: an edit that reaches the document while the reload downloads (with
            // `-xwCloudReloadDelayMs`), the way a hardware-keyboard command could under the overlay.
            MainActor.assumeIsolated { CloudSession.shared.checkStale() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak canvas] in
                guard let canvas else { return }
                mouseStroke(canvas)
            }
        case "laser-continue-in-fade":
            laserContinueInFade(canvas)
        case "laser-lift":
            canvas.laserController.end()
        case "end-editing":
            canvas.view.endEditing(true)
        case "space-down":
            // XCUITest cannot hold a key through a drag: this is the state Space-down sets.
            canvas.setSpacePan(true)
        case "space-up":
            canvas.setSpacePan(false)
        default:
            break
        }
    }

    private static func constrainShape(_ canvas: CanvasViewController, kind: ShapeKind, from: CGPoint, to: CGPoint) {
        guard let pageView = canvas.scrollView.pageViews.first else { return }
        canvas.setEditorTool(.shape)
        canvas.shapeTool.kind = kind
        let anchor = canvas.makeAnchor(pageView)
        canvas.shapeTool.begin(anchor: anchor, point: from, tool: .shape, color: canvas.penColor, width: canvas.penWidth, style: canvas.penStyle)
        canvas.shapeTool.move(to: to, constrain: true)
        canvas.shapeTool.end(at: to, constrain: true)
    }

    /// Exercises `InkInputPipeline` with `pointer: "mouse"` and light smoothing (`PEN-08`).
    private static func mouseStroke(_ canvas: CanvasViewController) {
        guard let pageView = canvas.scrollView.pageViews.first else { return }
        let anchor = canvas.makeAnchor(pageView)
        let clock = ProcessInfo.processInfo.systemUptime * 1000
        var samples: [InkSample] = []
        for i in 0...24 {
            let jitter = (i == 0 || i == 24) ? 0.0 : (i % 2 == 0 ? 4.0 : -4.0)
            samples.append(InkSample(x: 60 + Double(i) * 10, y: 220 + jitter, time: clock + Double(i) * 8, pressure: 0.5))
        }
        guard let first = samples.first, let last = samples.last else { return }
        canvas.pipeline.begin(
            pageIndex: anchor.pageIndex,
            pageWidth: anchor.pageWidth,
            pageHeight: anchor.pageHeight,
            tool: .pen,
            color: canvas.penColor,
            width: canvas.penWidth,
            sample: first,
            view: InkGeometry.inkView(anchor: anchor),
            clip: InkGeometry.pageClip(anchor: anchor),
            penType: .fountain,
            stabilizer: .light,
            pointer: "mouse"
        )
        for sample in samples.dropFirst() {
            canvas.pipeline.move(coalesced: [sample], predicted: [])
        }
        if let finished = canvas.pipeline.end(sample: last), case .stroke(let stroke) = finished {
            canvas.commitStroke(stroke, pageIndex: anchor.pageIndex)
        }
    }

    /// Seeds 2,000 strokes across a 3600×2400 whiteboard to verify viewport tile culling (`WBD-07`).
    private static func denseWhiteboard(_ canvas: CanvasViewController) {
        guard let page = canvas.document.pages.first else { return }
        page.setSize(width: max(page.width, 3600), height: max(page.height, 2400))
        let (layer, _) = editingLayer(page)
        for index in 0..<2000 {
            let x = Double(index % 50) * 68 + 40
            let y = Double(index / 50) * 56 + 40
            let stroke = Stroke(
                tool: "pen",
                color: Rgba(r: 0x33, g: 0x33, b: 0xcc),
                width: 1.5,
                points: [
                    StrokePoint(x: x, y: y, z: -1),
                    StrokePoint(x: x + 24, y: y + 8, z: -1),
                ]
            )
            layer.elements.append(.stroke(stroke))
        }
        page.touch()
        canvas.cachedStrokeCounts = nil
        canvas.scrollView.relayout(canvas.document)
        canvas.markFrameDirty()
        canvas.sync(.settled)
    }

    private static func seedExternalImage() {
        ClipboardService.shared.clear()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 48, height: 48), format: format).image { ctx in
            UIColor(red: 0.1, green: 0.7, blue: 0.2, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 48, height: 48))
        }
        UIPasteboard.general.image = image
    }

    private static func seedExternalText() {
        ClipboardService.shared.clear()
        UIPasteboard.general.string = "External note from another app"
    }

    /// Simulates a second device saving a newer version into the in-memory preview cloud store (`SAV-06`).
    private static func remoteCloudBump(_ canvas: CanvasViewController) {
        guard let id = canvas.session?.notebookId, !id.isEmpty else { return }
        let store = MainActor.assumeIsolated { CloudSession.shared.previewStore }
        SyncEngine.shared.queue.sync {
            guard var row = store.notebooks[id] else { return }
            let nextVersion = row.version + 1
            let remoteDoc = blankLinedDocument()
            let remoteStroke = Stroke(
                tool: "pen",
                color: Rgba(r: 0xdc, g: 0x26, b: 0x26),
                width: 2,
                points: [StrokePoint(x: 40, y: 60, z: -1), StrokePoint(x: 240, y: 60, z: -1)]
            )
            _ = try? insertStroke(remoteDoc, pageIndex: 0, stroke: remoteStroke)
            if let bytes = try? encodeXopp(remoteDoc.saver.xml(remoteDoc)) {
                let path = "\(row.ownerId)/\(id)/\(nextVersion).xopp"
                store.files[path] = bytes
                row.xoppPath = path
            }
            row.version = nextVersion
            row.updatedAt = SyncClock.iso(Date())
            store.notebooks[id] = row
        }
    }

    /// TLS-01: one laser stroke, real time until the session is fading, then a pen-down that continues it.
    /// The second stroke is left down (pen held) so the test can look at it; `laser-lift` lifts it.
    /// Drives `LaserController` (display link, overlay drawing) directly because XCUITest cannot place a touch
    /// inside the 500 ms fade window reliably.
    private static func laserContinueInFade(_ canvas: CanvasViewController) {
        let laser = canvas.laserController!
        laser.begin(page: 0, x: 120, y: 160)
        for i in 1...24 {
            laser.move(x: 120 + Double(i) * 12, y: 160 + sin(Double(i) / 3) * 18)
        }
        spin(seconds: 0.15)
        laser.end()
        let deadline = Date().addingTimeInterval(3)
        while laser.phase != "fading" && Date() < deadline {
            spin(seconds: 0.01)
        }
        spin(seconds: 0.2)
        laser.begin(page: 0, x: 120, y: 300)
        for i in 1...24 {
            laser.move(x: 120 + Double(i) * 12, y: 300 + cos(Double(i) / 3) * 18)
        }
        spin(seconds: 0.1)
    }

    /// Lets the main run loop (and the laser's display link) run for `seconds`.
    private static func spin(seconds: TimeInterval) {
        let until = Date().addingTimeInterval(seconds)
        while Date() < until {
            RunLoop.current.run(mode: .default, before: min(until, Date().addingTimeInterval(0.01)))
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
#endif
