import KallioEditor
import UIKit
import XoppCore
import XoppRender

/// Rectangle and lasso select, then move, resize, and rotate.
/// The ink is rendered once into a sprite at drag start. The tiles are painted once without it,
/// the sprite moves, and pen-up writes one history step.
final class SelectionController {
    enum Mode { case rect, lasso }

    var mode: Mode = .rect
    private(set) var selection: Selection?
    private(set) var passes = 0
    private(set) var rendersDuringDrag = 0
    private(set) var moveSamples = 0
    private(set) var lassoMilliseconds = 0.0
    private(set) var selectGate = ""
    private var cachedBox: Box?
    /// In-app copies. M4f also writes these to the system pasteboard.
    private(set) var board: [Element] = []
    private var boardUses = 0
    var onBoardChange: (([Element]) -> Void)?

    private weak var canvas: CanvasViewController?
    private let chrome = SelectionChromeView()
    private let bar = SelectionActionBar()
    private let sprite = CALayer()
    private var host: PageView?
    private var gesture: Gesture?
    private var live: Live?
    private var renderBaseline = 0
    private let recognizer = SelectionGestureRecognizer()
    /// Hardware keyboard modifiers held during the current drag (Alt frees snapping, Shift is strict 15°).
    var modifiers: UIKeyModifierFlags = []

    // MARK: Shape edit handles (SHP-12..17, kallio-qa specs/shape-edit-handles.md)

    /// SHP-12: one editable shape shows its own handles ("Points") or the 8 resize squares ("Box").
    private(set) var pointsMode = true
    /// SHP-17: the handles were opened by a finger tap while Pen/Highlighter/Shapes stays the tool.
    private(set) var tempEdit = false
    private var handleDrag: HandleDrag?
    /// The last stroke read as a shape, so painting a frame doesn't re-run detection.
    private var shapeCache: (stroke: Stroke, shape: EditableShape?)?
    /// Half of the 44 pt touch target around each shape handle (spec §4).
    static let shapeHandleHit = 22.0
    /// §2: a tap on the selected shape's body toggles Points/Box; moving counts past 6 screen pt.
    static let shapeTapSlop = 6.0

    /// A shape handle being dragged. The stroke is left out of the tiles once the pointer moves
    /// and the edited shape is drawn live on the chrome; pointer-up records one in-place edit.
    private struct HandleDrag {
        /// The stroke and shape as they were at pointer-down: every move is computed from these.
        var stroke: Stroke
        var shape: EditableShape
        var handle: ShapeHandle
        var index: Int
        /// The edited stroke so far (nil until the pointer moves).
        var live: Stroke?
        var lifted: Bool
    }

    private struct Gesture {
        var page: Int
        var x: Double
        var y: Double
        var screenX: Double
        var screenY: Double
        var kind: String
        var points: [Pt]
        var handle: String?
        var origin: Box?
        var pivot: Pt?
        var startAngle: Double?
        /// How far the contact has been from where it landed, in screen points.
        var travel: Double = 0
    }

    private struct Live {
        var region: Box
        var target: Int
        var dx: Double
        var dy: Double
        var rotation: (angle: Double, cx: Double, cy: Double)?
        var resize: (sx: Double, sy: Double, ax: Double, ay: Double)?
    }

    func attach(_ canvas: CanvasViewController) {
        self.canvas = canvas
        canvas.view.addSubview(bar)
        recognizer.controller = self
        recognizer.locate = { [weak canvas] screen in
            guard let canvas, let page = canvas.pageView(atScreen: screen) else { return nil }
            let point = canvas.pagePointOnPage(screen, page)
            return (page.index, Double(point.x), Double(point.y))
        }
        recognizer.onLock = { [weak canvas] down in
            canvas?.lockPage(down)
        }
        recognizer.accepts = { [weak canvas, weak self] touch in
            guard let canvas, !canvas.spacePanHeld, canvas.ribbons.claims(touch) == nil else { return false }
            if touch.type != .pencil, canvas.touchIsOnRuler(touch) { return false }
            let point = touch.location(in: canvas.view)
            if let hit = canvas.view.hitTest(point, with: nil), canvas.touchIsChrome(hit) { return false }
            // SHP-17: while drawing, the recogniser listens only for a contact on a shape handle.
            if canvas.editorTool != .select { return self?.handleHit(screen: point) ?? false }
            return true
        }
        recognizer.rejects = { [weak canvas] touch in
            canvas?.palm.shouldReject(touch) ?? false
        }
        recognizer.onContactBegan = { [weak self] screen in self?.contactBegan(screen) }
        recognizer.onContactMoved = { [weak self] screen in self?.contactMoved(screen) }
        recognizer.onContactEnded = { [weak self] in self?.contactEnded() }
        canvas.view.addGestureRecognizer(recognizer)
        bar.onCopy = { [weak self] in self?.copy() }
        bar.onCut = { [weak self] in self?.cut() }
        bar.onPaste = { [weak self] in
            if let canvas = self?.canvas {
                canvas.pasteFromClipboard()
            } else {
                self?.paste()
            }
        }
        bar.onDuplicate = { [weak self] in self?.duplicate() }
        bar.onRotate = { [weak self] in self?.rotateBy90() }
        bar.onRecolour = { [weak self] in self?.recolour() }
        bar.onDelete = { [weak self] in self?.delete() }
        bar.onEditPoints = { [weak self] in self?.togglePointsMode() }
        sprite.actions = NoAnimation.actions
        sprite.contentsGravity = .resize
    }

    func setEnabled(_ on: Bool) {
        recognizer.isEnabled = on
        if !on {
            cancel()
            clear()
        }
    }

    // MARK: - Shape edit (SHP-12..17)

    /// The selected stroke when exactly one editable shape is selected (SHP-12), else nil.
    func editableOf(_ sel: Selection?) -> (stroke: Stroke, shape: EditableShape, index: Int)? {
        guard let sel, sel.indexes.count == 1, let canvas,
              let page = canvas.document.pages[safe: sel.pageIndex],
              let layer = page.layers[safe: sel.layerIndex],
              case .stroke(let stroke)? = layer.elements[safe: sel.indexes[0]] else { return nil }
        let shape: EditableShape?
        if let cached = shapeCache, cached.stroke === stroke {
            shape = cached.shape
        } else {
            shape = readShape(stroke)
            shapeCache = (stroke, shape)
        }
        guard let shape else { return nil }
        return (stroke, shape, sel.indexes[0])
    }

    /// The shape whose handles show now: one editable shape in Points mode (or a finger-tap edit).
    func activeShape(_ sel: Selection?) -> EditableShape? {
        guard pointsMode || tempEdit else { return nil }
        return editableOf(sel)?.shape
    }

    /// SHP-17: handles opened by a finger tap while Pen/Highlighter/Shapes stays the tool.
    var shapeEditOpen: Bool {
        tempEdit && selection != nil && canvas?.editorTool != .select
    }

    /// The shape handle under a page point of the selection's page (a 44 pt target), if any.
    func shapeHandle(page: Int, x: Double, y: Double) -> ShapeHandle? {
        guard let canvas, let sel = selection, sel.pageIndex == page, let shape = activeShape(sel) else { return nil }
        let zoom = max(Double(canvas.scrollView.zoomScale), 0.15)
        return handleAt(shapeHandles(shape), x, y, radius: Self.shapeHandleHit / zoom)
    }

