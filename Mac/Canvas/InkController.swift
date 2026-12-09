import AppKit
import KallioEditor
import XoppCore
import XoppRender

/// Takes the left drags of one tool on the canvas. `CanvasDocumentView` asks each handler in turn;
/// the first whose `mouseDown` returns true gets the rest of that drag.
protocol CanvasInputHandler: AnyObject {
    func mouseDown(_ event: NSEvent) -> Bool
    func mouseDragged(_ event: NSEvent)
    func mouseUp(_ event: NSEvent)
    /// Escape, a scroll or zoom, the window losing key: drop a drag in progress without an edit.
    func cancel()
}

/// Pen and highlighter: `NSEvent` → `InkSample` → `InkInputPipeline` → commit. Also owns the
/// window's undo and redo, so every tool's edits go through `push`, `pushStructure`, `undo`
/// and `redo` here.
final class InkController: CanvasInputHandler {
    private struct Hold {
        var page: Int
        var tiles: Set<TileIndex>
    }

    /// Held ink goes after this long even when a tile never lands.
    private static let holdTimeout: TimeInterval = 1

    private weak var canvas: CanvasViewController?
    private let state: EditorState
    private let wet: MacWetInkView
    private let pipeline: InkInputPipeline
    private var coordinator: CommitCoordinator?
    private weak var coordinatorModel: XoppDocument?

    /// Frozen at pen-down; non-nil exactly while a stroke is down.
    private var anchor: StrokeAnchor?
    private var strokeTool = EditorTool.pen
    private var strokePointer = InkPointer.mouse
    /// A drag from the tablet's eraser end: taken, and ignored.
    private var swallowing = false
    /// One-sample buffer handed to the pipeline, so a drag event allocates no array here.
    private var batch = [InkSample(x: 0, y: 0, time: 0)]

    private var wetHold: Hold?
    private var heldHold: Hold?
    private var holdWork: DispatchWorkItem?

    private var proximityDevice: NSEvent.PointingDeviceType?
    private var proximityMonitor: Any?
    private var coalescingOff = false

    init(canvas: CanvasViewController, state: EditorState, wet: MacWetInkView) {
        self.canvas = canvas
        self.state = state
        self.wet = wet
        pipeline = InkInputPipeline(surface: wet, counters: canvas.counters)
        wet.render = { [weak self] context, rect in
            self?.pipeline.render(in: context, mustCover: rect)
        }
        canvas.onTileInstalled = { [weak self] page, index in
            self?.tileLanded(page: page, index: index)
        }
        proximityMonitor = NSEvent.addLocalMonitorForEvents(matching: .tabletProximity) { [weak self] event in
            self?.proximityDevice = event.isEnteringProximity ? event.pointingDeviceType : nil
            return event
        }
    }

    deinit {
        if coalescingOff { NSEvent.isMouseCoalescingEnabled = true }
        if let proximityMonitor { NSEvent.removeMonitor(proximityMonitor) }
        holdWork?.cancel()
    }

    /// True while a stroke is down.
    var isDrawing: Bool { anchor != nil }

    // MARK: Events

    func mouseDown(_ event: NSEvent) -> Bool {
        let pointer = InkEventMapping.pointer(subtype: event.subtype, proximityDevice: proximityDevice)
        return feed(
            locationInWindow: event.locationInWindow,
            timestamp: event.timestamp,
            pointer: pointer,
            pressure: event.pressure,
            phase: .down
        )
    }

    func mouseDragged(_ event: NSEvent) {
        feed(
            locationInWindow: event.locationInWindow,
            timestamp: event.timestamp,
            pointer: strokePointer,
            pressure: event.pressure,
            phase: .move
        )
    }

    func mouseUp(_ event: NSEvent) {
        feed(
            locationInWindow: event.locationInWindow,
            timestamp: event.timestamp,
            pointer: strokePointer,
            pressure: event.pressure,
            phase: .up
        )
    }

    /// A tablet reports pressure changes that come without motion as their own events.
    func tabletPoint(_ event: NSEvent) {
        guard anchor != nil, strokePointer == .pen else { return }
        feed(
            locationInWindow: event.locationInWindow,
            timestamp: event.timestamp,
            pointer: .pen,
            pressure: event.pressure,
            phase: .move
        )
    }

