import KallioEditor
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
    /// TXT-05 (UI tests): the open box's wrap width in points, `-1` when it has none.
    var editorWrap: Double { isEditing ? (session?.wrap ?? -1) : -1 }
    /// The open box's size in points as it will render (UI tests).
    var editorBox: (width: Double, height: Double) { isEditing ? (overlay.boxWidth, overlay.boxHeight) : (-1, -1) }

    private weak var canvas: CanvasViewController?
    private let overlay = TextEditorOverlay()
    private let wrapHandle = TextWrapHandle()
    private let wrapPan = UIPanGestureRecognizer()
    private var wrapFrom = 0.0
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
        /// TXT-05: set by dragging the right-edge handle, or the box's own `wrap` when reopened.
        var wrap: Double?
    }

    func attach(_ canvas: CanvasViewController) {
        self.canvas = canvas
        canvas.view.insertSubview(overlay, belowSubview: canvas.toolbar)
        canvas.view.insertSubview(wrapHandle, aboveSubview: overlay)
        wrapPan.addTarget(self, action: #selector(wrapPanned(_:)))
        wrapPan.maximumNumberOfTouches = 1
        wrapHandle.addGestureRecognizer(wrapPan)
        wrapHandle.onAdjust = { [weak self] width in self?.setWrap(width) }
        overlay.onChange = { [weak self] _ in
            self?.relayout()
            self?.canvas?.publishDebug()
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
        wrapHandle.isHidden = true
    }

    func commit() {
        guard let canvas, let session else { return }
        let typed = overlay.text ?? ""
        self.session = nil
        isEditing = false
        overlay.close()
        wrapHandle.isHidden = true
        write(typed, session: session, canvas: canvas)
    }

    func relayout() {
        guard let canvas, let session, isEditing else { return }
        let origin = screenOrigin(session, canvas: canvas)
        let zoom = canvas.scrollView.zoomScale
        overlay.place(zoom: zoom, at: origin)
        avoidKeyboard(canvas)
        placeWrapHandle(canvas)
    }

    /// Centred on the box's right edge, as tall as the box (at least 36 pt).
    private func placeWrapHandle(_ canvas: CanvasViewController) {
        guard isEditing, let session else {
            wrapHandle.isHidden = true
            return
        }
        let zoom = canvas.scrollView.zoomScale
        let origin = screenOrigin(session, canvas: canvas)
        let height = max(36, CGFloat(overlay.boxHeight) * zoom)
        let right = origin.x + CGFloat(overlay.boxWidth) * zoom
        wrapHandle.frame = CGRect(x: right - TextWrapHandle.hitWidth / 2, y: origin.y, width: TextWrapHandle.hitWidth, height: height)
        wrapHandle.show(width: session.wrap ?? overlay.boxWidth)
        if wrapHandle.superview !== canvas.view || canvas.view.subviews.firstIndex(of: wrapHandle) ?? 0 < canvas.view.subviews.firstIndex(of: overlay) ?? 0 {
            canvas.view.insertSubview(wrapHandle, aboveSubview: overlay)
        }
    }

    /// Whole points between 2 × size and the room left on the page, as on the web.
    private func setWrap(_ width: Double) {
        guard let canvas, var session, isEditing, canvas.document.pages.indices.contains(session.page) else { return }
        let page = canvas.document.pages[session.page]
        let room = max(size * 2, page.width - session.x)
        let next = min(room, max(size * 2, width)).rounded()
        guard next != session.wrap else { return }
        session.wrap = next
        self.session = session
        overlay.setWrap(next)
        relayout()
        canvas.publishDebug()
    }

    @objc private func wrapPanned(_ pan: UIPanGestureRecognizer) {
        guard let canvas, let session, isEditing else { return }
        switch pan.state {
        case .began:
            wrapFrom = session.wrap ?? overlay.boxWidth
        case .changed, .ended:
            let zoom = Double(max(canvas.scrollView.zoomScale, 0.01))
            setWrap(wrapFrom + Double(pan.translation(in: canvas.view).x) / zoom)
            if pan.state == .ended, !overlay.isFirstResponder { overlay.becomeFirstResponder() }
        default:
            break
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let canvas, canvas.ribbons.claims(touch) == nil else { return false }
        let point = touch.location(in: canvas.view)
        guard let hit = canvas.view.hitTest(point, with: nil) else { return true }
        if hit is UITextView || hit === overlay || hit === wrapHandle { return false }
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
            session = Session(page: page, layer: layerIndex, index: hit, x: box.matrix.x, y: box.matrix.y, kept: box, wrap: box.wrap)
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
            at: origin,
            wrap: session.wrap
        )
        canvas.view.insertSubview(overlay, belowSubview: canvas.toolbar)
        canvas.view.insertSubview(wrapHandle, aboveSubview: overlay)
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
        // TXT-05: a box with a wrap width keeps its lines as newlines (Xournal++ 1.2.x stores no
        // width), so the file renders the same everywhere. The width itself is written only in files
        // that already use it. A justified box in such a file keeps its text as typed.
        let keepWrap = session.wrap != nil && usesWrap(canvas.document)
        let justified = session.kept?.justify ?? false
        var typed = typed
        if let wrap = session.wrap, !typed.isEmpty, !(keepWrap && justified) {
            typed = bakeTextWraps(font: font, size: size, text: typed, wrap: wrap)
        }
        let wrap = keepWrap ? session.wrap : nil
        do {
            let edit: Edit
            if let index = session.index, let kept = session.kept {
                let next = revisedText(kept, text: typed, font: font, size: size, color: color, wrap: wrap)
                if let next, case .text(let box) = next, same(box, kept) { return }
                edit = try replaceElement(
                    canvas.document, pageIndex: session.page, layerIndex: session.layer, index: index, next: next
                )
            } else {
                guard var element = placedText(x: session.x, y: session.y, text: typed, font: font, size: size, color: color) else {
                    return
                }
                if let wrap, case .text(let box) = element {
                    element = revisedText(box, text: box.text, font: box.font, size: box.size, color: box.color, wrap: wrap) ?? element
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
            && next.wrap == previous.wrap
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