    /// Is a shape handle under this point of the canvas view (Select tool or an open finger-tap edit)?
    func handleHit(screen: CGPoint) -> Bool {
        guard let canvas, canvas.editorTool == .select || shapeEditOpen,
              let page = canvas.pageView(atScreen: screen) else { return false }
        let point = canvas.pagePointOnPage(screen, page)
        return shapeHandle(page: page.index, x: Double(point.x), y: Double(point.y)) != nil
    }

    /// SHP-12: Points ↔ Box (the action-bar button and a tap on the body). No undo step.
    func togglePointsMode() {
        guard editableOf(selection) != nil else { return }
        pointsMode.toggle()
        refreshChrome()
        canvas?.publishDebug()
    }

    /// SHP-17: a finger tap while drawing. On an editable shape it opens that shape's handles and
    /// the tool stays; elsewhere it closes an open edit. True when it opened one.
    @discardableResult
    func openShapeEdit(page: Int, x: Double, y: Double) -> Bool {
        guard let canvas, canvas.editorTool != .select else { return false }
        if let picked = inkPick(page: page, x: x, y: y), editableOf(picked) != nil {
            tempEdit = true
            setSelection(picked)
            pointsMode = true
            recognizer.isEnabled = true
            refreshChrome()
            canvas.publishDebug()
            return true
        }
        if shapeEditOpen { clear() }
        return false
    }

    /// Close a finger-tap edit (a pen down elsewhere, a tool change). Nothing when none is open.
    func closeShapeEdit() {
        guard tempEdit else { return }
        clear()
    }

    /// Test hook: the shown shape handles (page and window points) and the mode.
    func shapeEditFacts() -> [String: Any] {
        let editable = editableOf(selection)
        let shape = activeShape(selection)
        var handles: [[String: Any]] = []
        if let canvas, let sel = selection, let shape, let pageView = canvas.scrollView.pageViews[safe: sel.pageIndex] {
            for handle in shapeHandles(shape) {
                let screen = pageView.convert(CGPoint(x: handle.x, y: handle.y), to: nil)
                handles.append([
                    "id": handle.id, "role": handle.role.rawValue,
                    "px": handle.x, "py": handle.y,
                    "sx": Double(screen.x), "sy": Double(screen.y),
                ])
            }
        }
        return [
            "mode": editable == nil ? "none" : (shape != nil ? "points" : "box"),
            "temp": shapeEditOpen,
            "kind": editable?.shape.kind.rawValue ?? "",
            "handles": handles,
            "barVisible": !bar.isHidden,
            "barCoversHandles": barCoversHandles(handles),
            "editPointsButton": !bar.editPointsHidden,
        ]
    }

    private func barCoversHandles(_ handles: [[String: Any]]) -> Bool {
        guard !bar.isHidden, let window = bar.window else { return false }
        let frame = bar.convert(bar.bounds, to: window).insetBy(dx: -6, dy: -6)
        return handles.contains { handle in
            guard let x = handle["sx"] as? Double, let y = handle["sy"] as? Double else { return false }
            return frame.contains(CGPoint(x: x, y: y))
        }
    }

    /// Drag the grabbed shape handle to the pointer (SHP-13..15); the shape redraws live.
    private func moveHandle(_ gesture: Gesture, page: Int, x: Double, y: Double, screen: Double) {
        guard var drag = handleDrag, let sel = selection, let canvas, page == gesture.page else { return }
        if !drag.lifted {
            if screen < 1 { return }
            hideForHandleDrag(sel, stroke: drag.stroke)
            drag.lifted = true
        }
        // The handle keeps its offset from where the pointer landed, so it never jumps.
        let to = Pt(x: drag.handle.x + x - gesture.x, y: drag.handle.y + y - gesture.y)
        let options = ShapeDragOptions(
            zoom: Double(canvas.scrollView.zoomScale),
            snap: !modifiers.contains(.alternate),
            strict: modifiers.contains(.shift)
        )
        let next = dragHandle(drag.shape, drag.handle.id, to: to, options)
        let live = strokeWithShape(drag.stroke, next)
        drag.live = live
        handleDrag = drag
        noteMove()
        chrome.state.box = elementBox(.stroke(live), measure: measureTextBox) ?? chrome.state.box
        chrome.state.shape = SelectionChromeView.ShapeChrome(
            handles: shapeHandles(next), active: drag.handle.id, live: live, knob: false
        )
        bar.isHidden = true
    }

    /// Leave the stroke out of the tiles under it; the chrome draws the edited one instead.
    private func hideForHandleDrag(_ sel: Selection, stroke: Stroke) {
        guard let canvas, let pageView = canvas.scrollView.pageViews[safe: sel.pageIndex],
              let box = elementBox(.stroke(stroke), measure: measureTextBox) else { return }
        canvas.rasterizer.cancelPage(sel.pageIndex)
        let region = expandBox(box, 12 + stroke.width)
        let omitted = PageSnapshot(page: pageView.page, omitting: sel.layerIndex, indexes: Set(sel.indexes))
        _ = canvas.renderTilesNow(pageIndex: sel.pageIndex, indexes: tileIndexes(pageView, intersecting: region), snapshot: omitted)
    }

    /// End a handle drag: record `result` as one in-place edit (same element, z-order, layer and
    /// style; one undo step), or put the original back when it is nil or unchanged (§6).
    private func endHandleDrag(_ drag: HandleDrag, result: Stroke?) {
        guard let canvas, let sel = selection else { return }
        let pad = drag.stroke.width + 4
        let oldBox = elementBox(.stroke(drag.stroke), measure: measureTextBox).map { expandBox($0, pad) }
        let before = drag.stroke.points.map { Pt(x: $0.x, y: $0.y) }
        let current = canvas.document.pages[safe: sel.pageIndex]?.layers[safe: sel.layerIndex]?.elements[safe: drag.index]
        let stillThere: Bool
        if case .stroke(let stroke)? = current { stillThere = stroke === drag.stroke } else { stillThere = false }
        if let result, stillThere, !samePoints(result.points.map { Pt(x: $0.x, y: $0.y) }, before, eps: 1e-6) {
            do {
                let edit = try replaceElement(
                    canvas.document, pageIndex: sel.pageIndex, layerIndex: sel.layerIndex, index: drag.index, next: .stroke(result)
                )
                canvas.coordinator.push([edit])
            } catch {}
            let newBox = elementBox(.stroke(result), measure: measureTextBox).map { expandBox($0, pad) }
            // The shape stays selected, handles refreshed, so several drags in a row work.
            finishEdit(pages: [sel.pageIndex], boxes: [oldBox, newBox].compactMap { $0 })
            cachedBox = unionBox(boxes(of: sel))
            refreshChrome()
            return
        }
        if drag.lifted {
            finishEdit(pages: [sel.pageIndex], boxes: oldBox.map { [$0] } ?? [])
        }
        refreshChrome()
    }


    func show(_ next: Selection) {
        setSelection(next)
    }

    func clear() {
        dropSprite()
        if let drag = handleDrag {
            handleDrag = nil
            endHandleDrag(drag, result: nil)
        }
        if tempEdit {
            tempEdit = false
            recognizer.isEnabled = canvas?.editorTool == .select
        }
        pointsMode = true
        selection = nil
        cachedBox = nil
        gesture = nil
        live = nil
        refreshChrome()
    }

    // MARK: - Hold on PDF text (PDF-12)