    /// The one path for input: the event handlers, the benchmark and the demo all come through here.
    /// Returns true when the drag is ink's (always true for `.move` and `.up`).
    @discardableResult
    func feed(
        locationInWindow: NSPoint,
        timestamp: TimeInterval,
        pointer: InkPointer,
        pressure: Float,
        phase: InkPhase
    ) -> Bool {
        switch phase {
        case .down:
            return begin(locationInWindow: locationInWindow, timestamp: timestamp, pointer: pointer, pressure: pressure)
        case .move:
            guard let anchor else { return true }
            guard state.tool == strokeTool else {
                cancel()
                return true
            }
            batch[0] = sample(locationInWindow, timestamp, pressure, anchor)
            pipeline.move(coalesced: batch, predicted: [])
        case .up:
            if swallowing {
                swallowing = false
                return true
            }
            guard let anchor else { return true }
            guard state.tool == strokeTool else {
                cancel()
                return true
            }
            end(sample(locationInWindow, timestamp, pressure, anchor), page: anchor.pageIndex)
        }
        return true
    }

    func cancel() {
        swallowing = false
        guard anchor != nil else { return }
        anchor = nil
        pipeline.cancel()
        endStrokeSession()
        canvas?.penDown = false
    }

    // MARK: Stroke

    private func begin(locationInWindow: NSPoint, timestamp: TimeInterval, pointer: InkPointer, pressure: Float) -> Bool {
        // A lost mouse-up must not leave two strokes open.
        cancel()
        if pointer == .eraser {
            swallowing = true
            return true
        }
        guard state.tool == .pen || state.tool == .highlighter else { return false }
        // A read-only notebook takes no ink (spec §7).
        guard let canvas, let notebook = canvas.notebook, !notebook.isReadOnly,
              let hit = canvas.pagePoint(fromWindow: locationInWindow),
              notebook.model.pages.indices.contains(hit.page) else { return false }
        // Nor does a damaged page, whose ink would never be saved (spec §8). Damage is only
        // known once the page is loaded.
        let page = notebook.model.pages[hit.page]
        page.load()
        guard page.damage == nil else { return false }
        // The last stroke still waits for its tiles: keep it on screen beside the new one.
        if let hold = wetHold {
            releaseHeld()
            heldHold = hold
            wetHold = nil
            pipeline.handOffHeldInk()
            armHoldTimeout()
        }
        let magnification = canvas.scrollView.magnification
        let visible = canvas.visibleRect
        let anchor = StrokeAnchor(
            pageIndex: hit.page,
            pageFrame: canvas.pageFrame(hit.page),
            zoom: magnification,
            contentOffset: CGPoint(x: visible.minX * magnification, y: visible.minY * magnification),
            screenScale: canvas.backingScale,
            pageWidth: page.width,
            pageHeight: page.height
        )
        wet.scale = canvas.backingScale
        strokeTool = state.tool
        strokePointer = pointer
        self.anchor = anchor
        canvas.penDown = true
        // A 240 Hz tablet must deliver every point.
        NSEvent.isMouseCoalescingEnabled = false
        coalescingOff = true
        let tool: DrawingTool = state.tool == .highlighter ? .highlighter : .pen
        let width = state.inkWidth
        pipeline.begin(
            pageIndex: anchor.pageIndex,
            pageWidth: anchor.pageWidth,
            pageHeight: anchor.pageHeight,
            tool: tool,
            color: state.inkColor,
            width: width,
            dashes: dashesFor(state.inkStyle, width: width),
            sample: sample(locationInWindow, timestamp, pressure, anchor),
            view: InkGeometry.inkView(anchor: anchor),
            clip: InkGeometry.pageClip(anchor: anchor),
            penType: state.penType,
            stabilizer: state.stabilizer,
            pointer: pointer == .pen ? "pen" : "mouse"
        )
        if !pipeline.isDrawing { cancel() }
        return true
    }

    private func sample(_ location: NSPoint, _ timestamp: TimeInterval, _ pressure: Float, _ anchor: StrokeAnchor) -> InkSample {
        let point = canvas?.point(fromWindow: location, onPage: anchor.pageIndex) ?? .zero
        return InkSample(
            x: min(max(0, Double(point.x)), anchor.pageWidth),
            y: min(max(0, Double(point.y)), anchor.pageHeight),
            time: InkEventMapping.milliseconds(timestamp),
            pressure: InkEventMapping.pressure(pressure, pointer: strokePointer)
        )
    }

