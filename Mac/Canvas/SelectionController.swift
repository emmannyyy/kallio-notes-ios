import AppKit
import KallioEditor
import QuartzCore
import XoppCore
import XoppRender

/// Rectangle and lasso select, then move, resize and rotate, plus cut/copy/paste and restyle.
/// The ink is rendered once into a sprite when a drag starts: the page's tiles are painted once
/// without it, the sprite follows the pointer, and the mouse-up records exactly one edit step.
///
/// It is the second input handler (after the eraser, before the pen): a press is only taken when
/// the Select tool is active and the press lands on a page, a selection handle or the desk while
/// a selection is up.
final class SelectionController: CanvasInputHandler {
    private struct Gesture {
        var page: Int
        var x: Double
        var y: Double
        var screenX: Double
        var screenY: Double
        /// `rect`, `lasso`, `move`, `resize` or `rotate`.
        var kind: String
        var points: [Pt]
        var handle: String?
        var origin: Box?
        var pivot: Pt?
        var startAngle: Double?
        /// How far the pointer has strayed from where it landed, in screen points.
        var travel: Double = 0
    }

    private struct Live {
        /// The lifted sprite's page box, padded by 12 pt.
        var region: Box
        /// The source page the elements still live on until the commit.
        var source: Int
        var target: Int
        var dx: Double
        var dy: Double
        var rotation: (angle: Double, cx: Double, cy: Double)?
        var resize: (sx: Double, sy: Double, ax: Double, ay: Double)?
        /// The source page's tiles that were painted without the lifted elements.
        var liftedIndexes: [TileIndex]
    }

    private(set) var selection: Selection?
    /// Lift and commit, the two frames the selection redraws the page.
    private(set) var passes = 0
    /// Tile renders started while the pointer was down: the drag itself must add none.
    private(set) var rendersDuringDrag = 0

    var hasLiveSprite: Bool { sprite.superlayer != nil }

    private weak var canvas: CanvasViewController?
    private let state: EditorState
    private let chrome: SelectionChromeView
    private let clipboard: MacClipboard
    private let sprite = CALayer()

    private var gesture: Gesture?
    private var live: Live?
    private var renderBaseline = 0
    /// How many times the same clipboard has been pasted, for the 12 pt stagger.
    private var boardUses = 0
    private var lastBoardChangeCount: Int?

    init(
        canvas: CanvasViewController,
        state: EditorState,
        chrome: SelectionChromeView,
        clipboard: MacClipboard = .shared
    ) {
        self.canvas = canvas
        self.state = state
        self.chrome = chrome
        self.clipboard = clipboard
        chrome.documentView = canvas.documentView
        sprite.actions = NoAnimation.actions
        sprite.contentsGravity = .resize
        sprite.zPosition = 100
        lastBoardChangeCount = clipboard.changeCount
    }

    // MARK: Events

    func mouseDown(_ event: NSEvent) -> Bool {
        guard state.tool == .select, let canvas, let notebook = canvas.notebook else { return false }
        let zoom = max(Double(canvas.scrollView.magnification), 0.15)
        // A handle or the rotate knob may hang over the page edge, so the selection is tested
        // first, without asking whether the press is on a page.
        if let selection, notebook.model.pages.indices.contains(selection.pageIndex),
           let box = unionBox(boxes(of: selection)) {
            let point = canvas.point(fromWindow: event.locationInWindow, onPage: selection.pageIndex)
            let (x, y) = (Double(point.x), Double(point.y))
            if let grab = grab(box, x: x, y: y, zoom: zoom) {
                if grab.kind == "rotate" {
                    let pivot = Pt(x: (box.minX + box.maxX) / 2, y: (box.minY + box.maxY) / 2)
                    beginGesture(
                        page: selection.pageIndex, x: x, y: y, screen: event.locationInWindow,
                        kind: "rotate", handle: nil, origin: box,
                        pivot: pivot, startAngle: atan2(y - pivot.y, x - pivot.x)
                    )
                } else {
                    beginGesture(
                        page: selection.pageIndex, x: x, y: y, screen: event.locationInWindow,
                        kind: "resize", handle: grab.handle, origin: box, pivot: nil, startAngle: nil
                    )
                }
                return true
            }
        }
        guard let hit = canvas.pagePoint(fromWindow: event.locationInWindow) else {
            // A press on the desk drops the selection; it is still the pen's press to ignore.
            if selection != nil { clear() }
            return false
        }
        let (x, y) = (Double(hit.point.x), Double(hit.point.y))
        if let selection, selection.pageIndex == hit.page,
           let box = unionBox(boxes(of: selection)), hits(selection, box: box, x: x, y: y) {
            beginGesture(
                page: hit.page, x: x, y: y, screen: event.locationInWindow,
                kind: "move", handle: nil, origin: box, pivot: nil, startAngle: nil
            )
            return true
        }
        beginGesture(
            page: hit.page, x: x, y: y, screen: event.locationInWindow,
            kind: state.selectLasso ? "lasso" : "rect", handle: nil, origin: nil, pivot: nil, startAngle: nil
        )
        return true
    }

