import AppKit
import KallioEditor
import XoppCore
import XoppRender

/// The on-page text field (card 013): an `NSTextView` built on TextKit 1, so its baselines and
/// line height match `TextPainter` exactly. It lives in `CanvasDocumentView`, which is in zoom-1
/// page points, so the scroll view's magnification zooms it like the page (no transform here).
final class MacTextEditorOverlay: NSTextView, NSTextViewDelegate {
    /// Typed text changed: the controller recomputes the box and moves the wrap handle.
    var onChange: ((String) -> Void)?
    /// Escape or ⌘Return: commit the box.
    var onCommit: (() -> Void)?

    /// The box's width and height in points as it will render.
    var boxWidth: Double { metrics.width }
    var boxHeight: Double { metrics.height }

    private var fontSpec = TextFonts.default
    private var pageSize = TextFonts.defaultSize
    /// The width in points the box wraps at while typing; `nil` keeps each line as typed.
    private(set) var wrap: Double?
    private var metrics = textEditorMetrics(font: TextFonts.default, size: TextFonts.defaultSize, text: " ")
    /// The sub-point gap between the font's ascender and the painter's ceiled ascent.
    private var topGap: CGFloat = 0
    /// The colour of the box's glyphs, used when the storage's attributes are rewritten.
    private var textRgba = black
    /// Guards attribute writes while the storage is being set programmatically.
    private var applying = false
    /// A box's own history: the document has none, and ink has its own, so ⌘Z stays local.
    private let localUndo = UndoManager()

    init() {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(
            size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        )
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        container.lineFragmentPadding = 0
        container.lineBreakMode = .byClipping
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        super.init(frame: .zero, textContainer: container)

        isHidden = true
        isEditable = true
        isSelectable = true
        isRichText = false
        importsGraphics = false
        usesFontPanel = false
        allowsUndo = true
        drawsBackground = true
        backgroundColor = NSColor.white.withAlphaComponent(0.92)
        // Paper stays white in dark mode; a light appearance keeps selection highlights readable.
        appearance = NSAppearance(named: .aqua)
        textContainerInset = .zero
        textContainer?.lineFragmentPadding = 0
        isHorizontallyResizable = false
        isVerticallyResizable = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticTextCompletionEnabled = false
        isContinuousSpellCheckingEnabled = false
        delegate = self
        wantsLayer = true
        layer?.zPosition = 200
        layer?.cornerRadius = 2
        layer?.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Undo

    /// A private history, so ⌘Z inside the box never reaches the canvas' ink history.
    override var undoManager: UndoManager? { localUndo }

    @objc func undo(_ sender: Any?) { localUndo.undo() }
    @objc func redo(_ sender: Any?) { localUndo.redo() }

    // MARK: Presentation

    func present(text: String, font: String, size: Double, color: Rgba, zoom: CGFloat, at origin: NSPoint, wrap: Double? = nil) {
        fontSpec = font
        pageSize = size
        self.wrap = wrap
        applyWrapMode()
        metrics = textEditorMetrics(font: font, size: size, text: text, wrap: wrap)
        textRgba = color
        apply(text: text, color: color)
        textColor = Self.nsColor(color)
        insertionPointColor = Self.nsColor(color)
        isHidden = false
        // Pages are added to `documentView`'s layer after `attachInput`: stay above them (K2).
        layer?.zPosition = 200
        place(zoom: zoom, at: origin)
        localUndo.removeAllActions()
        window?.makeFirstResponder(self)
    }

    /// Moves and resizes the field to the metrics just computed. No transform: `documentView`
    /// coordinates are page points and the scroll view zooms them.
    func place(zoom: CGFloat, at origin: NSPoint) {
        let width = metrics.width + 8
        let height = metrics.height + Double(topGap) + 4
        frame = NSRect(x: origin.x, y: origin.y, width: width, height: height)
        let scale = max(zoom, 0.15)
        layer?.borderWidth = 1 / scale
        layer?.borderColor = accentColor
    }

    /// TXT-05: wrap at `width` points from now on (live, while the handle is dragged).
    func setWrap(_ width: Double?) {
        wrap = width
        applyWrapMode()
        metrics = textEditorMetrics(font: fontSpec, size: pageSize, text: string, wrap: width)
        applyMetricsAndAttributes()
    }

    /// A change of face, size or colour while editing: attributes and metrics in place, keeping
    /// the selection and the undo history. Never takes first responder back (K4).
    func restyle(font: String, size: Double, color: Rgba, zoom: CGFloat) {
        fontSpec = font
        pageSize = size
        metrics = textEditorMetrics(font: font, size: size, text: string, wrap: wrap)
        textRgba = color
        textColor = Self.nsColor(color)
        insertionPointColor = Self.nsColor(color)
        applyMetricsAndAttributes()
        layer?.borderWidth = 1 / max(zoom, 0.15)
        layer?.borderColor = accentColor
    }

    /// Test / programmatic entry: the same path typing takes.
    func setText(_ text: String) {
        applying = true
        string = text
        applying = false
        metrics = textEditorMetrics(font: fontSpec, size: pageSize, text: text, wrap: wrap)
        applyMetricsAndAttributes()
        onChange?(text)
    }

    func close() {
        isHidden = true
        applying = true
        string = ""
        applying = false
        localUndo.removeAllActions()
    }

    // MARK: TextKit

    override var textContainerOrigin: NSPoint {
        NSPoint(x: 0, y: topGap)
    }

    /// A wrapped box wraps at its width; an unwrapped one keeps each line as typed.
    private func applyWrapMode() {
        guard let container = textContainer else { return }
        if let wrap {
            container.lineBreakMode = .byWordWrapping
            // A hair of slack so a line that fits exactly is not pushed down by rounding.
            container.size = NSSize(width: wrap + 0.5, height: CGFloat.greatestFiniteMagnitude)
        } else {
            container.lineBreakMode = .byClipping
            container.size = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    private func apply(text: String, color: Rgba) {
        applying = true
        textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attributes(color)))
        typingAttributes = attributes(color)
        selectedRange = NSRange(location: (text as NSString).length, length: 0)
        applying = false
    }

    /// Re-reads the font gap from the metrics, then rewrites every glyph's attributes in place.
    private func applyMetricsAndAttributes() {
        let color = textRgba
        let range = selectedRange
        applying = true
        textStorage?.beginEditing()
        textStorage?.setAttributes(
            attributes(color),
            range: NSRange(location: 0, length: textStorage?.length ?? 0)
        )
        textStorage?.endEditing()
        typingAttributes = attributes(color)
        selectedRange = range
        applying = false
    }

    /// First baseline at `ceil(ascent)`, later lines `lineHeight` apart, matching `TextPainter`.
    /// The top gap is the sub-point difference; `lineSpacing` makes up any line-height difference.
    private func attributes(_ color: Rgba) -> [NSAttributedString.Key: Any] {
        let font = NSFont(name: metrics.postScriptName, size: pageSize) ?? NSFont.systemFont(ofSize: pageSize)
        topGap = CGFloat(max(0, metrics.ascent - Double(font.ascender)))
        let paragraph = NSMutableParagraphStyle()
        let extra = metrics.lineHeight - Double(layoutManager?.defaultLineHeight(for: font) ?? font.ascender - font.descender)
        paragraph.lineSpacing = extra > 0.05 ? CGFloat(extra) : 0
        paragraph.paragraphSpacing = 0
        paragraph.lineBreakMode = wrap != nil ? .byWordWrapping : .byClipping
        return [
            .font: font,
            .foregroundColor: Self.nsColor(color),
            .paragraphStyle: paragraph,
        ]
    }

    private static func nsColor(_ color: Rgba) -> NSColor {
        NSColor(
            srgbRed: CGFloat(color.r) / 255,
            green: CGFloat(color.g) / 255,
            blue: CGFloat(color.b) / 255,
            alpha: 1
        )
    }

    private var accentColor: CGColor {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return KallioPalette.accent.cgColor(dark: isDark)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        layer?.borderColor = accentColor
    }

    // MARK: Typing

    func textDidChange(_ notification: Notification) {
        guard !applying else { return }
        let raw = string
        metrics = textEditorMetrics(font: fontSpec, size: pageSize, text: raw, wrap: wrap)
        // An IME's marked text is still composing: recompute sizes but leave its attributes alone.
        if !hasMarkedText(), let storage = textStorage {
            let range = selectedRange
            let paint = textRgba
            applying = true
            storage.beginEditing()
            storage.setAttributes(
                attributes(paint),
                range: NSRange(location: 0, length: storage.length)
            )
            storage.endEditing()
            typingAttributes = attributes(paint)
            selectedRange = range
            applying = false
        }
        onChange?(raw)
    }

    // MARK: Keys

    /// Escape commits (TXT-01); the default would beep.
    override func cancelOperation(_ sender: Any?) {
        onCommit?()
    }

    override func keyDown(with event: NSEvent) {
        // ⌘Return commits; plain Return inserts a newline.
        if event.keyCode == 36, event.modifierFlags.contains(.command) {
            onCommit?()
            return
        }
        super.keyDown(with: event)
    }
}

/// TXT-05: the handle on the open text box's right edge. Dragging it sets the width the text
/// wraps at. The hit area and the pill scale inversely with the zoom, so they stay the same
/// size on screen at any magnification.
final class MacTextWrapHandle: NSView {
    /// Drag started, with the pointer's x in `documentView` coordinates.
    var onDragBegan: ((CGFloat) -> Void)?
    var onDragged: ((CGFloat) -> Void)?
    var onDragEnded: (() -> Void)?

