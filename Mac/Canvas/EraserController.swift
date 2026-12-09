import AppKit
import Observation
import XoppCore

/// Eraser drag: one history step, a ring at the pointer, and a re-render of only the tiles the
/// ink occupied. Samples apply to the model as they arrive; the history push waits for the
/// mouse-up, so one undo restores the whole drag. A port of the iPad's `EraserController`.
///
/// The eraser comes first in `CanvasDocumentView.inputHandlers`, so a left press it takes never
/// reaches the pen. It takes the press when the eraser tool is active, or when the tablet's
/// eraser end is down whatever the tool is.
///
/// `@unchecked Sendable`: every member runs on the main thread, and the only other user is the
/// `@Sendable` tool-change callback, which hops back to the main queue before touching the class.
final class EraserController: CanvasInputHandler, @unchecked Sendable {
    /// Page points: the half-size passed to `eraseSample`, and the ring's radius (the iPad's 8.5).
    var width: Double = 8.5

    private weak var canvas: CanvasViewController?
    private let state: EditorState
    private let ink: InkController
    private let ring: EraserRingView

    /// True between a press the eraser took and its up or cancel.
    private(set) var isErasing = false
    private var pageIndex = 0
    /// Every edit of the drag in progress, pushed as one history step at the end.
    private var gesture: [Edit] = []
    /// The strokes this drag removed or inserted since the last flush.
    private var dirty: [Stroke] = []
    /// Whether the drag's first sample landed on a tape strip (see `eraseSample`).
    private var startedOnTape: Bool?
    /// The revision the page's tiles still show: the next flush repaints from here.
    private var fromRevision = 0
    private var flushScheduled = false

    init(canvas: CanvasViewController, state: EditorState, ink: InkController, ring: EraserRingView) {
        self.canvas = canvas
        self.state = state
        self.ink = ink
        self.ring = ring
        canvas.documentView.eraserToolActive = state.tool == .eraser
        observeTool()
    }

    // MARK: Events

    func mouseDown(_ event: NSEvent) -> Bool {
        let pointer = InkEventMapping.pointer(subtype: event.subtype, proximityDevice: ink.proximityDevice)
        guard accepts(pointer: pointer) else { return false }
        // A press on the desk is not a press on page 0, and a read-only notebook takes no edits.
        guard let canvas, let document = canvas.notebook?.model,
              canvas.notebook?.isReadOnly == false,
              let hit = canvas.pagePoint(fromWindow: event.locationInWindow),
              document.pages.indices.contains(hit.page) else { return false }
        let page = document.pages[hit.page]
        page.load()
        guard page.damage == nil else { return false }
        begin(page: hit.page, point: hit.point)
        showRing(at: event.locationInWindow)
        return true
    }

    func mouseDragged(_ event: NSEvent) {
        guard isErasing, let canvas else { return }
        // No mouse-moved events while a button is down: the drag carries the ring.
        showRing(at: event.locationInWindow)
        feed(
            page: pageIndex,
            points: [canvas.point(fromWindow: event.locationInWindow, onPage: pageIndex)],
            phase: .move
        )
    }

    func mouseUp(_ event: NSEvent) {
        guard isErasing else { return }
        end()
    }

    /// Escape, a scroll or zoom, the window losing key. Unlike the iPad, the ink already erased
    /// stays erased and is pushed as one step: a model change never goes unrecorded.
    func cancel() {
        guard isErasing else {
            ring.hide()
            return
        }
        end()
        ring.hide()
    }

    /// The ring follows the pointer while the eraser tool is active; nil hides it.
    func mouseMoved(at windowPoint: NSPoint?) {
        guard state.tool == .eraser, let canvas, let windowPoint,
              canvas.notebook != nil,
              canvas.pagePoint(fromWindow: windowPoint) != nil else {
            ring.hide()
            return
        }
        showRing(at: windowPoint)
    }

