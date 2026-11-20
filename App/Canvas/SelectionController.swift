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
        recognizer.accepts = { [weak canvas] touch in
            guard let canvas else { return false }
            let point = touch.location(in: canvas.view)
            guard let hit = canvas.view.hitTest(point, with: nil) else { return true }
            return !canvas.touchIsChrome(hit)
        }
        canvas.view.addGestureRecognizer(recognizer)
        bar.onCopy = { [weak self] in self?.copy() }
        bar.onCut = { [weak self] in self?.cut() }
        bar.onPaste = { [weak self] in self?.paste() }
        bar.onDuplicate = { [weak self] in self?.duplicate() }
        bar.onRotate = { [weak self] in self?.rotateBy90() }
        bar.onRecolour = { [weak self] in self?.recolour() }
        bar.onDelete = { [weak self] in self?.delete() }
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

    func show(_ next: Selection) {
        setSelection(next)
    }

    func clear() {
        dropSprite()
        selection = nil
        gesture = nil
        live = nil
        refreshChrome()
    }

    // MARK: - Pointer

    func pointerDown(page: Int, x: Double, y: Double, screenX: Double, screenY: Double) {
        guard let canvas, canvas.document.pages.indices.contains(page) else { return }
        if live != nil { cancel() }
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
        let screen = hypot(screenX - gesture.screenX, screenY - gesture.screenY)
        if gesture.kind == "move" || gesture.kind == "resize" || gesture.kind == "rotate" {
            guard let sel = selection, let origin = gesture.origin else { return }
            if live == nil {
                if screen < 3 { return }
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
        let screen = 0.0
        _ = screen
        if gesture.kind == "move" {
            if let sel = selection {
                let picked = tapPick(page: gesture.page, x: gesture.x, y: gesture.y)
                if let picked, picked.layerIndex == sel.layerIndex, !sel.indexes.contains(picked.indexes[0]) {
                    setSelection(picked)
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
        if gesture.kind == "tap" || gesture.kind == "resize" || gesture.kind == "rotate" {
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
        bar.setPasteEnabled(!board.isEmpty)
    }

    func cut() {
        copy()
        delete()
    }

    func paste() {
        guard let canvas, !board.isEmpty else { return }
        let page = canvas.scrollView.pageNearestCenter
        guard canvas.document.pages.indices.contains(page) else { return }
        let layer = editingLayer(canvas.document.pages[page]).index
        boardUses += 1
        do {
            let edit = try pasteClipboard(canvas.document, pageIndex: page, board, boardUses, layerIndex: layer)
            canvas.coordinator.push([edit])
            finishEdit(pages: [page])
            let indexes = edit.inserted.indices.map { edit.index + $0 }
            setSelection(Selection(pageIndex: page, layerIndex: edit.layerIndex, indexes: indexes))
        } catch {}
    }

    func duplicate() {
        guard let canvas, let selection else { return }
        do {
            guard let result = try duplicateSelection(canvas.document, selection) else { return }
            canvas.coordinator.push([result.edit])
            finishEdit(pages: [result.selection.pageIndex])
            setSelection(result.selection)
        } catch {}
    }

    func delete() {
        guard let canvas, let selection else { return }
        do {
            let edits = try deleteSelection(canvas.document, selection)
            canvas.coordinator.push(edits)
            let page = selection.pageIndex
            self.selection = nil
            finishEdit(pages: [page])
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
            finishEdit(pages: [selection.pageIndex])
            refreshChrome()
        } catch {}
    }

    func recolour() {
        guard let canvas, let selection else { return }
        do {
            let edits = try recolorSelection(canvas.document, selection, canvas.penColor)
            guard !edits.isEmpty else { return }
            canvas.coordinator.push(edits)
            finishEdit(pages: [selection.pageIndex])
            refreshChrome()
        } catch {}
    }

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

    /// Time a lasso hit test over the active layer. The page is whatever the caller just filled.
    func timeLasso(page: Int, poly: [Pt]) {
        guard let canvas, canvas.document.pages.indices.contains(page) else { return }
        let elements = editingLayer(canvas.document.pages[page]).layer.elements
        let start = CACurrentMediaTime()
        _ = indexesInLasso(elements, poly, measure: measureTextBox)
        lassoMilliseconds = (CACurrentMediaTime() - start) * 1000
    }

    // MARK: - Live sprite

    private func lift(_ sel: Selection, box: Box) {
        guard let canvas, let pageView = canvas.scrollView.pageViews[safe: sel.pageIndex] else { return }
        let elements = elements(of: sel)
        let pad = 12.0
        let region = expandBox(box, pad)
        let scale = max(1, canvas.scrollView.tilePixelScale)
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
                let edits = try scaleSelection(model, selection, resize.sx, resize.sy, resize.ax, resize.ay)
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
        finishEdit(pages: pages, countPass: true)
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

    private func finishEdit(pages: [Int], countPass: Bool = false) {
        guard let canvas else { return }
        for page in Set(pages) where canvas.scrollView.pageViews.indices.contains(page) {
            let pageView = canvas.scrollView.pageViews[page]
            let indexes = Array(pageView.tiles.records.keys)
            _ = canvas.renderTilesNow(pageIndex: page, indexes: indexes, snapshot: PageSnapshot(page: pageView.page))
        }
        if countPass { passes += 1 }
        canvas.cachedStrokeCounts = nil
        canvas.markFrameDirty()
        canvas.publishDebug()
    }

    // MARK: - Rubber and hits

    private func finishRubber(_ gesture: Gesture) {
        guard let canvas else { return }
        let page = canvas.document.pages[gesture.page]
        let (layer, layerIndex) = editingLayer(page)
        let indexes: [Int]
        if gesture.kind == "lasso" {
            var poly = gesture.points
            if poly.count >= 2 { poly.append(poly[0]) }
            let start = CACurrentMediaTime()
            indexes = indexesInLasso(layer.elements, gesture.points, measure: measureTextBox)
            lassoMilliseconds = (CACurrentMediaTime() - start) * 1000
            _ = poly
        } else if let a = gesture.points.first, let b = gesture.points.last {
            let rect = Box(minX: min(a.x, b.x), minY: min(a.y, b.y), maxX: max(a.x, b.x), maxY: max(a.y, b.y))
            indexes = indexesInRect(layer.elements, rect, measure: measureTextBox)
        } else {
            indexes = []
        }
        if indexes.isEmpty {
            let slop = 8 / max(Double(canvas.scrollView.zoomScale), 0.15)
            let hit = tapTarget(layer.elements, gesture.x, gesture.y, measure: measureTextBox, slop: slop)
            setSelection(hit < 0 ? nil : Selection(pageIndex: gesture.page, layerIndex: layerIndex, indexes: [hit]))
        } else {
            setSelection(Selection(pageIndex: gesture.page, layerIndex: layerIndex, indexes: indexes))
        }
    }

    private func tapPick(page: Int, x: Double, y: Double) -> Selection? {
        guard let canvas, canvas.document.pages.indices.contains(page) else { return nil }
        let (layer, layerIndex) = editingLayer(canvas.document.pages[page])
        let slop = 8 / max(Double(canvas.scrollView.zoomScale), 0.15)
        let hit = tapTarget(layer.elements, x, y, measure: measureTextBox, slop: slop)
        return hit < 0 ? nil : Selection(pageIndex: page, layerIndex: layerIndex, indexes: [hit])
    }

    private func setSelection(_ next: Selection?) {
        selection = next
        refreshChrome()
        canvas?.publishDebug()
    }

    private func refreshChrome() {
        chrome.state.rubber = nil
        chrome.state.dx = 0
        chrome.state.dy = 0
        chrome.state.rotation = nil
        chrome.state.scale = nil
        guard let canvas, let selection, let box = unionBox(boxes(of: selection)) else {
            chrome.state.box = nil
            bar.isHidden = true
            chrome.removeFromSuperview()
            return
        }
        showChrome(on: selection.pageIndex)
        chrome.state.zoom = canvas.scrollView.zoomScale
        chrome.state.box = box
        placeBar(page: selection.pageIndex, box: box)
        bar.setPasteEnabled(!board.isEmpty)
        bar.isHidden = false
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
        var frame = CGRect(x: anchor.x, y: anchor.y - size.height - 6, width: min(size.width, canvas.view.bounds.width - 16), height: size.height)
        frame.origin.x = min(max(8, frame.origin.x), canvas.view.bounds.width - frame.width - 8)
        frame.origin.y = max(canvas.view.safeAreaInsets.top + EditorToolbar.barHeight + 4, frame.origin.y)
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
        for handle in selectionHandles(box, zoom: z) {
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
        _ = sel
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

/// One finger or Pencil while the select tool is on. A second finger is left for pinch-zoom.
final class SelectionGestureRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    weak var controller: SelectionController?
    var locate: ((CGPoint) -> (Int, Double, Double)?)?
    var onLock: ((Bool) -> Void)?
    var accepts: ((UITouch) -> Bool)?
    private var tracked: UITouch?
    private var locked = false

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        allowedTouchTypes = [
            NSNumber(value: UITouch.TouchType.pencil.rawValue),
            NSNumber(value: UITouch.TouchType.direct.rawValue),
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
        other is UIPinchGestureRecognizer
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if tracked != nil {
            failAndUnlock()
            return
        }
        guard let touch = touches.first, accepts?(touch) != false, touch.majorRadius * 2 < palmSize else {
            state = .failed
            return
        }
        tracked = touch
        state = .began
        send(touch, down: true)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        if !locked {
            let moved = hypot(touch.location(in: view).x - touch.preciseLocation(in: view).x, 0)
            _ = moved
            locked = true
            onLock?(true)
        }
        send(touch, down: false)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        send(touch, down: false)
        controller?.pointerUp(cancel: false)
        tracked = nil
        onLock?(false)
        locked = false
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        failAndUnlock()
    }

    override func reset() {
        tracked = nil
        locked = false
        super.reset()
    }

    private func failAndUnlock() {
        controller?.pointerUp(cancel: true)
        tracked = nil
        if locked { onLock?(false) }
        locked = false
        state = .failed
    }

    private func send(_ touch: UITouch, down: Bool) {
        let screen = touch.location(in: view)
        guard let located = locate?(screen) else { return }
        if down {
            controller?.pointerDown(page: located.0, x: located.1, y: located.2, screenX: screen.x, screenY: screen.y)
        } else {
            controller?.pointerMove(page: located.0, x: located.1, y: located.2, screenX: screen.x, screenY: screen.y)
        }
    }
}
