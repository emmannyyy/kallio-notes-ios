import AppKit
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

/// Click to place a text box, click an existing one to edit it. Empty text is dropped.
/// A port of the iPad's `TextToolController` to AppKit, with a TextKit 1 `NSTextView` on the
/// canvas' document view so the scroll view's zoom scales it with the page.
final class TextToolController: CanvasInputHandler {
    private(set) var isEditing = false
    var editorText: String { isEditing ? overlay.string : "" }
    /// TXT-05 (tests): the open box's wrap width in points, `-1` when it has none.
    var editorWrap: Double { isEditing ? (session?.wrap ?? -1) : -1 }

    private weak var canvas: CanvasViewController?
    private let state: EditorState
    private let overlay = MacTextEditorOverlay()
    private let wrapHandle = MacTextWrapHandle()
    private var session: Session?
    /// The pointer x the wrap drag started at, and the width it started from, in document points.
    private var wrapStartDocX: CGFloat = 0
    private var wrapStartWidth: Double = 0

    /// A session is a class so `pageRef` can be weak: a page delete or reorder must not write the
    /// box into the wrong page (K7).
    private final class Session {
        let page: Int
        let layer: Int
        let index: Int?
        let x: Double
        let y: Double
        let kept: TextBox?
        var wrap: Double?
        weak var pageRef: Page?

        init(page: Int, layer: Int, index: Int?, x: Double, y: Double, kept: TextBox?, wrap: Double?, pageRef: Page?) {
            self.page = page
            self.layer = layer
            self.index = index
            self.x = x
            self.y = y
            self.kept = kept
            self.wrap = wrap
            self.pageRef = pageRef
        }
    }

    init(canvas: CanvasViewController, state: EditorState) {
        self.canvas = canvas
        self.state = state
        overlay.onChange = { [weak self] _ in self?.relayout() }
        overlay.onCommit = { [weak self] in self?.commit() }
        wrapHandle.onDragBegan = { [weak self] x in self?.beginWrapDrag(atDocumentX: x) }
        wrapHandle.onDragged = { [weak self] x in self?.dragWrap(toDocumentX: x) }
        wrapHandle.onDragEnded = { [weak self] in self?.endWrapDrag() }
        // Synchronous tool hook (K5): leaving Text commits, with no run-loop pump.
        state.onToolChange { [weak self] tool in
            guard tool != .text else { return }
            self?.commit()
        }
        // Restyling while a box is open updates it in place (K4).
        state.onTextStyleChange = { [weak self] in self?.restyle() }
    }

    // MARK: Input

    func mouseDown(_ event: NSEvent) -> Bool {
        guard state.tool == .text, let canvas else { return false }
        if isEditing { commit() }
        // A read-only or damaged page takes no edits (spec §7, §8).
        guard !canvas.isReadOnly,
              let hit = canvas.pagePoint(fromWindow: event.locationInWindow),
              let model = canvas.notebook?.model,
              model.pages.indices.contains(hit.page) else { return false }
        let page = model.pages[hit.page]
        page.load()
        guard page.damage == nil else { return false }
        open(page: hit.page, x: Double(hit.point.x), y: Double(hit.point.y))
        return true
    }

    /// Opening on mouse-down is the whole interaction: the up and drag have nothing left to do.
    func mouseDragged(_ event: NSEvent) {}

    func mouseUp(_ event: NSEvent) {}

    /// Escape, a scroll or zoom, a tool key: drop the box without writing.
    func cancel() {
        closeWithoutCommit()
    }

    // MARK: Editing