    func mouseDragged(_ event: NSEvent) {
        guard state.tool == .select, let canvas, let gesture else { return }
        let screen = event.locationInWindow
        let target: Int
        let x: Double
        let y: Double
        if gesture.kind == "move" {
            if let hit = canvas.pagePoint(fromWindow: screen) {
                target = hit.page
                x = Double(hit.point.x)
                y = Double(hit.point.y)
            } else {
                // In an inter-page gap the sprite keeps following the pointer in the page it is over.
                target = live?.target ?? gesture.page
                let point = canvas.point(fromWindow: screen, onPage: target)
                x = Double(point.x)
                y = Double(point.y)
            }
        } else {
            target = gesture.page
            let point = canvas.point(fromWindow: screen, onPage: gesture.page)
            x = Double(point.x)
            y = Double(point.y)
        }
        update(page: target, x: x, y: y, screen: screen, optionHeld: event.modifierFlags.contains(.option))
    }

    func mouseUp(_ event: NSEvent) {
        end(cancel: false)
    }

    /// Escape, a scroll or zoom, the window losing key, a tool switch: the model is untouched.
    func cancel() {
        end(cancel: true)
    }

    // MARK: Gesture

    private func beginGesture(
        page: Int,
        x: Double,
        y: Double,
        screen: NSPoint,
        kind: String,
        handle: String?,
        origin: Box?,
        pivot: Pt?,
        startAngle: Double?
    ) {
        if live != nil { cancel() }
        gesture = Gesture(
            page: page, x: x, y: y, screenX: Double(screen.x), screenY: Double(screen.y),
            kind: kind, points: [Pt(x: x, y: y)], handle: handle, origin: origin,
            pivot: pivot, startAngle: startAngle
        )
        if kind == "rect" || kind == "lasso" {
            chrome.state.pageFrame = canvas?.pageFrame(page) ?? .zero
            chrome.state.zoom = canvas?.scrollView.magnification ?? 1
            chrome.state.rubber = (kind, [Pt(x: x, y: y)])
            chrome.state.box = nil
        }
    }

    private func update(page: Int, x: Double, y: Double, screen: NSPoint, optionHeld: Bool) {
        guard var gesture else { return }
        let travel = hypot(Double(screen.x) - gesture.screenX, Double(screen.y) - gesture.screenY)
        gesture.travel = max(gesture.travel, travel)
        self.gesture = gesture
        switch gesture.kind {
        case "move", "resize", "rotate":
            guard let selection, let origin = gesture.origin else { return }
            if live == nil {
                // A click stays a click: nothing is lifted or rendered until the pointer moves.
                guard gesture.travel >= 3 else { return }
                lift(selection, box: origin)
            }
            guard var live else { return }
            if gesture.kind == "rotate", let pivot = gesture.pivot {
                var angle = atan2(y - pivot.y, x - pivot.x) - (gesture.startAngle ?? 0)
                if !optionHeld { angle = snapSelectionAngle(angle) }
                live.rotation = (angle, pivot.x, pivot.y)
            } else if gesture.kind == "resize", let handle = gesture.handle {
                live.resize = resizeFrame(origin, handle, x, y)
            } else {
                if page != live.target {
                    live.target = page
                    chrome.state.pageFrame = canvas?.pageFrame(page) ?? .zero
                }
                live.dx = x - gesture.x
                live.dy = y - gesture.y
            }
            self.live = live
            applySprite(live)
            noteMove()
            chrome.state.dx = live.dx
            chrome.state.dy = live.dy
            chrome.state.rotation = live.rotation.map { ($0.cx, $0.cy, $0.angle) }
            chrome.state.scale = live.resize
        case "rect":
            gesture.points = [Pt(x: gesture.x, y: gesture.y), Pt(x: x, y: y)]
            self.gesture = gesture
            chrome.state.rubber = ("rect", gesture.points)
        case "lasso":
            if let last = gesture.points.last, hypot(last.x - x, last.y - y) > 1 {
                gesture.points.append(Pt(x: x, y: y))
            }
            self.gesture = gesture
            chrome.state.rubber = ("lasso", gesture.points)
        default:
            break
        }
    }

    private func end(cancel: Bool) {
        let gesture = self.gesture
        let live = self.live
        self.gesture = nil
        self.live = nil
        chrome.state.rubber = nil
        if cancel {
            if let live { restore(live) }
            refreshChrome()
            return
        }
        if let live, let gesture, let selection {
            commitLive(live, gesture: gesture, selection: selection)
            return
        }
        guard let gesture else {
            refreshChrome()
            return
        }
        if gesture.kind == "rect" || gesture.kind == "lasso" {
            finishRubber(gesture)
            return
        }
        if gesture.kind == "move", let selection,
           let picked = tapPick(page: gesture.page, x: gesture.x, y: gesture.y),
           picked.layerIndex != selection.layerIndex || !selection.indexes.contains(picked.indexes[0]) {
            setSelection(picked)
            return
        }
        refreshChrome()
    }

    // MARK: Selection

    func clear() {
        if live != nil || gesture != nil { cancel() }
        selection = nil
        chrome.state.rubber = nil
        chrome.state.box = nil
        refreshChrome()
    }