    /// The contact now down: where it landed, when, how far it has strayed, and the pending hold.
    /// It starts at touch down, before a finger is "armed", so a still finger can be held.
    private struct Press {
        var origin: CGPoint
        var began: CFTimeInterval
        var travel: Double
        var hold: DispatchWorkItem
    }

    private var press: Press?

    private func contactBegan(_ screen: CGPoint) {
        contactEnded()
        let hold = DispatchWorkItem { [weak self] in self?.holdFired() }
        press = Press(origin: screen, began: CACurrentMediaTime(), travel: 0, hold: hold)
        DispatchQueue.main.asyncAfter(deadline: .now() + SelectPress.holdSeconds, execute: hold)
    }

    private func contactMoved(_ screen: CGPoint) {
        guard var press else { return }
        press.travel = max(press.travel, hypot(screen.x - press.origin.x, screen.y - press.origin.y))
        if press.travel >= SelectPress.slop { press.hold.cancel() }
        self.press = press
    }

    private func contactEnded() {
        press?.hold.cancel()
        press = nil
    }

    private func holdFired() {
        guard let canvas, let press, canvas.editorTool == .select, handleDrag == nil, live == nil,
              let pageView = canvas.pageView(atScreen: press.origin) else { return }
        let point = canvas.pagePointOnPage(press.origin, pageView)
        let page = pageView.index
        let (x, y) = (Double(point.x), Double(point.y))
        let hits = SelectPress.Hits(
            selection: onSelection(page: page, x: x, y: y),
            text: canvas.hasPdfText(page: page, x: x, y: y)
        )
        let kind = SelectPress.kind(travel: press.travel, seconds: SelectPress.holdSeconds)
        guard SelectPress.action(kind, hits) == .selectText, recognizer.armForHold() else { return }
        // The contact stops being an ink gesture: drop its rubber band and any ink selection.
        gesture = nil
        setSelection(nil)
        guard canvas.beginPdfSelection(page: page, x: x, y: y) else { return }
        gesture = Gesture(
            page: page, x: x, y: y, screenX: Double(press.origin.x), screenY: Double(press.origin.y),
            kind: "text", points: [], handle: nil, origin: nil, pivot: nil, startAngle: nil
        )
    }

    /// A handle or the body of the current ink selection is under a page point.
    private func onSelection(page: Int, x: Double, y: Double) -> Bool {
        guard let canvas, let sel = selection, sel.pageIndex == page, let box = unionBox(boxes(of: sel)) else { return false }
        let zoom = Double(canvas.scrollView.zoomScale)
        return shapeHandle(page: page, x: x, y: y) != nil
            || grab(sel, box: box, x: x, y: y, zoom: zoom) != nil
            || hits(sel, box: box, x: x, y: y, zoom: zoom)
    }

    // MARK: - Pointer

    func pointerDown(page: Int, x: Double, y: Double, screenX: Double, screenY: Double) {
        guard let canvas, canvas.document.pages.indices.contains(page) else { return }
        canvas.noteWorkingPage(page)
        canvas.clearPdfSelection()
        if live != nil { cancel() }
        if let stale = handleDrag {
            handleDrag = nil
            endHandleDrag(stale, result: nil)
        }
        // Shape handles first (handle > rotate > body, §4), with the Select tool or a finger-tap edit.
        if canvas.editorTool == .select || shapeEditOpen,
           let grabbed = shapeHandle(page: page, x: x, y: y),
           let editable = editableOf(selection) {
            handleDrag = HandleDrag(
                stroke: editable.stroke, shape: editable.shape, handle: grabbed, index: editable.index, live: nil, lifted: false
            )
            gesture = Gesture(
                page: page, x: x, y: y, screenX: screenX, screenY: screenY,
                kind: "vertex", points: [Pt(x: x, y: y)], handle: nil, origin: nil, pivot: nil, startAngle: nil
            )
            chrome.state.shape?.active = grabbed.id
            return
        }
        var kind = "tap"
        var handle: String?
        var origin: Box?
        var pivot: Pt?
        var startAngle: Double?
        if let sel = selection, sel.pageIndex == page, let box = unionBox(boxes(of: sel)) {
            let zoom = Double(canvas.scrollView.zoomScale)
            if let grab = grab(sel, box: box, x: x, y: y, zoom: zoom) {
                if grab == "rotate" {
                    kind = "rotate"
                    origin = box
                    let c = Pt(x: (box.minX + box.maxX) / 2, y: (box.minY + box.maxY) / 2)
                    pivot = c
                    startAngle = atan2(y - c.y, x - c.x)
                } else {
                    kind = "resize"
                    handle = grab
                    origin = box
                }
            } else if hits(sel, box: box, x: x, y: y, zoom: zoom) {
                kind = "move"
                origin = box
            } else {
                kind = mode == .lasso ? "lasso" : "rect"
            }
        } else {
            kind = mode == .lasso ? "lasso" : "rect"
        }
        gesture = Gesture(
            page: page, x: x, y: y, screenX: screenX, screenY: screenY,
            kind: kind, points: [Pt(x: x, y: y)], handle: handle, origin: origin, pivot: pivot, startAngle: startAngle
        )
        if kind == "rect" || kind == "lasso" {
            showChrome(on: page)
            chrome.state.rubber = (kind, [Pt(x: x, y: y)])
            chrome.state.box = nil
        }
    }

    func pointerMove(page: Int, x: Double, y: Double, screenX: Double, screenY: Double) {
        guard var gesture else { return }
        if gesture.kind == "text" {
            canvas?.extendPdfSelection(page: page, x: x, y: y)
            return
        }
        let screen = hypot(screenX - gesture.screenX, screenY - gesture.screenY)
        gesture.travel = max(gesture.travel, screen)
        self.gesture?.travel = gesture.travel
        if gesture.kind == "vertex" {
            moveHandle(gesture, page: page, x: x, y: y, screen: screen)
            return
        }
        if gesture.kind == "move" || gesture.kind == "resize" || gesture.kind == "rotate" {
            guard let sel = selection, let origin = gesture.origin else { return }
            if live == nil {
                // A shape's body must travel past 6 pt before it moves, so a tap toggles Points/Box (§2).
                let slop = gesture.kind == "move" && editableOf(sel) != nil ? Self.shapeTapSlop : 3
                if screen < slop { return }
                lift(sel, box: origin)
            }
            guard var live else { return }
            if gesture.kind == "rotate", let pivot = gesture.pivot {
                let raw = atan2(y - pivot.y, x - pivot.x) - (gesture.startAngle ?? 0)
                live.rotation = (snapSelectionAngle(raw), pivot.x, pivot.y)
            } else if gesture.kind == "resize", let handle = gesture.handle {
                live.resize = resizeFrame(origin, handle, x, y)
            } else {
                let target = canvas?.document.pages.indices.contains(page) == true ? page : live.target
                if target != live.target {
                    moveSprite(to: target)
                    live.target = target
                }
                live.dx = x - gesture.x
                live.dy = y - gesture.y
            }
            self.live = live
            applySprite(live, origin: origin)
            noteMove()
            chrome.state.dx = live.dx
            chrome.state.dy = live.dy
            chrome.state.rotation = live.rotation.map { ($0.cx, $0.cy, $0.angle) }
            chrome.state.scale = live.resize
            bar.isHidden = true
            return
        }
        if gesture.kind == "rect" {
            gesture.points = [Pt(x: gesture.x, y: gesture.y), Pt(x: x, y: y)]
            self.gesture = gesture
            chrome.state.rubber = ("rect", gesture.points)
        } else if gesture.kind == "lasso" {
            let last = gesture.points.last
            if last == nil || hypot(last!.x - x, last!.y - y) > 1 {
                gesture.points.append(Pt(x: x, y: y))
            }
            self.gesture = gesture
            chrome.state.rubber = ("lasso", gesture.points)
        }
    }