    private let pill = CALayer()
    private var zoom: CGFloat = 1

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        isHidden = true
        layer?.zPosition = 201
        layer?.actions = NoAnimation.actions
        pill.actions = NoAnimation.actions
        pill.borderColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        layer?.addSublayer(pill)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { false }
    override var isFlipped: Bool { true }

    /// The zoom decides how the pill is scaled so it looks the same at any magnification.
    func show(zoom: CGFloat) {
        self.zoom = max(zoom, 0.15)
        isHidden = false
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        pill.backgroundColor = KallioPalette.accent.cgColor(dark: isDark)
        layer?.actions = NoAnimation.actions
        pill.actions = NoAnimation.actions
        needsLayout = true
        window?.invalidateCursorRects(for: self)
    }

    override func layout() {
        super.layout()
        let scale = max(zoom, 0.15)
        let width = 6 / scale
        let height = min(max(bounds.height - 8 / scale, 14 / scale), 30 / scale)
        pill.cornerRadius = 3 / scale
        pill.borderWidth = 1.5 / scale
        pill.frame = NSRect(
            x: bounds.midX - width / 2,
            y: bounds.midY - height / 2,
            width: width,
            height: height
        )
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        pill.backgroundColor = KallioPalette.accent.cgColor(dark: isDark)
    }

    override func mouseDown(with event: NSEvent) {
        guard let host = superview else { return }
        onDragBegan?(host.convert(event.locationInWindow, from: nil).x)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let host = superview else { return }
        onDragged?(host.convert(event.locationInWindow, from: nil).x)
    }

    override func mouseUp(with event: NSEvent) {
        onDragEnded?()
    }
}