    func selectAll() {
        guard state.tool == .select, let canvas, let notebook = canvas.notebook else { return }
        let index = canvas.viewport.currentPage
        guard notebook.model.pages.indices.contains(index) else { return }
        let page = notebook.model.pages[index]
        page.load()
        guard page.damage == nil else { return }
        let (layer, layerIndex) = editingLayer(page)
        let indexes = layer.elements.indices.filter { layer.elements[$0].kind != "unknown" }
        guard !indexes.isEmpty else {
            clear()
            return
        }
        setSelection(Selection(pageIndex: index, layerIndex: layerIndex, indexes: indexes))
    }

    var canSelectAll: Bool {
        guard state.tool == .select, let canvas, let notebook = canvas.notebook else { return false }
        let index = canvas.viewport.currentPage
        guard notebook.model.pages.indices.contains(index) else { return false }
        let page = notebook.model.pages[index]
        page.load()
        guard page.damage == nil else { return false }
        return editingLayer(page).layer.elements.contains { $0.kind != "unknown" }
    }

    /// The selection is still on a page and its indexes still exist: history may have moved them.
    func syncAfterHistoryChange() {
        guard let selection, let notebook = canvas?.notebook else {
            refreshChrome()
            return
        }
        let model = notebook.model
        guard model.pages.indices.contains(selection.pageIndex),
              model.pages[selection.pageIndex].layers.indices.contains(selection.layerIndex) else {
            clear()
            return
        }
        let count = model.pages[selection.pageIndex].layers[selection.layerIndex].elements.count
        guard !selection.indexes.contains(where: { $0 < 0 || $0 >= count }) else {
            clear()
            return
        }
        refreshChrome()
    }

    func viewportChanged() {
        if gesture != nil || live != nil {
            cancel()
            return
        }
        guard let canvas else { return }
        chrome.state.zoom = canvas.scrollView.magnification
        if let selection { chrome.state.pageFrame = canvas.pageFrame(selection.pageIndex) }
        // Scrolling does not change pageFrame or zoom, so it must ask for a redraw itself.
        chrome.needsDisplay = true
    }

    func documentChanged() {
        cancel()
        selection = nil
        boardUses = 0
        lastBoardChangeCount = clipboard.changeCount
        chrome.state = SelectionChromeView.State()
    }

    // MARK: Clipboard

    func copy() {
        guard let notebook = canvas?.notebook, let selection else { return }
        let elements = copySelection(notebook.model, selection)
        guard !elements.isEmpty else { return }
        clipboard.store(elements)
        lastBoardChangeCount = clipboard.changeCount
    }

    func cut() {
        guard canEditCurrentSelection else { return }
        copy()
        delete()
    }

    func delete() {
        guard let canvas, let notebook = canvas.notebook, let selection,
              writablePage(selection.pageIndex) != nil else { return }
        let page = notebook.model.pages[selection.pageIndex]
        let before = page.revision
        let box = unionBox(boxes(of: selection))
        guard let edits = try? deleteSelection(notebook.model, selection), !edits.isEmpty else { return }
        canvas.repaint(page: selection.pageIndex, boxes: box.map { [$0] } ?? [], fromRevision: before)
        canvas.ink?.push(edits)
        self.selection = nil
        refreshChrome()
    }

    func paste() {
        guard let canvas, !canvas.isReadOnly else { return }
        let elements: [Element]
        if !clipboard.pasteboardChanged && !clipboard.elements.isEmpty {
            elements = clipboard.elements
        } else if let parsed = clipboard.pasteboardElements() {
            elements = parsed
        } else if let image = clipboard.externalImageData() {
            pasteImage(image)
            return
        } else if let text = clipboard.externalText() {
            pasteText(text)
            return
        } else {
            return
        }
        pasteElements(elements)
    }

    func duplicate() {
        guard let canvas, let notebook = canvas.notebook, let selection,
              writablePage(selection.pageIndex) != nil else { return }
        let model = notebook.model
        let before = model.pages[selection.pageIndex].revision
        let beforeBox = unionBox(boxes(of: selection))
        guard let result = try? duplicateSelection(model, selection) else { return }
        let afterBox = unionBox(boxes(of: result.selection))
        var boxes: [Box] = []
        if let beforeBox { boxes.append(beforeBox) }
        if let afterBox { boxes.append(afterBox) }
        canvas.repaint(page: result.selection.pageIndex, boxes: boxes, fromRevision: before)
        canvas.ink?.push([result.edit])
        setSelection(result.selection)
    }

    func nudge(dx: Double, dy: Double) {
        guard let canvas, let notebook = canvas.notebook, let selection,
              writablePage(selection.pageIndex) != nil else { return }
        let model = notebook.model
        let before = model.pages[selection.pageIndex].revision
        let beforeBox = unionBox(boxes(of: selection))
        guard let edits = try? moveSelection(model, selection, dx, dy), !edits.isEmpty else { return }
        let afterBox = unionBox(boxes(of: selection))
        var boxes: [Box] = []
        if let beforeBox { boxes.append(beforeBox) }
        if let afterBox { boxes.append(afterBox) }
        canvas.repaint(page: selection.pageIndex, boxes: boxes, fromRevision: before)
        canvas.ink?.push(edits)
        refreshChrome()
    }