    private func end(_ sample: InkSample, page: Int) {
        let finished = pipeline.end(sample: sample, squiggle: squiggleCheck(page: page))
        anchor = nil
        endStrokeSession()
        // The canvas stays frozen until the stroke is in the tiles.
        var needsTiles = false
        switch finished {
        case .stroke(let stroke):
            needsTiles = commit(stroke, page: page)
        case .squiggle(let stroke, let indexes):
            needsTiles = applySquiggle(stroke, indexes: indexes, page: page)
        case nil:
            pipeline.releaseOverlay(drawFinal: false)
        }
        canvas?.penDown = false
        if needsTiles { holdUntilTiles(page: page) }
    }

    /// Undoes what pen-down changed outside the stroke itself.
    private func endStrokeSession() {
        guard coalescingOff else { return }
        coalescingOff = false
        NSEvent.isMouseCoalescingEnabled = true
    }

    private func squiggleCheck(page: Int) -> SquiggleCheck? {
        guard UserDefaults.standard.string(forKey: PrefKeys.squiggle) != "0",
              let model = canvas?.notebook?.model, model.pages.indices.contains(page) else { return nil }
        let (layer, _) = editingLayer(model.pages[page])
        return SquiggleCheck(enabled: true, elements: layer.elements, measure: measureTextBox)
    }

    // MARK: Commit

    /// Model edit → into the tiles → wet ink off, in one transaction. Returns true when the page
    /// has no tile yet, so the wet ink has to wait for the next refresh to plan them.
    private func commit(_ stroke: Stroke, page: Int) -> Bool {
        guard let canvas, let editor = editor() else {
            pipeline.releaseOverlay(drawFinal: false)
            return false
        }
        var needsTiles = false
        var cleared = false
        editor.commit(
            pageIndex: page,
            stroke: stroke,
            append: { stroke, layer, fromRevision in
                let result = canvas.appendStroke(stroke, page: page, layer: layer, fromRevision: fromRevision)
                needsTiles = result.needsTiles
                return result
            },
            renderNow: { page, indexes in
                canvas.renderTilesNow(page: page, indexes: indexes)
            },
            clearWet: {
                cleared = true
                self.pipeline.releaseOverlay(drawFinal: false)
            },
            holdWet: { page, indexes in
                self.pipeline.releaseOverlay(drawFinal: true)
                self.wetHold = Hold(page: page, tiles: Set(indexes))
                self.armHoldTimeout()
            }
        )
        recorded(.changeDone)
        canvas.schedulePreviewRefresh(page: page)
        if cleared { canvas.noteCommittedRevision(page: page) }
        return needsTiles
    }

    private func applySquiggle(_ stroke: Stroke, indexes: [Int], page: Int) -> Bool {
        guard let canvas, let model = canvas.notebook?.model, model.pages.indices.contains(page) else {
            pipeline.releaseOverlay(drawFinal: false)
            return false
        }
        let (_, layer) = editingLayer(model.pages[page])
        let before = model.pages[page].revision
        do {
            let edits = try deleteSelection(model, Selection(pageIndex: page, layerIndex: layer, indexes: indexes))
            let removed = edits.flatMap { $0.removed.compactMap(\.model.stroke) }
            // Text or images crossed by the scribble are not strokes: the page refresh paints them.
            canvas.repaint(page: page, strokes: removed, fromRevision: before)
            pipeline.releaseOverlay(drawFinal: false)
            push(edits)
            return false
        } catch {
            return commit(stroke, page: page)
        }
    }

    // MARK: Held ink

    /// Keeps the wet ink until the tiles planned after pen-up show the new stroke.
    private func holdUntilTiles(page: Int) {
        guard let canvas else { return }
        let pending = canvas.pendingTiles(page: page)
        pipeline.releaseOverlay(drawFinal: true)
        wetHold = Hold(page: page, tiles: pending)
        armHoldTimeout()
    }

    private func tileLanded(page: Int, index: TileIndex) {
        if var hold = heldHold, hold.page == page, hold.tiles.remove(index) != nil {
            heldHold = hold
            if hold.tiles.isEmpty { releaseHeld() }
        }
        if var hold = wetHold, hold.page == page, hold.tiles.remove(index) != nil {
            wetHold = hold
            if hold.tiles.isEmpty {
                wetHold = nil
                if anchor == nil { pipeline.releaseOverlay(drawFinal: false) }
            }
        }
        if wetHold == nil, heldHold == nil { holdWork?.cancel() }
    }