    /// Test / programmatic entry, in page points on `page`.
    func open(page: Int, x: Double, y: Double) {
        guard let canvas, !canvas.isReadOnly, let model = canvas.notebook?.model,
              model.pages.indices.contains(page) else { return }
        let pageModel = model.pages[page]
        pageModel.load()
        guard pageModel.damage == nil else { return }
        let (layer, layerIndex) = editingLayer(pageModel)
        let zoom = max(Double(canvas.scrollView.magnification), 0.15)
        let hit = hitTest(layer.elements, x, y, measure: measureTextBox, slop: 10 / zoom)
        if hit >= 0, case .text(let box) = layer.elements[hit], box.kind == .text {
            // Restore the box's style before editing starts, so no redundant restyle runs (K4).
            state.textFont = box.font
            state.setTextSize(box.size)
            state.setTextColor(box.color)
            session = Session(
                page: page, layer: layerIndex, index: hit,
                x: box.matrix.x, y: box.matrix.y, kept: box, wrap: box.wrap, pageRef: pageModel
            )
            show(text: box.text)
            return
        }
        session = Session(
            page: page, layer: layerIndex, index: nil,
            x: x, y: y, kept: nil, wrap: nil, pageRef: pageModel
        )
        show(text: "")
    }

    /// The tests' typing path: the same as the user typing into the open box.
    func setTextForTest(_ text: String) {
        guard isEditing else { return }
        overlay.setText(text)
        relayout()
    }

    func setWrap(_ width: Double) {
        guard isEditing, let canvas, let session,
              let model = canvas.notebook?.model, model.pages.indices.contains(session.page) else { return }
        let page = model.pages[session.page]
        let room = max(state.textSize * 2, page.width - session.x)
        let next = min(room, max(state.textSize * 2, width)).rounded()
        guard next != session.wrap else { return }
        session.wrap = next
        overlay.setWrap(next)
        relayout()
    }

    /// The zoom, scroll or a layout change moved the page: follow it.
    func relayout() {
        guard isEditing, let canvas, let session else { return }
        overlay.place(zoom: canvas.scrollView.magnification, at: documentOrigin(session, canvas: canvas))
        placeWrapHandle()
    }

    func closeWithoutCommit() {
        guard isEditing || session != nil else { return }
        session = nil
        isEditing = false
        overlay.close()
        wrapHandle.isHidden = true
    }

    func commit() {
        guard let canvas, let session else { return }
        let typed = overlay.string
        let wasFirstResponder = overlay.window?.firstResponder === overlay
        self.session = nil
        isEditing = false
        overlay.close()
        wrapHandle.isHidden = true
        // Only take focus back if the box had it: the popover or the colour panel may have it (K4).
        if wasFirstResponder {
            canvas.documentView.window?.makeFirstResponder(canvas.documentView)
        }
        write(typed, session: session, canvas: canvas)
    }

    // MARK: Presentation

    private func show(text: String) {
        guard let canvas, let session else { return }
        isEditing = true
        if overlay.superview !== canvas.documentView {
            canvas.documentView.addSubview(overlay)
            canvas.documentView.addSubview(wrapHandle)
        }
        overlay.layer?.zPosition = 200
        wrapHandle.layer?.zPosition = 201
        let origin = documentOrigin(session, canvas: canvas)
        overlay.present(
            text: text,
            font: state.textFont,
            size: state.textSize,
            color: state.textColor,
            zoom: canvas.scrollView.magnification,
            at: origin,
            wrap: session.wrap
        )
        placeWrapHandle()
        canvas.documentView.window?.makeFirstResponder(overlay)
    }

    /// The box's top-left in `documentView` points. `documentView` is zoom-1 page space.
    private func documentOrigin(_ session: Session, canvas: CanvasViewController) -> NSPoint {
        let frame = canvas.pageFrame(session.page)
        return NSPoint(x: frame.minX + session.x, y: frame.minY + session.y)
    }

    /// Centred on the box's right edge, as tall as the box (at least 24 pt). Sized inversely to
    /// the zoom so it stays a thin pill on screen (K6).
    private func placeWrapHandle() {
        guard isEditing, let canvas else {
            wrapHandle.isHidden = true
            return
        }
        let zoom = canvas.scrollView.magnification
        let scale = max(zoom, 0.15)
        let hitWidth = 20 / scale
        let height = max(24, overlay.boxHeight)
        wrapHandle.frame = NSRect(
            x: overlay.frame.maxX - hitWidth / 2,
            y: overlay.frame.minY,
            width: hitWidth,
            height: height
        )
        wrapHandle.layer?.zPosition = 201
        wrapHandle.show(zoom: zoom)
        wrapHandle.needsLayout = true
    }

