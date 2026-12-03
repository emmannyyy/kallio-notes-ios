import UIKit
import XoppCore

/// Study Tape (web `src/ink/tape.ts`, TLS-02): wide opaque strokes in a layer named "Tape", saved
/// as plain strokes. A tap reveals one (drawn at 15 % alpha) and a second tap hides it again; the
/// revealed set is runtime only (not an edit: no history, no save). A long press on a strip, or
/// the tool's Remove mode, deletes strips (one undo step).
enum Tape {
    static let layerName = "Tape"
    static let width = 16.0
    static let color = Rgba(r: 0x8f, g: 0xa6, b: 0xd6)
    static let revealedAlpha = 0.15
    /// How long a press must stay still on a strip to remove it.
    static let holdSeconds = 0.5

    static func strokes(_ page: Page) -> [Stroke] {
        page.layers.filter { $0.name == layerName && $0.visible }.flatMap { layer in
            layer.elements.compactMap { element -> Stroke? in
                if case .stroke(let stroke) = element { return stroke }
                return nil
            }
        }
    }

    /// The topmost tape stroke within `slop` page points of a point, if any.
    static func at(_ page: Page, x: Double, y: Double, slop: Double) -> Stroke? {
        strokes(page).reversed().first { strokeHitsEraser($0, x, y, slop + $0.width / 2) }
    }

    static func layerIndex(_ page: Page) -> Int? {
        page.layers.firstIndex { $0.name == layerName && $0.visible }
    }
}

extension CanvasViewController {
    func installTape() {
        tapeTap.addTarget(self, action: #selector(tapeTapped(_:)))
        tapeTap.cancelsTouchesInView = false
        tapeTap.delaysTouchesEnded = false
        tapeTap.delegate = self
        tapeTap.isEnabled = false
        tapeTap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        scrollView.addGestureRecognizer(tapeTap)
    }

    /// The finger tap only listens while some page has tape, so it never competes with the
    /// text, LaTeX or image taps on a notebook without any.
    func syncTapeTap() {
        let any = document.pages.contains { Tape.layerIndex($0) != nil && !Tape.strokes($0).isEmpty }
        if tapeTap.isEnabled != any { tapeTap.isEnabled = any }
    }

    var tapeSlop: Double { 6 / max(Double(scrollView.zoomScale), 0.15) }

    /// A one-finger tap that never panned shows or hides the tape under it (any tool but Read).
    @objc private func tapeTapped(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, editorTool != .read, !penDown else { return }
        // The same contact already went through the ink path (tape tool with finger draws).
        if CACurrentMediaTime() - tapeInkTouchAt < 1.5 { return }
        let screen = gesture.location(in: wetView)
        guard let pageView = pageView(atScreen: screen) else { return }
        let point = pagePointOnPage(screen, pageView)
        toggleTape(pageIndex: pageView.index, x: Double(point.x), y: Double(point.y))
    }

    /// Show or hide the strip under a point. Not an edit.
    @discardableResult
    func toggleTape(pageIndex: Int, x: Double, y: Double) -> Bool {
        guard document.pages.indices.contains(pageIndex),
              let hit = Tape.at(document.pages[pageIndex], x: x, y: y, slop: tapeSlop) else { return false }
        let id = ObjectIdentifier(hit)
        if tapeRevealed.contains(id) { tapeRevealed.remove(id) } else { tapeRevealed.insert(id) }
        // Re-render the page's tiles (the revision says the bitmaps are stale; nothing is marked unsaved).
        document.pages[pageIndex].touch()
        markFrameDirty()
        sync(.settled)
        publishDebug()
        return true
    }

    /// The tape tool's pen down on a strip: a tap toggles it, holding still removes it.
    func beginTapeHold(pageIndex: Int, x: Double, y: Double) -> Bool {
        guard document.pages.indices.contains(pageIndex),
              Tape.at(document.pages[pageIndex], x: x, y: y, slop: tapeSlop) != nil else { return false }
        tapeHold = (pageIndex, x, y, false)
        tapeInkTouchAt = CACurrentMediaTime()
        tapeHoldWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let hold = self.tapeHold, !hold.moved else { return }
            self.tapeHold = nil
            self.removeTape(pageIndex: hold.page, points: [CGPoint(x: hold.x, y: hold.y)])
        }
        tapeHoldWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Tape.holdSeconds, execute: work)
        return true
    }

    func moveTapeHold(x: Double, y: Double) {
        guard let hold = tapeHold else { return }
        if abs(x - hold.x) + abs(y - hold.y) > tapeSlop {
            tapeHold?.moved = true
        }
    }

    /// Pen up on a strip: a still tap toggles it (a hold already removed it).
    func endTapeHold() {
        tapeInkTouchAt = CACurrentMediaTime()
        tapeHoldWork?.cancel()
        tapeHoldWork = nil
        guard let hold = tapeHold else { return }
        tapeHold = nil
        if !hold.moved {
            toggleTape(pageIndex: hold.page, x: hold.x, y: hold.y)
        }
    }

    func cancelTapeHold() {
        tapeHoldWork?.cancel()
        tapeHoldWork = nil
        tapeHold = nil
    }

    /// Remove the whole tape strips under `points` (the page's Tape layer only), as one undo step.
    func removeTape(pageIndex: Int, points: [CGPoint]) {
        guard document.pages.indices.contains(pageIndex),
              let layer = Tape.layerIndex(document.pages[pageIndex]) else { return }
        var edits: [Edit] = []
        for point in points {
            edits += eraseAt(
                document, pageIndex: pageIndex, Double(point.x), Double(point.y),
                tapeSlop + Tape.width / 2, .stroke, preferredLayer: layer
            )
        }
        guard !edits.isEmpty else { return }
        for edit in edits {
            for piece in edit.removed {
                if let stroke = piece.model.stroke { tapeRevealed.remove(ObjectIdentifier(stroke)) }
            }
        }
        coordinator.push(edits)
        markFrameDirty()
        sync(.settled)
        schedulePreviewRefresh()
        publishDebug()
    }

    /// Remove mode: a drag deletes the strips it crosses; one undo step on pen up.
    func tapeEraseSample(pageIndex: Int, x: Double, y: Double) {
        guard document.pages.indices.contains(pageIndex),
              let layer = Tape.layerIndex(document.pages[pageIndex]) else { return }
        let edits = eraseAt(document, pageIndex: pageIndex, x, y, tapeSlop + Tape.width / 2, .stroke, preferredLayer: layer)
        guard !edits.isEmpty else { return }
        tapeEraseEdits += edits
        markFrameDirty()
        sync(.settled, refreshPreviews: false)
    }

    func endTapeErase() {
        let edits = tapeEraseEdits
        tapeEraseEdits = []
        guard !edits.isEmpty else { return }
        for edit in edits {
            for piece in edit.removed {
                if let stroke = piece.model.stroke { tapeRevealed.remove(ObjectIdentifier(stroke)) }
            }
        }
        coordinator.push(edits)
        schedulePreviewRefresh()
        publishDebug()
    }

    var tapeDebugFacts: [String: Any] {
        let counts = document.pages.map { Tape.strokes($0).count }
        let revealed = document.pages.flatMap(Tape.strokes).filter { tapeRevealed.contains(ObjectIdentifier($0)) }.count
        return [
            "tapeCounts": counts,
            "tapeRevealed": revealed,
            "tapeErase": tapeErase,
            "tapeLayers": document.pages.map { page in page.layers.filter { $0.name == Tape.layerName }.count },
        ]
    }
}
