import UIKit
import XoppCore
import XoppRender

/// Families the web offers (`ui/tools.ts`). Bold is part of the family name Xournal++ stores.
enum TextFonts {
    static let families = ["Sans", "Sans Bold", "Arial", "Arial Bold", "Serif", "Bradley Hand Bold"]
    static let sizes = [12.0, 18, 24, 36]
    static let `default` = "Sans"
    static let defaultSize = 12.0

    static func label(_ family: String) -> String {
        family == "Bradley Hand Bold" ? "Hand" : family
    }
}

/// Tap to place a text box, tap an existing one to edit it. Empty text is dropped.
final class TextToolController: NSObject, UIGestureRecognizerDelegate {
    private(set) var font = TextFonts.default
    private(set) var size = TextFonts.defaultSize
    private(set) var color = black
    private(set) var isEditing = false
    var editorText: String { isEditing ? (overlay.text ?? "") : "" }

    private weak var canvas: CanvasViewController?
    private let overlay = TextEditorOverlay()
    private let tap = UITapGestureRecognizer()
    private var session: Session?
    private var keyboardFrame: CGRect = .zero
    private var liftingKeyboard = false

    private struct Session {
        var page: Int
        var layer: Int
        var index: Int?
        var x: Double
        var y: Double
        var kept: TextBox?
    }