    func recolor(_ color: Rgba) {
        guard let canvas, let notebook = canvas.notebook, let selection,
              writablePage(selection.pageIndex) != nil else { return }
        let model = notebook.model
        let before = model.pages[selection.pageIndex].revision
        let box = unionBox(boxes(of: selection))
        guard let edits = try? recolorSelection(model, selection, color), !edits.isEmpty else { return }
        canvas.repaint(page: selection.pageIndex, boxes: box.map { [$0] } ?? [], fromRevision: before)
        canvas.ink?.push(edits)
        refreshChrome()
    }

    func restyleWidth(_ width: Double) {
        guard width > 0, let canvas, let notebook = canvas.notebook, let selection,
              writablePage(selection.pageIndex) != nil else { return }
        let model = notebook.model
        let before = model.pages[selection.pageIndex].revision
        let box = unionBox(boxes(of: selection))
        guard let edits = try? restyleSelection(model, selection, width: width), !edits.isEmpty else { return }
        // A wider stroke paints past its old box: repaint the box grown by the new width.
        let pad = width * 2
        let grown = box.map {
            [Box(minX: $0.minX - pad, minY: $0.minY - pad, maxX: $0.maxX + pad, maxY: $0.maxY + pad)]
        } ?? []
        canvas.repaint(page: selection.pageIndex, boxes: grown, fromRevision: before)
        canvas.ink?.push(edits)
        refreshChrome()
    }

    // MARK: Paste helpers

    private func pasteElements(_ elements: [Element]) {
        guard let canvas, let notebook = canvas.notebook else { return }
        let pageIndex = canvas.viewport.currentPage
        guard writablePage(pageIndex) != nil, notebook.model.pages.indices.contains(pageIndex) else { return }
        if lastBoardChangeCount != clipboard.changeCount {
            boardUses = 0
            lastBoardChangeCount = clipboard.changeCount
        }
        boardUses += 1
        let page = notebook.model.pages[pageIndex]
        let before = page.revision
        let layer = editingLayer(page).index
        guard let edit = try? pasteClipboard(
            notebook.model, pageIndex: pageIndex, elements, boardUses, layerIndex: layer
        ) else { return }
        let boxes = edit.inserted.map(\.model).compactMap { elementBox($0, measure: measureTextBox) }
        canvas.repaint(page: pageIndex, boxes: boxes, fromRevision: before)
        canvas.ink?.push([edit])
        state.tool = .select
        setSelection(Selection(
            pageIndex: pageIndex, layerIndex: edit.layerIndex,
            indexes: edit.inserted.indices.map { edit.index + $0 }
        ))
    }

    private func pasteImage(_ image: (data: Data, width: Int, height: Int)) {
        _ = insertImage(data: image.data, width: image.width, height: image.height)
    }

    /// IMG-01: an already decoded picture, centred on the visible part of `pageIndex` (the current
    /// page by default). Refuses a read-only notebook and a missing or damaged page, and sizes the
    /// frame the way a paste does: up to 80 % of the page, or of the view on a whiteboard.
    @discardableResult
    func insertImage(data: Data, width: Int, height: Int, pageIndex: Int? = nil) -> Bool {
        guard let canvas, !canvas.isReadOnly else { return false }
        guard width > 0, height > 0,
              isDecodableImageSize(width: Double(width), height: Double(height)) else { return false }
        let capped = cappedImagePixels(width: width, height: height, maxEdge: 2400)
        let target = pageIndex ?? canvas.viewport.currentPage
        guard let page = writablePage(target) else { return false }
        let centre = visibleCentre(target, page: page)
        let pixelsW = Double(capped.width)
        let pixelsH = Double(capped.height)
        // A whiteboard page is huge: size the image to the view instead.
        let visible = canvas.visibleRect
        let maxW = canvas.viewport.isWhiteboard
            ? min(page.width * 0.8, Double(visible.width) * 0.65)
            : page.width * 0.8
        let maxH = canvas.viewport.isWhiteboard
            ? min(page.height * 0.8, Double(visible.height) * 0.65)
            : page.height * 0.8
        let scale = min(1, max(1, maxW) / pixelsW, max(1, maxH) / pixelsH)
        let frameWidth = pixelsW * scale
        let frameHeight = pixelsH * scale
        let element = Element.image(ImageBox(
            kind: .image,
            matrix: nil,
            legacy: LegacyFrame(
                left: Double(centre.x) - frameWidth / 2,
                top: Double(centre.y) - frameHeight / 2,
                right: Double(centre.x) + frameWidth / 2,
                bottom: Double(centre.y) + frameHeight / 2,
                naturalWidth: pixelsW,
                naturalHeight: pixelsH
            ),
            payload: PayloadRef(XmlText(data.base64EncodedString()))
        ))
        return insertPasted([element], pageIndex: target)
    }

    private func pasteText(_ text: String) {
        guard let canvas, let notebook = canvas.notebook else { return }
        let pageIndex = canvas.viewport.currentPage
        guard writablePage(pageIndex) != nil else { return }
        let page = notebook.model.pages[pageIndex]
        let centre = visibleCentre(pageIndex, page: page)
        guard let element = placedText(
            x: Double(centre.x), y: Double(centre.y), text: text,
            font: "Sans", size: 12, color: black
        ) else { return }
        insertPasted([element], pageIndex: pageIndex)
    }