    func pointerUp(cancel: Bool) {
        if gesture?.kind == "text" {
            gesture = nil
            canvas?.endPdfSelection(cancelled: cancel)
            return
        }
        if let drag = handleDrag, self.gesture?.kind == "vertex" {
            self.gesture = nil
            handleDrag = nil
            endHandleDrag(drag, result: cancel ? nil : drag.live)
            return
        }
        let gesture = self.gesture
        let live = self.live
        self.gesture = nil
        self.live = nil
        chrome.state.rubber = nil
        if let live, let gesture, let sel = selection, !cancel {
            commitLive(live, gesture: gesture, selection: sel)
            return
        }
        if live != nil {
            restoreAfterCancel()
            return
        }
        guard let gesture, !cancel else {
            refreshChrome()
            return
        }
        if gesture.kind == "move" {
            if let sel = selection {
                let picked = tapPick(page: gesture.page, x: gesture.x, y: gesture.y)
                if let picked, picked.layerIndex != sel.layerIndex || !sel.indexes.contains(picked.indexes[0]) {
                    setSelection(picked)
                    return
                }
                // SHP-12: a tap on the selected shape's body switches Points ↔ Box (no undo step).
                if editableOf(sel) != nil {
                    togglePointsMode()
                    return
                }
            }
            refreshChrome()
            return
        }
        if gesture.kind == "rect" || gesture.kind == "lasso" {
            finishRubber(gesture)
            return
        }
        if gesture.kind == "resize" || gesture.kind == "rotate" {
            refreshChrome()
            return
        }
        if gesture.kind == "tap" {
            let picked = tapPick(page: gesture.page, x: gesture.x, y: gesture.y)
            setSelection(picked)
        }
    }

    func cancel() {
        pointerUp(cancel: true)
        canvas?.lockPage(false)
    }

    // MARK: - Actions

    func copy() {
        guard let canvas, let selection else { return }
        board = copySelection(canvas.document, selection)
        boardUses = 0
        onBoardChange?(board)
        bar.setPasteEnabled(!board.isEmpty || ClipboardService.shared.hasExternalPasteContent)
    }

    func cut() {
        copy()
        delete()
    }

    func paste(elements: [Element]? = nil) {
        guard let canvas else { return }
        if let elements {
            board = elements
            boardUses = 0
            onBoardChange?(board)
        }
        guard !board.isEmpty else { return }
        canvas.setEditorTool(.select)
        let page = canvas.scrollView.pageNearestCenter
        guard canvas.document.pages.indices.contains(page) else { return }
        let layer = editingLayer(canvas.document.pages[page]).index
        boardUses += 1
        do {
            let edit = try pasteClipboard(canvas.document, pageIndex: page, board, boardUses, layerIndex: layer)
            canvas.coordinator.push([edit])
            let pasted = edit.inserted.map(\.model).compactMap { elementBox($0, measure: measureTextBox) }
            finishEdit(pages: [page], boxes: pasted)
            let indexes = edit.inserted.indices.map { edit.index + $0 }
            setSelection(Selection(pageIndex: page, layerIndex: edit.layerIndex, indexes: indexes))
        } catch {}
    }

    func duplicate() {
        guard let canvas, let selection else { return }
        do {
            guard let result = try duplicateSelection(canvas.document, selection) else { return }
            let before = unionBox(boxes(of: selection))
            canvas.coordinator.push([result.edit])
            let after = unionBox(boxes(of: result.selection))
            finishEdit(pages: [result.selection.pageIndex], boxes: [before, after].compactMap { $0 })
            setSelection(result.selection)
        } catch {}
    }

    func delete() {
        guard let canvas, let selection else { return }
        do {
            let page = selection.pageIndex
            let box = unionBox(boxes(of: selection))
            let edits = try deleteSelection(canvas.document, selection)
            canvas.coordinator.push(edits)
            self.selection = nil
            cachedBox = nil
            finishEdit(pages: [page], boxes: box.map { [$0] } ?? [])
            refreshChrome()
        } catch {}
    }

    func rotateBy90() {
        guard let canvas, let selection, let box = unionBox(boxes(of: selection)) else { return }
        let cx = (box.minX + box.maxX) / 2
        let cy = (box.minY + box.maxY) / 2
        do {
            let edits = try rotateSelection(canvas.document, selection, cx, cy, Double.pi / 2)
            guard !edits.isEmpty else { return }
            canvas.coordinator.push(edits)
            let after = unionBox(boxes(of: selection))
            finishEdit(pages: [selection.pageIndex], boxes: [box, after].compactMap { $0 })
            refreshChrome()
        } catch {}
    }

    /// SEL-05: resizing keeps each stroke's width instead of scaling it.
    var keepWidth = false

    /// SEL-08: new stroke width for the selected strokes, in one undo step.
    func restyleWidth(_ width: Double) {
        guard let canvas, let selection else { return }
        let box = unionBox(boxes(of: selection))
        do {
            let edits = try restyleSelection(canvas.document, selection, width: width)
            guard !edits.isEmpty else { return }
            canvas.coordinator.push(edits)
            // A wider stroke paints past its old box: repaint the box grown by the new width.
            let pad = width * 2
            let grown = box.map { [Box(minX: $0.minX - pad, minY: $0.minY - pad, maxX: $0.maxX + pad, maxY: $0.maxY + pad)] } ?? []
            finishEdit(pages: [selection.pageIndex], boxes: grown)
            refreshChrome()
        } catch {}
    }

    func recolour() {
        guard let canvas, let selection else { return }
        let box = unionBox(boxes(of: selection))
        do {
            let edits = try recolorSelection(canvas.document, selection, canvas.penColor)
            guard !edits.isEmpty else { return }
            canvas.coordinator.push(edits)
            finishEdit(pages: [selection.pageIndex], boxes: box.map { [$0] } ?? [])
            refreshChrome()
        } catch {}
    }

    #if DEBUG
    /// Palm then pencil, through the same decision the recogniser uses. The gate string is
    /// what a resting palm and a palm landing mid-drag do to the select state.
    func debugContacts(_ names: [String]) -> String {
        let notes = names.map { recognizer.debugApply($0) }
        let text = notes.joined(separator: ",")
        recognizer.debugFinish()
        selectGate = text
        return text
    }

    func recordGate(_ text: String) {
        selectGate = text
    }
    #endif

    func viewportChanged() {
        guard live == nil, selection != nil else { return }
        refreshChrome()
    }