    /// The test and benchmark entry: the same path as the mouse, in page points.
    /// `.down` takes the drag, `.move` samples, `.up` ends it and pushes one history step.
    @discardableResult
    func feed(page: Int, points: [CGPoint], phase: InkPhase, pointer: InkPointer = .mouse) -> Bool {
        switch phase {
        case .down:
            guard accepts(pointer: pointer), let notebook = canvas?.notebook, !notebook.isReadOnly,
                  notebook.model.pages.indices.contains(page), let first = points.first else { return false }
            let targetPage = notebook.model.pages[page]
            targetPage.load()
            guard targetPage.damage == nil else { return false }
            // A lost mouse-up must not leave two drags open.
            if isErasing { end() }
            begin(page: page, point: first)
            for point in points.dropFirst() { sample(point) }
            scheduleFlush()
        case .move:
            guard isErasing else { return false }
            for point in points { sample(point) }
            scheduleFlush()
        case .up:
            guard isErasing else { return false }
            end()
        }
        return true
    }

    // MARK: Drag

    /// Rule 1: the eraser tool with any pointer, or the tablet's eraser end with any tool.
    private func accepts(pointer: InkPointer) -> Bool {
        pointer == .eraser || state.tool == .eraser
    }

    private func begin(page: Int, point: CGPoint) {
        guard let document = canvas?.notebook?.model, document.pages.indices.contains(page) else { return }
        isErasing = true
        pageIndex = page
        gesture = []
        dirty = []
        startedOnTape = nil
        flushScheduled = false
        // Captured before the first sample moves the revision on.
        fromRevision = document.pages[page].revision
        canvas?.penDown = true
        sample(point)
        scheduleFlush()
    }

    private func end() {
        guard isErasing else { return }
        isErasing = false
        flushNow()
        let edits = gesture
        gesture = []
        if !edits.isEmpty { ink.push(edits) }
        canvas?.penDown = false
        if state.tool != .eraser { ring.hide() }
    }

    /// One sample: XoppCore erases (whole stroke, a cut, or the highlighter only) and the edits
    /// and the strokes they touched are kept for the flush and the history step.
    private func sample(_ point: CGPoint) {
        guard let document = canvas?.notebook?.model, document.pages.indices.contains(pageIndex) else { return }
        let edits = eraseSample(
            document,
            pageIndex: pageIndex,
            Double(point.x),
            Double(point.y),
            width,
            state.eraserMode,
            onlyTool: state.eraserHighlighterOnly ? DrawingTool.highlighter.rawValue : nil,
            startedOnTape: &startedOnTape
        )
        guard !edits.isEmpty else { return }
        gesture.append(contentsOf: edits)
        for edit in edits {
            for piece in edit.removed + edit.inserted {
                if let stroke = piece.model.stroke { dirty.append(stroke) }
            }
        }
    }

    // MARK: Repaint

    /// One paint per turn of the run loop, the same idea as a display frame. A replay that never
    /// returns to the run loop flushes once, at the end.
    private func scheduleFlush() {
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.flushScheduled = false
            guard self.isErasing else { return }
            self.flushNow()
        }
    }

    /// Paints the tiles the erased ink occupied, then remembers the page's new revision.
    private func flushNow() {
        guard !dirty.isEmpty else { return }
        let strokes = dirty
        dirty = []
        canvas?.repaint(page: pageIndex, strokes: strokes, fromRevision: fromRevision)
        if let document = canvas?.notebook?.model, document.pages.indices.contains(pageIndex) {
            fromRevision = document.pages[pageIndex].revision
        }
    }

    // MARK: Ring and cursor

    private func showRing(at windowPoint: NSPoint) {
        guard let canvas else { return }
        let radius = max(CGFloat(width) * canvas.scrollView.magnification, 1)
        ring.show(at: ring.convert(windowPoint, from: nil), radius: radius)
    }

    /// A tool change hides the ring and swaps the canvas cursor. `withObservationTracking` fires
    /// once per read, so it is armed again after every change.
    private func observeTool() {
        withObservationTracking {
            _ = state.tool
        } onChange: { [weak self] in
            // Called before the tool changes: apply it once the change has landed.
            DispatchQueue.main.async { self?.toolChanged() }
        }
    }

    private func toolChanged() {
        let erasing = state.tool == .eraser
        if let canvas {
            canvas.documentView.eraserToolActive = erasing
            canvas.documentView.window?.invalidateCursorRects(for: canvas.documentView)
        }
        if !erasing { ring.hide() }
        observeTool()
    }
}