    private func releaseHeld() {
        heldHold = nil
        wet.clearHeld()
    }

    /// Scroll, zoom, undo or the timeout: held ink is no longer needed, or no longer in place.
    private func dropHeldInk() {
        holdWork?.cancel()
        releaseHeld()
        guard wetHold != nil else { return }
        wetHold = nil
        if anchor == nil { pipeline.releaseOverlay(drawFinal: false) }
    }

    private func armHoldTimeout() {
        holdWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.dropHeldInk()
            self.canvas?.refreshSoon()
        }
        holdWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.holdTimeout, execute: work)
    }

    /// The viewport moved or zoomed: a stroke in progress is off its anchor.
    func viewportChanged() {
        cancel()
        dropHeldInk()
    }

    /// The canvas is loading or dropping a notebook.
    func documentChanged() {
        cancel()
        dropHeldInk()
        coordinator = nil
        coordinatorModel = nil
        publishHistory()
    }

    // MARK: Edits, undo and redo

    var canUndo: Bool { canvas?.notebook?.history.canUndo ?? false }
    var canRedo: Bool { canvas?.notebook?.history.canRedo ?? false }

    /// Records element edits another tool has already applied to the model (one undo step).
    /// The tool repaints first (`canvas.repaint` or `canvas.pageDidChange`).
    func push(_ edits: [Edit]) {
        guard !edits.isEmpty, let editor = editor() else { return }
        editor.push(edits)
        recorded(.changeDone)
        for page in Set(edits.map(\.pageIndex)) {
            canvas?.schedulePreviewRefresh(page: page)
            canvas?.pageDidChange(page)
        }
    }

    /// Records a page or layer change already applied to the model, and shows it: a new layout
    /// when pages were added, removed, moved or resized, else the listed pages.
    func pushStructure(_ step: StructureStep, pages: [Int]) {
        guard let editor = editor() else { return }
        cancel()
        dropHeldInk()
        editor.pushStructure(step, pages: pages)
        recorded(.changeDone)
        canvas?.structureDidChange(pages: pages)
    }

    func undo() {
        step(forward: false)
    }

    func redo() {
        step(forward: true)
    }

    private func step(forward: Bool) {
        guard anchor == nil, let canvas, let notebook = canvas.notebook, let editor = editor(),
              forward ? editor.canRedo : editor.canUndo else { return }
        dropHeldInk()
        let model = notebook.model
        let structural = forward ? notebook.history.redoIsStructural : notebook.history.undoIsStructural
        // Non-empty only for the one-stroke step, which has a fast path.
        let strokes = forward ? editor.peekRedoStrokes() : editor.peekUndoStrokes()
        let before = strokes.map { model.pages.indices.contains($0.page) ? model.pages[$0.page].revision : 0 }
        let pages = forward ? editor.redo() : editor.undo()
        recorded(forward ? .changeRedone : .changeUndone)
        if structural {
            canvas.structureDidChange(pages: pages)
            return
        }
        for (item, revision) in zip(strokes, before) {
            let appended = forward && canvas.appendStroke(
                item.stroke, page: item.page, layer: item.layer, fromRevision: revision
            ).committed
            if !appended {
                canvas.refreshTiles(page: item.page, stroke: item.stroke, fromRevision: revision)
            }
        }
        for page in pages {
            canvas.schedulePreviewRefresh(page: page)
            canvas.pageDidChange(page)
        }
    }

    /// The commit coordinator of the notebook on screen, made again after a revert.
    private func editor() -> CommitCoordinator? {
        guard let notebook = canvas?.notebook else { return nil }
        if let coordinator, coordinatorModel === notebook.model { return coordinator }
        let made = CommitCoordinator(document: notebook.model, history: notebook.history)
        coordinator = made
        coordinatorModel = notebook.model
        return made
    }

    private func recorded(_ change: NSDocument.ChangeType) {
        canvas?.notebook?.updateChangeCount(change)
        publishHistory()
    }

    private func publishHistory() {
        if state.canUndo != canUndo { state.canUndo = canUndo }
        if state.canRedo != canRedo { state.canRedo = canRedo }
    }
}