    #if DEBUG
    /// Rectangle around a known stroke, then a page-point drag. Used by the UI-test replay.
    func replaySelectAndDrag(page: Int, from: CGPoint, to: CGPoint, drag: CGPoint, steps: Int) {
        guard let canvas else { return }
        let zoom = Double(max(canvas.scrollView.zoomScale, 0.0001))
        pointerDown(page: page, x: from.x, y: from.y, screenX: 0, screenY: 0)
        pointerMove(page: page, x: to.x, y: to.y, screenX: (to.x - from.x) * zoom, screenY: (to.y - from.y) * zoom)
        pointerUp(cancel: false)
        guard selection != nil, let box = selection.flatMap({ unionBox(boxes(of: $0)) }) else { return }
        let sx = (box.minX + box.maxX) / 2
        let sy = (box.minY + box.maxY) / 2
        pointerDown(page: page, x: sx, y: sy, screenX: 0, screenY: 0)
        let n = max(1, steps)
        for step in 1...n {
            let t = Double(step) / Double(n)
            let x = sx + drag.x * t
            let y = sy + drag.y * t
            pointerMove(page: page, x: x, y: y, screenX: drag.x * t * zoom, screenY: drag.y * t * zoom)
        }
        pointerUp(cancel: false)
    }

    func replayRectangle(page: Int, from: CGPoint, to: CGPoint) {
        guard let canvas else { return }
        let zoom = Double(max(canvas.scrollView.zoomScale, 0.0001))
        pointerDown(page: page, x: from.x, y: from.y, screenX: 0, screenY: 0)
        pointerMove(page: page, x: to.x, y: to.y, screenX: (to.x - from.x) * zoom, screenY: (to.y - from.y) * zoom)
        pointerUp(cancel: false)
    }

    /// Tap a single point on the page in Select mode (`SEL-03`).
    func replayTap(page: Int, at point: CGPoint) {
        pointerDown(page: page, x: point.x, y: point.y, screenX: 0, screenY: 0)
        pointerUp(cancel: false)
    }

    /// Freeform lasso selection through the real pointer pipeline (`SEL-02`).
    func replayLasso(page: Int, points: [CGPoint]) {
        guard let canvas, let first = points.first else { return }
        let zoom = Double(max(canvas.scrollView.zoomScale, 0.0001))
        mode = .lasso
        pointerDown(page: page, x: first.x, y: first.y, screenX: 0, screenY: 0)
        for point in points.dropFirst() {
            pointerMove(
                page: page,
                x: point.x,
                y: point.y,
                screenX: (point.x - first.x) * zoom,
                screenY: (point.y - first.y) * zoom
            )
        }
        pointerUp(cancel: false)
    }

    /// Select by rectangle, then drag a named resize handle (`nw`, `n`, `ne`, `e`, `se`, `s`, `sw`, `w`) (`SEL-05`).
    func replayResize(page: Int, from: CGPoint, to: CGPoint, handle id: String, toPoint: CGPoint, steps: Int = 6) {
        guard let canvas else { return }
        replayRectangle(page: page, from: from, to: to)
        guard let sel = selection, let box = unionBox(boxes(of: sel)) else { return }
        let zoom = Double(max(canvas.scrollView.zoomScale, 0.0001))
        guard let handle = selectionHandles(box, zoom: zoom).first(where: { $0.id == id }) else { return }
        pointerDown(page: page, x: handle.x, y: handle.y, screenX: 0, screenY: 0)
        let n = max(1, steps)
        for step in 1...n {
            let t = Double(step) / Double(n)
            let x = handle.x + (toPoint.x - handle.x) * t
            let y = handle.y + (toPoint.y - handle.y) * t
            pointerMove(page: page, x: x, y: y, screenX: (x - handle.x) * zoom, screenY: (y - handle.y) * zoom)
        }
        pointerUp(cancel: false)
    }

    /// Select by rectangle, then drag the rotation knob around the selection centre (`SEL-06`).
    func replayRotate(page: Int, from: CGPoint, to: CGPoint, angleRadians: Double, steps: Int = 6) {
        guard let canvas else { return }
        replayRectangle(page: page, from: from, to: to)
        guard let sel = selection, let box = unionBox(boxes(of: sel)) else { return }
        let zoom = Double(max(canvas.scrollView.zoomScale, 0.0001))
        let cx = (box.minX + box.maxX) / 2
        let cy = (box.minY + box.maxY) / 2
        let radius = (box.maxY - cy) + 34 / zoom
        let startX = cx
        let startY = cy + radius
        let startAngle = atan2(startY - cy, startX - cx)
        pointerDown(page: page, x: startX, y: startY, screenX: 0, screenY: 0)
        let n = max(1, steps)
        for step in 1...n {
            let t = Double(step) / Double(n)
            let theta = startAngle + angleRadians * t
            let x = cx + cos(theta) * radius
            let y = cy + sin(theta) * radius
            pointerMove(page: page, x: x, y: y, screenX: (x - startX) * zoom, screenY: (y - startY) * zoom)
        }
        pointerUp(cancel: false)
    }

    /// Time a lasso hit test over the active layer. The page is whatever the caller just filled.
    func timeLasso(page: Int, poly: [Pt]) {
        guard let canvas, canvas.document.pages.indices.contains(page) else { return }
        let elements = editingLayer(canvas.document.pages[page]).layer.elements
        let start = CACurrentMediaTime()
        _ = indexesInLasso(elements, poly, measure: measureTextBox)
        lassoMilliseconds = (CACurrentMediaTime() - start) * 1000
    }
    #endif

    // MARK: - Live sprite

    private func lift(_ sel: Selection, box: Box) {
        guard let canvas, let pageView = canvas.scrollView.pageViews[safe: sel.pageIndex] else { return }
        let elements = elements(of: sel)
        let pad = 12.0
        let region = expandBox(box, pad)
        canvas.rasterizer.cancelPage(sel.pageIndex)
        let area = max((region.maxX - region.minX) * (region.maxY - region.minY), 1)
        let scale = min(max(1, canvas.scrollView.tilePixelScale), (8_000_000 / area).squareRoot())
        let snapshot = PageSnapshot(
            width: pageView.page.width,
            height: pageView.page.height,
            background: pageView.page.background,
            revision: pageView.page.revision,
            layers: [elements]
        )
        let pixelsW = max(1, Int(ceil((region.maxX - region.minX) * scale)))
        let pixelsH = max(1, Int(ceil((region.maxY - region.minY) * scale)))
        if let bitmap = BitmapContext(width: pixelsW, height: pixelsH) {
            PageRenderer.render(
                snapshot: snapshot,
                region: CGRect(x: region.minX, y: region.minY, width: region.maxX - region.minX, height: region.maxY - region.minY),
                scale: scale,
                into: bitmap,
                cache: canvas.rasterizer.images,
                assets: canvas.rasterizer.assets,
                paintBackground: false
            )
            sprite.contents = bitmap.makeImage()
        }
        sprite.transform = CATransform3DIdentity
        sprite.anchorPoint = CGPoint(x: 0, y: 0)
        sprite.frame = CGRect(x: region.minX, y: region.minY, width: region.maxX - region.minX, height: region.maxY - region.minY)
        sprite.contentsScale = CGFloat(scale)
        pageView.layer.addSublayer(sprite)
        host = pageView
        let omitted = PageSnapshot(page: pageView.page, omitting: sel.layerIndex, indexes: Set(sel.indexes))
        let indexes = tileIndexes(pageView, intersecting: region)
        _ = canvas.renderTilesNow(pageIndex: sel.pageIndex, indexes: indexes, snapshot: omitted)
        passes += 1
        renderBaseline = canvas.counters.snapshot.tileRenders
        live = Live(region: region, target: sel.pageIndex, dx: 0, dy: 0, rotation: nil, resize: nil)
    }

