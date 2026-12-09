import UIKit
import XoppCore

/// Strips left by the removed Study Tape tool: wide opaque strokes in a layer named "Tape". They
/// still draw, and a one-finger tap peeks under one (drawn at 15 % alpha) until the next tap; the
/// peeked set is runtime only (not an edit: no history, no save). Select and Eraser remove them
/// (`XoppCore/Edit/TapeLayer.swift`).
enum Tape {
    static func strokes(_ page: Page) -> [Stroke] {
        page.layers.filter { $0.name == tapeLayerName && $0.visible }.flatMap { layer in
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
        // Only loaded pages: asking an unloaded one would read it. `noteLoadedPages` asks again.
        let any = document.pages.contains { $0.isLoaded && !Tape.strokes($0).isEmpty }
        if tapeTap.isEnabled != any { tapeTap.isEnabled = any }
    }

    private var tapeSlop: Double { 6 / max(Double(scrollView.zoomScale), 0.15) }

    /// A one-finger tap that never panned shows or hides the tape under it. Not in Select, where a tap
    /// picks the strip.
    @objc private func tapeTapped(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, editorTool != .select, !penDown else { return }
        let screen = gesture.location(in: wetView)
        guard let pageView = pageView(atScreen: screen) else { return }
        let point = pagePointOnPage(screen, pageView)
        toggleTape(pageIndex: pageView.index, x: Double(point.x), y: Double(point.y))
    }

    /// Show or hide the strip under a point. Not an edit.
    private func toggleTape(pageIndex: Int, x: Double, y: Double) {
        guard document.pages.indices.contains(pageIndex),
              let hit = Tape.at(document.pages[pageIndex], x: x, y: y, slop: tapeSlop) else { return }
        let id = ObjectIdentifier(hit)
        if tapeRevealed.contains(id) { tapeRevealed.remove(id) } else { tapeRevealed.insert(id) }
        repaintTape(pages: [pageIndex])
    }

    /// Put every peeked strip back.
    func hidePeekedTape() {
        guard !tapeRevealed.isEmpty else { return }
        let pages = document.pages.indices.filter { index in
            document.pages[index].isLoaded && Tape.strokes(document.pages[index]).contains { tapeRevealed.contains(ObjectIdentifier($0)) }
        }
        tapeRevealed = []
        repaintTape(pages: pages)
    }

    /// Re-render the pages' tiles (the revision says the bitmaps are stale; nothing is marked unsaved).
    private func repaintTape(pages: [Int]) {
        for index in pages { document.pages[index].touch() }
        markFrameDirty()
        sync(.settled)
        publishDebug()
    }

    var tapeDebugFacts: [String: Any] {
        let counts = document.pages.map { $0.isLoaded ? Tape.strokes($0).count : 0 }
        let revealed = document.pages.filter(\.isLoaded).flatMap(Tape.strokes).filter { tapeRevealed.contains(ObjectIdentifier($0)) }.count
        return [
            "tapeCounts": counts,
            "tapeRevealed": revealed,
        ]
    }
}