    func attach(_ canvas: CanvasViewController) {
        self.canvas = canvas
        canvas.view.insertSubview(overlay, belowSubview: canvas.toolbar)
        overlay.onChange = { [weak self] _ in
            self?.relayout()
        }
        tap.addTarget(self, action: #selector(tapped))
        tap.delegate = self
        tap.cancelsTouchesInView = false
        canvas.view.addGestureRecognizer(tap)
        tap.isEnabled = false
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboard(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification, object: nil
        )
    }

    func setEnabled(_ on: Bool) {
        tap.isEnabled = on
        if !on { commit() }
    }

    func setFont(_ next: String) {
        font = next
        restyle()
    }

    func setSize(_ next: Double) {
        size = next
        restyle()
    }

    func setColor(_ next: Rgba) {
        color = next
        restyle()
    }

    /// Drop the open editor without writing. Used when undo runs after the edit was already committed.
    func closeWithoutCommit() {
        session = nil
        isEditing = false
        overlay.close()
    }

    func commit() {
        guard let canvas, let session else { return }
        let typed = overlay.text ?? ""
        self.session = nil
        isEditing = false
        overlay.close()
        write(typed, session: session, canvas: canvas)
    }

    func relayout() {
        guard let canvas, let session, isEditing else { return }
        let origin = screenOrigin(session, canvas: canvas)
        let zoom = canvas.scrollView.zoomScale
        overlay.place(zoom: zoom, at: origin)
        avoidKeyboard(canvas)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let canvas else { return false }
        let point = touch.location(in: canvas.view)
        guard let hit = canvas.view.hitTest(point, with: nil) else { return true }
        if hit is UITextView || hit === overlay { return false }
        return !canvas.touchIsChrome(hit)
    }

    @objc private func tapped() {
        guard let canvas else { return }
        let screen = tap.location(in: canvas.view)
        guard let pageView = canvas.pageView(atScreen: screen) else { return }
        let point = canvas.pagePointOnPage(screen, pageView)
        commit()
        open(page: pageView.index, x: Double(point.x), y: Double(point.y), canvas: canvas)
    }

    @objc private func keyboard(_ note: Notification) {
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        keyboardFrame = frame
        let height = frame.height
        if height < 80 || frame.minY > UIScreen.main.bounds.height - 40 {
            keyboardFrame = .zero
        }
        relayout()
    }

    private func open(page: Int, x: Double, y: Double, canvas: CanvasViewController) {
        guard canvas.document.pages.indices.contains(page) else { return }
        let pageModel = canvas.document.pages[page]
        let (layer, layerIndex) = editingLayer(pageModel)
        let zoom = max(Double(canvas.scrollView.zoomScale), 0.15)
        let hit = hitTest(layer.elements, x, y, measure: measureTextBox, slop: 10 / zoom)
        if hit >= 0, case .text(let box) = layer.elements[hit], box.kind == TextKind.text {
            font = box.font
            size = box.size
            color = box.color
            session = Session(page: page, layer: layerIndex, index: hit, x: box.matrix.x, y: box.matrix.y, kept: box)
            show(text: box.text, canvas: canvas)
            canvas.toolbar.applyTextStyle(font: font, size: size, color: color)
            return
        }
        session = Session(page: page, layer: layerIndex, index: nil, x: x, y: y, kept: nil)
        show(text: "", canvas: canvas)
    }

    private func show(text: String, canvas: CanvasViewController) {
        guard let session else { return }
        isEditing = true
        let origin = screenOrigin(session, canvas: canvas)
        overlay.present(
            text: text,
            font: font,
            size: size,
            color: BarChrome.uiColor(color),
            zoom: canvas.scrollView.zoomScale,
            at: origin
        )
        canvas.view.insertSubview(overlay, belowSubview: canvas.toolbar)
        relayout()
        canvas.publishDebug()
    }

    private func restyle() {
        guard isEditing, let canvas, let session else { return }
        let typed = overlay.text ?? ""
        show(text: typed, canvas: canvas)
        _ = session
    }

    private func write(_ typed: String, session: Session, canvas: CanvasViewController) {
        do {
            let edit: Edit
            if let index = session.index, let kept = session.kept {
                let next = revisedText(kept, text: typed, font: font, size: size, color: color)
                if let next, case .text(let box) = next, same(box, kept) { return }
                edit = try replaceElement(
                    canvas.document, pageIndex: session.page, layerIndex: session.layer, index: index, next: next
                )
            } else {
                guard let element = placedText(x: session.x, y: session.y, text: typed, font: font, size: size, color: color) else {
                    return
                }
                edit = try insertElements(
                    canvas.document, pageIndex: session.page, elements: [element], preferredLayer: session.layer
                )
            }
            canvas.coordinator.push([edit])
            canvas.cachedStrokeCounts = nil
            canvas.invalidatePageTiles(session.page)
            if canvas.scrollView.pageViews.indices.contains(session.page) {
                let indexes = Array(canvas.scrollView.pageViews[session.page].tiles.records.keys)
                _ = canvas.renderTilesNow(pageIndex: session.page, indexes: indexes)
            }
            canvas.markFrameDirty()
            canvas.sync(.settled)
        } catch {}
        canvas.publishDebug()
    }

    private func same(_ next: TextBox, _ previous: TextBox) -> Bool {
        next.text == previous.text
            && next.font == previous.font
            && next.size == previous.size
            && next.color == previous.color
            && next.matrix == previous.matrix
    }

    private func screenOrigin(_ session: Session, canvas: CanvasViewController) -> CGPoint {
        guard canvas.scrollView.pageViews.indices.contains(session.page) else { return .zero }
        let pageView = canvas.scrollView.pageViews[session.page]
        let content = CGPoint(x: pageView.frame.minX + session.x, y: pageView.frame.minY + session.y)
        return canvas.scrollView.contentView.convert(content, to: canvas.view)
    }

    /// Scroll the page just enough that the field clears the keyboard. A field already on screen stays put.
    /// Setting the offset scrolls synchronously; `liftingKeyboard` stops that from scrolling again.
    private func avoidKeyboard(_ canvas: CanvasViewController) {
        guard !liftingKeyboard, keyboardFrame.height > 80, isEditing else { return }
        let field = overlay.convert(overlay.bounds, to: nil)
        let overlap = field.maxY - (keyboardFrame.minY - 12)
        guard overlap > 8 else { return }
        liftingKeyboard = true
        let before = canvas.scrollView.contentOffset.y
        canvas.scrollView.contentOffset.y = before + overlap
        liftingKeyboard = false
        if abs(canvas.scrollView.contentOffset.y - before) < 0.5 { return }
    }
}