    @discardableResult
    private func insertPasted(_ elements: [Element], pageIndex: Int) -> Bool {
        guard let canvas, let notebook = canvas.notebook,
              let page = writablePage(pageIndex) else { return false }
        let before = page.revision
        let layer = editingLayer(page).index
        guard let edit = try? insertElements(
            notebook.model, pageIndex: pageIndex, elements: elements, preferredLayer: layer
        ) else { return false }
        let boxes = edit.inserted.map(\.model).compactMap { elementBox($0, measure: measureTextBox) }
        canvas.repaint(page: pageIndex, boxes: boxes, fromRevision: before)
        canvas.ink?.push([edit])
        state.tool = .select
        setSelection(Selection(
            pageIndex: pageIndex, layerIndex: edit.layerIndex,
            indexes: edit.inserted.indices.map { edit.index + $0 }
        ))
        return true
    }

    /// The visible part of a page, in page points, and its centre clamped inside the page.
    private func visibleCentre(_ index: Int, page: Page) -> CGPoint {
        guard let canvas else { return CGPoint(x: page.width / 2, y: page.height / 2) }
        let frame = canvas.pageFrame(index)
        // `visibleRect` is already in zoom-1 document points: do not divide by the magnification.
        let visible = canvas.visibleRect.offsetBy(dx: -frame.minX, dy: -frame.minY)
        let bounded = CGRect(x: 0, y: 0, width: page.width, height: page.height)
        let shown = visible.intersection(bounded)
        if shown.isNull || shown.isEmpty {
            return CGPoint(x: page.width / 2, y: page.height / 2)
        }
        return CGPoint(x: shown.midX, y: shown.midY)
    }

    var canEditCurrentSelection: Bool {
        selection.map { writablePage($0.pageIndex) != nil } ?? false
    }

    var canPasteToCurrentPage: Bool {
        canvas.map { writablePage($0.viewport.currentPage) != nil } ?? false
    }

    private func writablePage(_ index: Int) -> Page? {
        guard let canvas, !canvas.isReadOnly, let notebook = canvas.notebook,
              notebook.model.pages.indices.contains(index) else { return nil }
        let page = notebook.model.pages[index]
        page.load()
        guard page.damage == nil else { return nil }
        return page
    }

    // MARK: Lift, drag, commit