    private func noteMove() {
        moveSamples += 1
        guard let canvas else { return }
        let now = canvas.counters.snapshot.tileRenders
        if now > renderBaseline {
            rendersDuringDrag += now - renderBaseline
            renderBaseline = now
        }
    }

    private func applySprite(_ live: Live, origin: Box) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.transform = CATransform3DIdentity
        let region = live.region
        if let rotation = live.rotation {
            placeAnchor(region: region, ax: rotation.cx, ay: rotation.cy)
            var t = CATransform3DIdentity
            let c = cos(rotation.angle)
            let s = sin(rotation.angle)
            t.m11 = c
            t.m12 = s
            t.m21 = -s
            t.m22 = c
            sprite.transform = t
        } else if let resize = live.resize {
            placeAnchor(region: region, ax: resize.ax, ay: resize.ay)
            sprite.transform = CATransform3DMakeScale(CGFloat(resize.sx), CGFloat(resize.sy), 1)
        } else {
            sprite.anchorPoint = CGPoint(x: 0, y: 0)
            sprite.frame = CGRect(
                x: region.minX + live.dx,
                y: region.minY + live.dy,
                width: region.maxX - region.minX,
                height: region.maxY - region.minY
            )
        }
        CATransaction.commit()
        _ = origin
    }

    private func placeAnchor(region: Box, ax: Double, ay: Double) {
        let w = max(region.maxX - region.minX, 0.001)
        let h = max(region.maxY - region.minY, 0.001)
        sprite.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        sprite.anchorPoint = CGPoint(x: (ax - region.minX) / w, y: (ay - region.minY) / h)
        sprite.position = CGPoint(x: ax, y: ay)
    }

    private func moveSprite(to page: Int) {
        guard let canvas, let pageView = canvas.scrollView.pageViews[safe: page] else { return }
        sprite.removeFromSuperlayer()
        pageView.layer.addSublayer(sprite)
        host = pageView
        showChrome(on: page)
    }

    private func commitLive(_ live: Live, gesture: Gesture, selection: Selection) {
        guard let canvas else { return }
        dropSprite()
        let model = canvas.document
        do {
            if gesture.kind == "rotate", let rotation = live.rotation, abs(rotation.angle) > 1e-3 {
                let edits = try rotateSelection(model, selection, rotation.cx, rotation.cy, rotation.angle)
                if !edits.isEmpty { canvas.coordinator.push(edits) }
            } else if gesture.kind == "resize", let resize = live.resize, abs(resize.sx - 1) > 1e-9 || abs(resize.sy - 1) > 1e-9 {
                let edits = try scaleSelection(
                    model, selection, resize.sx, resize.sy, resize.ax, resize.ay,
                    options: ScaleOptions(keepWidth: keepWidth)
                )
                if !edits.isEmpty { canvas.coordinator.push(edits) }
            } else if gesture.kind == "move", live.target != selection.pageIndex {
                let layer = editingLayer(model.pages[live.target]).index
                let moved = try moveSelectionToPage(model, selection, live.target, live.dx, live.dy, layerIndex: layer)
                if !moved.edits.isEmpty { canvas.coordinator.push(moved.edits) }
                self.selection = moved.selection
            } else if gesture.kind == "move", abs(live.dx) > 0.4 || abs(live.dy) > 0.4 {
                let edits = try moveSelection(model, selection, live.dx, live.dy)
                if !edits.isEmpty { canvas.coordinator.push(edits) }
            }
        } catch {}
        let pages = live.target == selection.pageIndex ? [selection.pageIndex] : [selection.pageIndex, live.target]
        let moved = Box(
            minX: live.region.minX + live.dx,
            minY: live.region.minY + live.dy,
            maxX: live.region.maxX + live.dx,
            maxY: live.region.maxY + live.dy
        )
        let boxes: [Box]
        if gesture.kind == "move" {
            boxes = [live.region, moved]
        } else {
            let span = max(live.region.maxX - live.region.minX, live.region.maxY - live.region.minY)
            boxes = [expandBox(live.region, span)]
        }
        finishEdit(pages: pages, boxes: boxes, countPass: true)
        refreshChrome()
    }

    private func restoreAfterCancel() {
        dropSprite()
        guard let canvas, let selection else { return }
        canvas.invalidatePageTiles(selection.pageIndex)
        canvas.markFrameDirty()
        canvas.sync(.settled)
        refreshChrome()
    }

    private func dropSprite() {
        sprite.removeFromSuperlayer()
        sprite.contents = nil
        sprite.transform = CATransform3DIdentity
        host = nil
    }

    private func finishEdit(pages: [Int], boxes: [Box] = [], countPass: Bool = false) {
        guard let canvas else { return }
        for page in Set(pages) where canvas.scrollView.pageViews.indices.contains(page) {
            let pageView = canvas.scrollView.pageViews[page]
            let revision = pageView.page.revision
            let indexes: [TileIndex]
            if boxes.isEmpty {
                indexes = Array(pageView.tiles.records.keys)
            } else {
                var hit = Set<TileIndex>()
                for box in boxes {
                    hit.formUnion(tileIndexes(pageView, intersecting: box))
                }
                indexes = Array(hit)
                let shown = pageView.tiles.records.values.compactMap(\.imageRevision).max() ?? revision
                if shown != revision {
                    pageView.tiles.stampRevision(revision, from: shown, except: hit)
                }
            }
            _ = canvas.renderTilesNow(pageIndex: page, indexes: indexes, snapshot: PageSnapshot(page: pageView.page))
        }
        if countPass { passes += 1 }
        canvas.cachedStrokeCounts = nil
        canvas.markFrameDirty()
        canvas.publishDebug()
    }

    // MARK: - Rubber and hits

    /// A drag picks from the editing layer, else from an old notebook's tape (`dragSelection`).
    /// A tap on a strip picks the strip, not what it hides underneath. A tap with no ink under it
    /// follows a PDF link.
    private func finishRubber(_ gesture: Gesture) {
        guard let canvas, let first = gesture.points.first, let last = gesture.points.last else { return }
        if gesture.travel < Self.shapeTapSlop,
           let picked = tapPick(page: gesture.page, x: gesture.x, y: gesture.y),
           picked.layerIndex == tapeLayerIndex(canvas.document.pages[gesture.page]) {
            setSelection(picked)
            return
        }
        let area: SelectionArea = gesture.kind == "lasso"
            ? .lasso(gesture.points)
            : .rect(Box(minX: min(first.x, last.x), minY: min(first.y, last.y), maxX: max(first.x, last.x), maxY: max(first.y, last.y)))
        let start = CACurrentMediaTime()
        let picked = dragSelection(
            canvas.document.pages[gesture.page], pageIndex: gesture.page, area: area,
            start: Pt(x: gesture.x, y: gesture.y), slop: pickSlop, measure: measureTextBox
        )
        if gesture.kind == "lasso" { lassoMilliseconds = (CACurrentMediaTime() - start) * 1000 }
        setSelection(picked)
        let seconds = press.map { CACurrentMediaTime() - $0.began } ?? 0
        let kind = SelectPress.kind(travel: gesture.travel, seconds: seconds)
        let hits = SelectPress.Hits(
            ink: picked != nil,
            link: canvas.hasPdfLink(page: gesture.page, x: gesture.x, y: gesture.y)
        )
        if canvas.editorTool == .select, SelectPress.action(kind, hits) == .openLink {
            canvas.followPdfLink(page: gesture.page, x: gesture.x, y: gesture.y)
        }
    }

    private var pickSlop: Double {
        8 / max(Double(canvas?.scrollView.zoomScale ?? 1), 0.15)
    }

    /// What a Select-tool tap picks, old tape strips included.
    private func tapPick(page: Int, x: Double, y: Double) -> Selection? {
        guard let canvas, canvas.document.pages.indices.contains(page) else { return nil }
        return tapSelection(
            canvas.document.pages[page], pageIndex: page, at: Pt(x: x, y: y), slop: pickSlop, measure: measureTextBox
        )
    }

    /// The editing layer only: a finger tap while drawing never grabs a tape strip (it peeks under it).
    private func inkPick(page: Int, x: Double, y: Double) -> Selection? {
        guard let canvas, canvas.document.pages.indices.contains(page) else { return nil }
        let (layer, layerIndex) = editingLayer(canvas.document.pages[page])
        let hit = tapTarget(layer.elements, x, y, measure: measureTextBox, slop: pickSlop)
        return hit < 0 ? nil : Selection(pageIndex: page, layerIndex: layerIndex, indexes: [hit])
    }

    private func setSelection(_ next: Selection?) {
        // A newly selected shape always starts in Points mode (SHP-12); a kept one keeps its mode.
        if next != selection { pointsMode = true }
        if next == nil, tempEdit {
            tempEdit = false
            recognizer.isEnabled = canvas?.editorTool == .select
        }
        if next != nil { canvas?.clearPdfSelection() }
        selection = next
        cachedBox = next.flatMap { unionBox(boxes(of: $0)) }
        if let page = next?.pageIndex { canvas?.noteWorkingPage(page) }
        refreshChrome()
        canvas?.publishDebug()
    }

    private func refreshChrome() {
        chrome.state.rubber = nil
        chrome.state.dx = 0
        chrome.state.dy = 0
        chrome.state.rotation = nil
        chrome.state.scale = nil
        chrome.state.shape = nil
        guard let canvas, let selection else {
            cachedBox = nil
            chrome.state.box = nil
            bar.isHidden = true
            chrome.removeFromSuperview()
            return
        }
        let box = unionBox(boxes(of: selection)) ?? cachedBox
        guard let box else {
            chrome.state.box = nil
            bar.isHidden = true
            chrome.removeFromSuperview()
            return
        }
        cachedBox = box
        showChrome(on: selection.pageIndex)
        chrome.state.zoom = canvas.scrollView.zoomScale
        chrome.state.box = box
        if let shape = activeShape(selection) {
            chrome.state.shape = SelectionChromeView.ShapeChrome(
                handles: shapeHandles(shape), active: handleDrag?.handle.id, live: nil, knob: !shapeEditOpen
            )
        }
        bar.setEditPoints(visible: editableOf(selection) != nil, active: pointsMode)
        placeBar(page: selection.pageIndex, box: box)
        bar.setPasteEnabled(!board.isEmpty || ClipboardService.shared.hasExternalPasteContent)
        // A finger-tap edit while drawing shows only the handles (the tool stays Pen).
        bar.isHidden = shapeEditOpen
    }

    private func showChrome(on page: Int) {
        guard let canvas, let pageView = canvas.scrollView.pageViews[safe: page] else { return }
        if chrome.superview !== pageView {
            chrome.removeFromSuperview()
            chrome.frame = pageView.bounds
            chrome.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            pageView.addSubview(chrome)
        }
        chrome.state.zoom = canvas.scrollView.zoomScale
    }

    private func placeBar(page: Int, box: Box) {
        guard let canvas, let pageView = canvas.scrollView.pageViews[safe: page] else { return }
        let size = bar.sizeThatFits(.zero)
        let anchor = pageView.convert(CGPoint(x: box.minX, y: box.minY), to: canvas.view)
        var frame = CGRect(x: anchor.x, y: anchor.y - size.height - 10, width: min(size.width, canvas.view.bounds.width - 16), height: size.height)
        frame.origin.x = min(max(8, frame.origin.x), canvas.view.bounds.width - frame.width - 8)
        var top = canvas.view.safeAreaInsets.top + EditorToolbar.barHeight + 4
        // Nor go under the Select options, which hang below the toolbar.
        let pill = canvas.toolbar.pill
        if !canvas.toolbar.isHidden, !pill.isHidden {
            top = max(top, canvas.toolbar.convert(pill.frame, to: canvas.view).maxY + 6)
        }
        if frame.origin.y < top {
            // Never cover the selection (SHP-12: its shape handles). Above would leave the visible
            // area, so sit below it, clear of the rotate handle.
            let bottom = pageView.convert(CGPoint(x: box.minX, y: box.maxY), to: canvas.view)
            let below = bottom.y + 52
            frame.origin.y = below + size.height <= canvas.view.bounds.height - canvas.view.safeAreaInsets.bottom - 4 ? below : top
        }
        bar.frame = frame
        canvas.view.bringSubviewToFront(bar)
    }

    private func boxes(of selection: Selection) -> [Box] {
        elements(of: selection).compactMap { elementBox($0, measure: measureTextBox) }
    }

    private func elements(of selection: Selection) -> [Element] {
        guard let canvas,
              let page = canvas.document.pages[safe: selection.pageIndex],
              let layer = page.layers[safe: selection.layerIndex] else { return [] }
        return Set(selection.indexes).sorted().compactMap { index in
            guard let element = layer.elements[safe: index], element.kind != "unknown" else { return nil }
            return element
        }
    }

    private func hits(_ sel: Selection, box: Box, x: Double, y: Double, zoom: Double) -> Bool {
        if boxContains(box, x, y) { return true }
        let radius = 22 / max(zoom, 0.15)
        return boxes(of: sel).contains { boxContains(expandBox($0, radius * 0.25), x, y) }
    }

    private func grab(_ sel: Selection, box: Box, x: Double, y: Double, zoom: Double) -> String? {
        let z = max(zoom, 0.15)
        let radius = 22 / z
        let inside = boxContains(box, x, y)
        let inner = min(radius, min(box.maxX - box.minX, box.maxY - box.minY) / 4)
        var best: String?
        var bestD = Double.infinity
        // Points mode shows the shape's own handles instead of the resize squares.
        let squares = activeShape(sel) == nil ? selectionHandles(box, zoom: z) : []
        for handle in squares {
            let d = hypot(handle.x - x, handle.y - y)
            let limit = inside ? inner : radius
            if d <= limit && d < bestD {
                best = handle.id
                bestD = d
            }
        }
        let knob = Pt(x: (box.minX + box.maxX) / 2, y: box.maxY + 34 / z)
        let d = hypot(knob.x - x, knob.y - y)
        if d <= radius && d < bestD { best = "rotate" }
        return best
    }

    private func resizeFrame(_ origin: Box, _ id: String, _ x: Double, _ y: Double) -> (sx: Double, sy: Double, ax: Double, ay: Double) {
        let w = max(origin.maxX - origin.minX, 1e-3)
        let h = max(origin.maxY - origin.minY, 1e-3)
        let left = id.contains("w")
        let right = id.contains("e")
        let up = id.contains("n")
        let down = id.contains("s")
        let ax = left ? origin.maxX : right ? origin.minX : (origin.minX + origin.maxX) / 2
        let ay = up ? origin.maxY : down ? origin.minY : (origin.minY + origin.maxY) / 2
        let fx = (left ? ax - x : x - ax) / w
        let fy = (up ? ay - y : y - ay) / h
        let floor = 4 / max(w, h)
        var sx = 1.0
        var sy = 1.0
        if (left || right) && (up || down) {
            sx = max(fx, fy, floor)
            sy = sx
        } else if left || right {
            sx = max(fx, 4 / w)
        } else {
            sy = max(fy, 4 / h)
        }
        return (sx, sy, ax, ay)
    }

    private func tileIndexes(_ pageView: PageView, intersecting box: Box) -> [TileIndex] {
        let rect = CGRect(x: box.minX, y: box.minY, width: box.maxX - box.minX, height: box.maxY - box.minY)
        return pageView.tiles.records.compactMap { index, record in
            record.scale > 0 && record.region.intersects(rect.insetBy(dx: -8, dy: -8)) ? index : nil
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// One finger or Pencil while the select tool is on.
/// A palm is ignored, so a resting hand does not fail the recogniser and a palm that
/// lands mid-drag does not cancel it. A finger stays `.possible` until it has moved,
/// so a two-finger scroll can still start. A second finger cancels. The pencil wins.
final class SelectionGestureRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    enum Contact {
        case pencil
        case finger
        case palm
        case rejected
    }

    weak var controller: SelectionController?
    var locate: ((CGPoint) -> (Int, Double, Double)?)?
    var onLock: ((Bool) -> Void)?
    var accepts: ((UITouch) -> Bool)?
    var rejects: ((UITouch) -> Bool)?
    /// The tracked contact, from touch down, whether or not it is armed yet (screen points).
    var onContactBegan: ((CGPoint) -> Void)?
    var onContactMoved: ((CGPoint) -> Void)?
    var onContactEnded: (() -> Void)?
    private var tracked: UITouch?
    private var trackedKind: Contact?
    private var armed = false
    private var beganPoint = CGPoint.zero
    private var beganAt: TimeInterval = 0

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        allowedTouchTypes = [
            NSNumber(value: UITouch.TouchType.pencil.rawValue),
            NSNumber(value: UITouch.TouchType.direct.rawValue),
            NSNumber(value: UITouch.TouchType.indirectPointer.rawValue),
        ]
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        other is UIPinchGestureRecognizer || other is UIPanGestureRecognizer
    }

    #if DEBUG
    /// The decision `touchesBegan` makes, without a real touch. Used by the palm UI test.
    func debugApply(_ name: String) -> String {
        let contact: Contact
        switch name {
        case "pencil": contact = .pencil
        case "palm": contact = .palm
        case "rejected": contact = .rejected
        default: contact = .finger
        }
        return ingest(contact, touch: nil, event: nil)
    }

    func debugFinish() {
        if state == .began || state == .changed {
            controller?.pointerUp(cancel: true)
            onLock?(false)
            state = .cancelled
        }
        tracked = nil
        trackedKind = nil
        armed = false
    }
    #endif

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            let decision = ingest(classify(touch), touch: touch, event: event)
            if decision == "failed" || decision == "cancelled" { return }
        }
    }

    /// A hold took the contact over: lock the page now, even for a finger that has not moved.
    func armForHold() -> Bool {
        guard tracked != nil else { return false }
        if !armed {
            armed = true
            state = .began
            onLock?(true)
        }
        return true
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        onContactMoved?(touch.location(in: view))
        if !armed {
            let point = touch.location(in: view)
            let moved = hypot(point.x - beganPoint.x, point.y - beganPoint.y)
            if moved < 8, touch.timestamp - beganAt < 0.15 { return }
            arm(touch)
        }
        guard state == .began || state == .changed else { return }
        state = .changed
        send(touch, down: false)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        if !armed { arm(touch) }
        send(touch, down: false)
        controller?.pointerUp(cancel: false)
        onContactEnded?()
        onLock?(false)
        tracked = nil
        trackedKind = nil
        armed = false
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard tracked != nil else { return }
        cancelTracking()
    }

    override func reset() {
        onContactEnded?()
        tracked = nil
        trackedKind = nil
        armed = false
        super.reset()
    }

    private func classify(_ touch: UITouch) -> Contact {
        if accepts?(touch) == false { return .rejected }
        let palmSized = touch.type == .direct && Double(touch.majorRadius) * 2 >= palmSize
        if palmSized || (touch.type == .direct && rejects?(touch) == true) { return .palm }
        return (touch.type == .pencil || touch.type == .indirectPointer) ? .pencil : .finger
    }

    private func ingest(_ contact: Contact, touch: UITouch?, event: UIEvent?) -> String {
        if contact == .palm || contact == .rejected {
            if let touch, let event { ignore(touch, for: event) }
            return "ignored"
        }
        let decision = decide(contact, tracked: trackedKind, armed: armed)
        switch decision {
        case "ignored":
            if let touch, let event { ignore(touch, for: event) }
        case "began":
            if let touch {
                track(touch, armNow: true)
            } else {
                trackedKind = .pencil
                armed = true
                state = .began
                onLock?(true)
            }
        case "possible":
            if let touch {
                track(touch, armNow: false)
            } else {
                trackedKind = .finger
            }
        case "takeover":
            controller?.pointerUp(cancel: true)
            if let touch {
                track(touch, armNow: true)
            } else {
                trackedKind = .pencil
                armed = true
                state = .began
            }
        case "failed":
            cancelTracking(forceFailed: true)
        case "cancelled":
            cancelTracking(forceFailed: false)
        default:
            break
        }
        return decision
    }

    private func decide(_ contact: Contact, tracked: Contact?, armed: Bool) -> String {
        switch contact {
        case .palm, .rejected:
            return "ignored"
        case .pencil:
            if tracked == .pencil { return "ignored" }
            if tracked == .finger { return "takeover" }
            return "began"
        case .finger:
            if tracked == .pencil { return "ignored" }
            if tracked == .finger { return armed ? "cancelled" : "failed" }
            return "possible"
        }
    }

    private func track(_ touch: UITouch, armNow: Bool) {
        tracked = touch
        trackedKind = (touch.type == .pencil || touch.type == .indirectPointer) ? .pencil : .finger
        beganPoint = touch.location(in: view)
        beganAt = touch.timestamp
        onContactBegan?(beganPoint)
        if armNow { arm(touch) }
    }

    private func arm(_ touch: UITouch) {
        guard !armed else { return }
        armed = true
        state = .began
        onLock?(true)
        send(touch, down: true)
    }

    private func cancelTracking(forceFailed: Bool = false) {
        let wasArmed = armed || state == .began || state == .changed
        onContactEnded?()
        controller?.pointerUp(cancel: true)
        if armed { onLock?(false) }
        tracked = nil
        trackedKind = nil
        armed = false
        if wasArmed && !forceFailed {
            state = .cancelled
        } else {
            state = .failed
        }
    }

    private func send(_ touch: UITouch, down: Bool) {
        // The down lands where the contact began (a finger arms only after it has moved a little),
        // so a grabbed shape handle follows the whole drag (SHP-13).
        let screen = down ? beganPoint : touch.location(in: view)
        controller?.modifiers = modifierFlags
        guard let located = locate?(screen) else { return }
        if down {
            controller?.pointerDown(page: located.0, x: located.1, y: located.2, screenX: screen.x, screenY: screen.y)
        } else {
            controller?.pointerMove(page: located.0, x: located.1, y: located.2, screenX: screen.x, screenY: screen.y)
        }
    }
}