    private func restyle() {
        guard isEditing, let canvas else { return }
        overlay.restyle(
            font: state.textFont,
            size: state.textSize,
            color: state.textColor,
            zoom: canvas.scrollView.magnification
        )
        relayout()
    }

    // MARK: Wrap drag

    private func beginWrapDrag(atDocumentX x: CGFloat) {
        guard isEditing, let session else { return }
        wrapStartDocX = x
        wrapStartWidth = session.wrap ?? overlay.boxWidth
    }

    /// Widths are computed in `documentView` points: no division by the zoom, and never against
    /// the handle's own moving frame (K6).
    private func dragWrap(toDocumentX x: CGFloat) {
        guard isEditing else { return }
        setWrap(wrapStartWidth + Double(x - wrapStartDocX))
    }

    private func endWrapDrag() {
        canvas?.documentView.window?.makeFirstResponder(overlay)
    }

    // MARK: Writing

    private func write(_ typed: String, session: Session, canvas: CanvasViewController) {
        guard let model = canvas.notebook?.model,
              model.pages.indices.contains(session.page),
              model.pages[session.page] === session.pageRef,
              !canvas.isReadOnly else { return }
        // TXT-05: a box with a wrap width keeps its lines as newlines (Xournal++ 1.2.x stores no
        // width), so the file renders the same everywhere. The width itself is written only in
        // files that already use it. A justified box in such a file keeps its text as typed.
        let keepWrap = session.wrap != nil && usesWrap(model)
        let justified = session.kept?.justify ?? false
        var typed = typed
        if let wrap = session.wrap, !typed.isEmpty, !(keepWrap && justified) {
            typed = bakeTextWraps(font: state.textFont, size: state.textSize, text: typed, wrap: wrap)
        }
        let wrap = keepWrap ? session.wrap : nil
        // Read-only, or a new box the user never typed in: nothing is written or recorded.
        if session.index == nil, typed.isEmpty { return }
        let beforeRevision = model.pages[session.page].revision
        let oldBox = session.kept.flatMap { elementBox(.text($0), measure: measureTextBox) }
        do {
            let edit: Edit
            let inserted: Element?
            if let index = session.index, let kept = session.kept {
                let next = revisedText(
                    kept, text: typed, font: state.textFont, size: state.textSize, color: state.textColor, wrap: wrap
                )
                if let next, case .text(let box) = next, same(box, kept) { return }
                edit = try replaceElement(
                    model, pageIndex: session.page, layerIndex: session.layer, index: index, next: next
                )
                inserted = next
            } else {
                guard var element = placedText(
                    x: session.x, y: session.y, text: typed,
                    font: state.textFont, size: state.textSize, color: state.textColor
                ) else { return }
                if let wrap, case .text(let box) = element {
                    element = revisedText(
                        box, text: box.text, font: box.font, size: box.size, color: box.color, wrap: wrap
                    ) ?? element
                }
                edit = try insertElements(model, pageIndex: session.page, elements: [element], preferredLayer: session.layer)
                inserted = element
            }
            // The old and new boxes are painted now, before the history step lands (K7).
            var boxes: [Box] = []
            if let oldBox { boxes.append(oldBox) }
            if let inserted, let box = elementBox(inserted, measure: measureTextBox) { boxes.append(box) }
            canvas.repaint(page: session.page, boxes: boxes, fromRevision: beforeRevision)
            canvas.ink?.push([edit])
        } catch {}
    }

    private func same(_ next: TextBox, _ previous: TextBox) -> Bool {
        next.text == previous.text
            && next.font == previous.font
            && next.size == previous.size
            && next.color == previous.color
            && next.matrix == previous.matrix
            && next.wrap == previous.wrap
    }
}