    private func lift(_ selection: Selection, box: Box) {
        guard writablePage(selection.pageIndex) != nil,
              let canvas, let notebook = canvas.notebook,
              notebook.model.pages.indices.contains(selection.pageIndex) else { return }
        let page = notebook.model.pages[selection.pageIndex]
        let elements = elements(of: selection)
        guard !elements.isEmpty else { return }
        let region = expandBox(box, 12)
        canvas.rasterizer.cancelPage(selection.pageIndex)
        let area = max((region.maxX - region.minX) * (region.maxY - region.minY), 1)
        let scale = min(max(1, canvas.tilePixelScale), (8_000_000 / area).squareRoot())
        let snapshot = PageSnapshot(
            width: page.width, height: page.height, background: page.background,
            revision: page.revision, layers: [elements]
        )
        let pixelsW = max(1, Int(ceil((region.maxX - region.minX) * scale)))
        let pixelsH = max(1, Int(ceil((region.maxY - region.minY) * scale)))
        if let bitmap = BitmapContext(width: pixelsW, height: pixelsH) {
            PageRenderer.render(
                snapshot: snapshot,
                region: CGRect(
                    x: region.minX, y: region.minY,
                    width: region.maxX - region.minX, height: region.maxY - region.minY
                ),
                scale: scale,
                into: bitmap,
                cache: canvas.rasterizer.images,
                assets: canvas.rasterizer.assets,
                paintBackground: false
            )
            sprite.contents = bitmap.makeImage()
        }
        let pageFrame = canvas.pageFrame(selection.pageIndex)
        let documentRegion = CGRect(
            x: pageFrame.minX + region.minX,
            y: pageFrame.minY + region.minY,
            width: region.maxX - region.minX,
            height: region.maxY - region.minY
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.anchorPoint = CGPoint(x: 0, y: 0)
        sprite.transform = CATransform3DIdentity
        sprite.frame = documentRegion
        sprite.contentsScale = CGFloat(scale)
        canvas.documentView.layer?.addSublayer(sprite)
        CATransaction.commit()
        let omitted = PageSnapshot(page: page, omitting: selection.layerIndex, indexes: Set(selection.indexes))
        let indexes = canvas.tileIndexes(page: selection.pageIndex, intersecting: region)
        _ = canvas.renderTilesNow(page: selection.pageIndex, indexes: indexes, snapshot: omitted)
        // The canvas must not plan or evict tiles under the lifted sprite.
        canvas.penDown = true
        passes += 1
        renderBaseline = canvas.counters.snapshot.tileRenders
        live = Live(
            region: region, source: selection.pageIndex, target: selection.pageIndex,
            dx: 0, dy: 0, rotation: nil, resize: nil, liftedIndexes: indexes
        )
        chrome.state.pageFrame = pageFrame
        chrome.state.zoom = canvas.scrollView.magnification
    }

    private func applySprite(_ live: Live) {
        guard let canvas else { return }
        let pageFrame = canvas.pageFrame(live.target)
        let documentRegion = CGRect(
            x: pageFrame.minX + live.region.minX,
            y: pageFrame.minY + live.region.minY,
            width: live.region.maxX - live.region.minX,
            height: live.region.maxY - live.region.minY
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.transform = CATransform3DIdentity
        if let rotation = live.rotation {
            placeAnchor(region: live.region, documentRegion: documentRegion, ax: rotation.cx, ay: rotation.cy)
            var transform = CATransform3DIdentity
            let c = cos(rotation.angle)
            let s = sin(rotation.angle)
            transform.m11 = c
            transform.m12 = s
            transform.m21 = -s
            transform.m22 = c
            sprite.transform = transform
        } else if let resize = live.resize {
            placeAnchor(region: live.region, documentRegion: documentRegion, ax: resize.ax, ay: resize.ay)
            sprite.transform = CATransform3DMakeScale(CGFloat(resize.sx), CGFloat(resize.sy), 1)
        } else {
            sprite.anchorPoint = CGPoint(x: 0, y: 0)
            sprite.frame = documentRegion.offsetBy(dx: CGFloat(live.dx), dy: CGFloat(live.dy))
        }
        CATransaction.commit()
    }

    private func placeAnchor(region: Box, documentRegion: CGRect, ax: Double, ay: Double) {
        let width = max(region.maxX - region.minX, 0.001)
        let height = max(region.maxY - region.minY, 0.001)
        sprite.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        sprite.anchorPoint = CGPoint(x: (ax - region.minX) / width, y: (ay - region.minY) / height)
        sprite.position = CGPoint(
            x: documentRegion.minX + (ax - region.minX),
            y: documentRegion.minY + (ay - region.minY)
        )
    }

    private func noteMove() {
        guard let canvas else { return }
        let now = canvas.counters.snapshot.tileRenders
        if now > renderBaseline {
            rendersDuringDrag += now - renderBaseline
            renderBaseline = now
        }
    }

    private func commitLive(_ live: Live, gesture: Gesture, selection: Selection) {
        guard let canvas, let notebook = canvas.notebook else { return }
        let model = notebook.model
        dropSprite()
        let source = selection.pageIndex
        let target = live.target
        guard writablePage(source) != nil, (target == source || writablePage(target) != nil) else {
            restore(live)
            refreshChrome()
            return
        }
        let sourceRevision = model.pages.indices.contains(source) ? model.pages[source].revision : 0
        let targetRevision = model.pages.indices.contains(target) ? model.pages[target].revision : 0
        var edits: [Edit] = []
        var next = selection
        var noop = false
        switch gesture.kind {
        case "rotate":
            if let rotation = live.rotation, abs(rotation.angle) > 1e-3 {
                edits = (try? rotateSelection(
                    model, selection, rotation.cx, rotation.cy, rotation.angle
                )) ?? []
            } else {
                noop = true
            }
        case "resize":
            if let resize = live.resize, abs(resize.sx - 1) > 1e-9 || abs(resize.sy - 1) > 1e-9 {
                edits = (try? scaleSelection(
                    model, selection, resize.sx, resize.sy, resize.ax, resize.ay,
                    options: ScaleOptions(keepWidth: state.selectKeepWidth)
                )) ?? []
            } else {
                noop = true
            }
        default:
            if target != source, model.pages.indices.contains(target) {
                if let moved = try? moveSelectionToPage(
                    model, selection, target, live.dx, live.dy,
                    layerIndex: editingLayer(model.pages[target]).index
                ) {
                    edits = moved.edits
                    if let movedSelection = moved.selection { next = movedSelection }
                }
            } else if abs(live.dx) > 0.4 || abs(live.dy) > 0.4 {
                edits = (try? moveSelection(model, selection, live.dx, live.dy)) ?? []
            } else {
                noop = true
            }
        }
        guard !noop, !edits.isEmpty else {
            restore(live)
            refreshChrome()
            return
        }
        let movedBox = Box(
            minX: live.region.minX + live.dx, minY: live.region.minY + live.dy,
            maxX: live.region.maxX + live.dx, maxY: live.region.maxY + live.dy
        )
        if gesture.kind == "move" {
            if target != source, model.pages.indices.contains(target) {
                canvas.repaint(page: source, boxes: [live.region], fromRevision: sourceRevision)
                canvas.repaint(page: target, boxes: [movedBox], fromRevision: targetRevision)
            } else {
                canvas.repaint(page: source, boxes: [live.region, movedBox], fromRevision: sourceRevision)
            }
        } else {
            let afterBox = unionBox(boxes(of: next))
            let dirty = afterBox.map { [live.region, $0] } ?? []
            canvas.repaint(page: source, boxes: dirty, fromRevision: sourceRevision)
        }
        canvas.ink?.push(edits)
        self.selection = next
        passes += 1
        canvas.penDown = false
        refreshChrome()
    }

    /// Drop the sprite and paint the tiles it was hiding again. The model is untouched.
    private func restore(_ live: Live) {
        dropSprite()
        guard let canvas, let notebook = canvas.notebook,
              notebook.model.pages.indices.contains(live.source) else {
            canvas?.penDown = false
            return
        }
        let page = notebook.model.pages[live.source]
        _ = canvas.renderTilesNow(
            page: live.source, indexes: live.liftedIndexes, snapshot: PageSnapshot(page: page)
        )
        canvas.penDown = false
    }

    private func dropSprite() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.removeFromSuperlayer()
        sprite.contents = nil
        sprite.transform = CATransform3DIdentity
        sprite.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        sprite.frame = .zero
        CATransaction.commit()
    }

    // MARK: Rubber and hits

    private func finishRubber(_ gesture: Gesture) {
        guard let notebook = canvas?.notebook, notebook.model.pages.indices.contains(gesture.page) else {
            return
        }
        // A click with no travel picks the element under it, the way a Select tap does.
        if gesture.travel < 3, let picked = tapPick(page: gesture.page, x: gesture.x, y: gesture.y) {
            setSelection(picked)
            return
        }
        guard let first = gesture.points.first, let last = gesture.points.last else { return }
        let area: SelectionArea = gesture.kind == "lasso"
            ? .lasso(gesture.points)
            : .rect(Box(
                minX: min(first.x, last.x), minY: min(first.y, last.y),
                maxX: max(first.x, last.x), maxY: max(first.y, last.y)
            ))
        let picked = dragSelection(
            notebook.model.pages[gesture.page], pageIndex: gesture.page, area: area,
            start: Pt(x: gesture.x, y: gesture.y), slop: pickSlop, measure: measureTextBox
        )
        setSelection(picked)
    }

    /// `rot` for the knob, a handle id for a resize, nil when the point is not on a control.
    private func grab(_ box: Box, x: Double, y: Double, zoom: Double) -> (kind: String, handle: String?)? {
        let knobX = (box.minX + box.maxX) / 2
        let knobY = box.maxY + 34 / zoom
        if hypot(x - knobX, y - knobY) <= 12 / zoom { return ("rotate", nil) }
        // Inside the box the handles get the same touch target as the shape, but never more than
        // a quarter of the box, so small selections still pick the body between them.
        let inside = boxContains(box, x, y)
        let radius = inside
            ? min(12 / zoom, min(box.maxX - box.minX, box.maxY - box.minY) / 4)
            : 12 / zoom
        for handle in selectionHandles(box, zoom: zoom) where hypot(x - handle.x, y - handle.y) <= radius {
            return ("resize", handle.id)
        }
        return nil
    }

    private func hits(_ selection: Selection, box: Box, x: Double, y: Double) -> Bool {
        if boxContains(box, x, y) { return true }
        return elements(of: selection).contains { element in
            guard let elementBox = elementBox(element, measure: measureTextBox) else { return false }
            return boxContains(expandBox(elementBox, 6), x, y)
        }
    }

    private var pickSlop: Double {
        8 / max(Double(canvas?.scrollView.magnification ?? 1), 0.15)
    }

    private func tapPick(page: Int, x: Double, y: Double) -> Selection? {
        guard let notebook = canvas?.notebook, notebook.model.pages.indices.contains(page) else { return nil }
        return tapSelection(
            notebook.model.pages[page], pageIndex: page, at: Pt(x: x, y: y),
            slop: pickSlop, measure: measureTextBox
        )
    }

    private func setSelection(_ next: Selection?) {
        selection = next
        refreshChrome()
    }

    private func refreshChrome() {
        chrome.state.rubber = nil
        chrome.state.dx = 0
        chrome.state.dy = 0
        chrome.state.rotation = nil
        chrome.state.scale = nil
        guard let canvas else {
            chrome.state.box = nil
            chrome.needsDisplay = true
            return
        }
        chrome.state.zoom = canvas.scrollView.magnification
        guard let selection, let box = unionBox(boxes(of: selection)) else {
            chrome.state.box = nil
            chrome.needsDisplay = true
            return
        }
        chrome.state.pageFrame = canvas.pageFrame(selection.pageIndex)
        chrome.state.box = box
        chrome.needsDisplay = true
    }

    private func elements(of selection: Selection) -> [Element] {
        guard let model = canvas?.notebook?.model, model.pages.indices.contains(selection.pageIndex) else {
            return []
        }
        let page = model.pages[selection.pageIndex]
        guard page.layers.indices.contains(selection.layerIndex) else { return [] }
        let elements = page.layers[selection.layerIndex].elements
        return selection.indexes.compactMap { elements.indices.contains($0) ? elements[$0] : nil }
    }

    private func boxes(of selection: Selection) -> [Box] {
        elements(of: selection).compactMap { elementBox($0, measure: measureTextBox) }
    }

    // MARK: Resize maths

    /// Scales for a dragged handle, anchored on the opposite corner or edge. Corner handles keep
    /// the aspect ratio; edge handles only change one axis. Never below a 4 pt side.
    private func resizeFrame(
        _ box: Box, _ handle: String, _ x: Double, _ y: Double
    ) -> (sx: Double, sy: Double, ax: Double, ay: Double) {
        let width = max(box.maxX - box.minX, 0.001)
        let height = max(box.maxY - box.minY, 0.001)
        var sx = 1.0
        var sy = 1.0
        var ax = box.minX
        var ay = box.minY
        switch handle {
        case "se":
            sx = (x - box.minX) / width
            sy = (y - box.minY) / height
        case "nw":
            ax = box.maxX
            ay = box.maxY
            sx = (ax - x) / width
            sy = (ay - y) / height
        case "ne":
            ax = box.minX
            ay = box.maxY
            sx = (x - ax) / width
            sy = (ay - y) / height
        case "sw":
            ax = box.maxX
            ay = box.minY
            sx = (ax - x) / width
            sy = (y - ay) / height
        case "e":
            sx = (x - box.minX) / width
        case "w":
            ax = box.maxX
            sx = (ax - x) / width
        case "s":
            sy = (y - box.minY) / height
        case "n":
            ay = box.maxY
            sy = (ay - y) / height
        default:
            break
        }
        let corner = handle.count == 2
        if corner {
            // The axis that moved further decides, so a corner drag never shears the selection.
            var uniform = abs(sx - 1) >= abs(sy - 1) ? sx : sy
            uniform = max(uniform, max(4 / width, 4 / height))
            sx = uniform
            sy = uniform
        } else if handle == "e" || handle == "w" {
            sx = max(sx, 4 / width)
            sy = 1
        } else {
            sy = max(sy, 4 / height)
            sx = 1
        }
        return (sx, sy, ax, ay)
    }

    // MARK: Test entries (page points, no NSEvent)

    func feedDrag(page: Int, from: CGPoint, to: CGPoint, lasso: Bool) {
        guard let canvas, let notebook = canvas.notebook,
              notebook.model.pages.indices.contains(page) else { return }
        canvas.viewport.currentPage = page
        let x0 = Double(from.x)
        let y0 = Double(from.y)
        let x1 = Double(to.x)
        let y1 = Double(to.y)
        let area: SelectionArea
        if lasso {
            // A closed four-corner loop: `pointInPolygon` needs at least three non-collinear points.
            let points = [
                Pt(x: x0, y: y0), Pt(x: x1, y: y0), Pt(x: x1, y: y1), Pt(x: x0, y: y1), Pt(x: x0, y: y0),
            ]
            area = .lasso(points)
        } else {
            area = .rect(Box(minX: min(x0, x1), minY: min(y0, y1), maxX: max(x0, x1), maxY: max(y0, y1)))
        }
        let picked = dragSelection(
            notebook.model.pages[page], pageIndex: page, area: area,
            start: Pt(x: x0, y: y0), slop: pickSlop, measure: measureTextBox
        )
        chrome.state.rubber = nil
        setSelection(picked)
    }

    func feedMove(page: Int, from: CGPoint, to: CGPoint, targetPage: Int? = nil) {
        guard let canvas, let selection, let box = unionBox(boxes(of: selection)) else { return }
        let zoom = max(Double(canvas.scrollView.magnification), 0.15)
        beginGesture(
            page: page, x: Double(from.x), y: Double(from.y), screen: .zero,
            kind: "move", handle: nil, origin: box, pivot: nil, startAngle: nil
        )
        let target = targetPage ?? page
        let steps = 6
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            let x = Double(from.x) + (Double(to.x) - Double(from.x)) * t
            let y = Double(from.y) + (Double(to.y) - Double(from.y)) * t
            update(
                page: target, x: x, y: y,
                screen: CGPoint(x: (x - Double(from.x)) * zoom, y: (y - Double(from.y)) * zoom),
                optionHeld: false
            )
        }
        end(cancel: false)
    }

    func feedResize(page: Int, handleId: String, to: CGPoint) {
        guard let canvas, let selection, let box = unionBox(boxes(of: selection)) else { return }
        let zoom = max(Double(canvas.scrollView.magnification), 0.15)
        guard let handle = selectionHandles(box, zoom: zoom).first(where: { $0.id == handleId }) else { return }
        beginGesture(
            page: page, x: handle.x, y: handle.y, screen: .zero,
            kind: "resize", handle: handleId, origin: box, pivot: nil, startAngle: nil
        )
        let steps = 6
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            let x = handle.x + (Double(to.x) - handle.x) * t
            let y = handle.y + (Double(to.y) - handle.y) * t
            update(
                page: page, x: x, y: y,
                screen: CGPoint(x: (x - handle.x) * zoom, y: (y - handle.y) * zoom),
                optionHeld: false
            )
        }
        end(cancel: false)
    }

    func feedRotate(page: Int, radians: Double) {
        guard let canvas, let selection, let box = unionBox(boxes(of: selection)) else { return }
        let zoom = max(Double(canvas.scrollView.magnification), 0.15)
        let cx = (box.minX + box.maxX) / 2
        let cy = (box.minY + box.maxY) / 2
        let radius = (box.maxY - cy) + 34 / zoom
        let startX = cx
        let startY = cy + radius
        let startAngle = atan2(startY - cy, startX - cx)
        beginGesture(
            page: page, x: startX, y: startY, screen: .zero,
            kind: "rotate", handle: nil, origin: box,
            pivot: Pt(x: cx, y: cy), startAngle: startAngle
        )
        let steps = 6
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            let theta = startAngle + radians * t
            let x = cx + cos(theta) * radius
            let y = cy + sin(theta) * radius
            update(
                page: page, x: x, y: y,
                screen: CGPoint(x: (x - startX) * zoom, y: (y - startY) * zoom),
                optionHeld: false
            )
        }
        end(cancel: false)
    }
}
