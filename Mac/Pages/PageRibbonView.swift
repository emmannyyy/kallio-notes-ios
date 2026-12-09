import AppKit
import KallioEditor
import XoppCore

/// How a bookmark ribbon looks: filled in bookmark red when the page is bookmarked, a quiet
/// outlined ribbon when it is not. The paper under a page is always white, so the red does not
/// follow the light/dark appearance (PDF-10, `specs/outline-bookmarks.md` §1).
enum BookmarkGlyph {
    /// The classic bookmark colour, `#c43737`.
    static let red = NSColor(srgbRed: 0xc4 / 255, green: 0x37 / 255, blue: 0x37 / 255, alpha: 1)
    /// `muted` of the light theme: visible on white paper without shouting.
    static let quiet = NSColor(srgbRed: 0x4f / 255, green: 0x56 / 255, blue: 0x6a / 255, alpha: 1)

    /// Draws the ribbon glyph in `rect`. The icon paths are y-down, so call this from a flipped
    /// view or a flipped drawing context.
    static func draw(in rect: NSRect, filled: Bool, shadowed: Bool = true) {
        let path = NSBezierPath(cgPath: KallioIcon.bookmark.path(in: rect))
        path.lineWidth = max(1, KallioIcon.lineWidth(forSide: rect.width))
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        if shadowed {
            // A faint white edge keeps the outline visible on a dark scan or PDF.
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.white.withAlphaComponent(0.9)
            shadow.shadowBlurRadius = 2
            shadow.shadowOffset = .zero
            shadow.set()
        }
        if filled {
            red.setFill()
            path.fill()
            red.setStroke()
            path.stroke()
        } else {
            quiet.withAlphaComponent(0.45).setStroke()
            path.stroke()
        }
    }
}

/// The on-page bookmark ribbon for every visible page (PDF-10). Screen space, viewport-sized,
/// drawn under the wet ink and the selection chrome, and never part of the page: it is not saved,
/// exported, printed or thumbnailed.
///
/// The view itself takes no clicks: AppKit's `hitTest(_:)` has no event, so it could not tell a
/// tablet pen from a mouse. `PageRibbonInputHandler` does the hit-testing with the event in hand,
/// and lets every pencil stroke through.
final class PageRibbonOverlayView: NSView {
    /// The 44 pt targets, in this view's coordinates, by page index.
    private(set) var targets: [Int: Box] = [:]
    /// The bookmarked pages the ribbons are drawn for.
    private var marked: Set<Int> = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        clipsToBounds = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        // Move with the scroll: no cross-fade of the ribbons.
        layer?.actions = NoAnimation.actions
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    /// A ribbon is never a hit target for AppKit.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(targets: [Int: Box], marked: Set<Int>) {
        guard targets != self.targets || marked != self.marked else { return }
        self.targets = targets
        self.marked = marked
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let inset = (PageRibbon.targetSize - PageRibbon.glyphSize) / 2
        for (page, box) in targets {
            let glyph = NSRect(
                x: box.minX + inset,
                y: box.minY + inset,
                width: PageRibbon.glyphSize,
                height: PageRibbon.glyphSize
            )
            guard glyph.intersects(dirtyRect) else { continue }
            BookmarkGlyph.draw(in: glyph, filled: marked.contains(page))
        }
    }
}

/// The mouse and trackpad side of the ribbons. It is the first input handler, so a click on a
/// ribbon never reaches the tools; a pencil or eraser press returns `false` and draws straight
/// through, exactly as if the ribbon were not there.
final class PageRibbonInputHandler: CanvasInputHandler {
    private weak var canvas: CanvasViewController?
    private var page: Int?
    private var start = Pt(x: 0, y: 0)

    init(canvas: CanvasViewController) {
        self.canvas = canvas
    }

    func mouseDown(_ event: NSEvent) -> Bool {
        page = nil
        guard let canvas, let overlay = canvas.ribbonOverlay else { return false }
        let pointer = InkEventMapping.pointer(
            subtype: event.subtype,
            proximityDevice: canvas.ink?.proximityDevice
        )
        let contact: PageRibbon.Contact
        switch pointer {
        case .pen, .eraser: contact = .pencil
        case .mouse: contact = .pointer
        }
        let point = overlay.convert(event.locationInWindow, from: nil)
        let spot = Pt(x: Double(point.x), y: Double(point.y))
        guard let hit = PageRibbon.hit(contact, at: spot, targets: overlay.targets) else { return false }
        page = hit
        start = spot
        return true
    }

    func mouseDragged(_ event: NSEvent) {}

    func mouseUp(_ event: NSEvent) {
        guard let page, let canvas, let overlay = canvas.ribbonOverlay else {
            self.page = nil
            return
        }
        self.page = nil
        let point = overlay.convert(event.locationInWindow, from: nil)
        let end = Pt(x: Double(point.x), y: Double(point.y))
        guard PageRibbon.isTap(from: start, to: end) else { return }
        canvas.toggleBookmark(page, announce: true)
    }

    func cancel() {
        page = nil
    }
}

/// The filled ribbon hanging from a bookmarked thumbnail's top-right corner (PDF-10 §3).
final class BookmarkBadgeView: NSView {
    static let side: CGFloat = 16

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.actions = NoAnimation.actions
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        BookmarkGlyph.draw(in: bounds.insetBy(dx: 1, dy: 2), filled: true)
    }
}

/// "Page 3 bookmarked" at the bottom of the canvas for a moment (PDF-10). Never takes a click.
final class MacBookmarkToast: NSView {
    static let seconds: TimeInterval = 1.5
    static let height: CGFloat = 32

    private let label = NSTextField(labelWithString: "")
    private var dismiss: DispatchWorkItem?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        isHidden = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.actions = NoAnimation.actions
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        // A dynamic colour only resolves against the current appearance while drawing.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = Palette.ink.cgColor
            layer?.cornerRadius = Self.height / 2
        }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            label.textColor = Palette.bar
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    var text: String { isHidden ? "" : label.stringValue }

    /// Shows `message` over the bottom of `host`'s bounds, and hides itself after 1.5 s.
    func show(_ message: String, in host: NSView) {
        label.stringValue = message
        layer?.masksToBounds = true
        let width = min(host.bounds.width - 32, ceil(label.intrinsicContentSize.width) + 32)
        frame = NSRect(
            x: ((host.bounds.width - width) / 2).rounded(),
            y: host.bounds.minY + 16,
            width: width,
            height: Self.height
        )
        let textHeight = min(Self.height, ceil(label.intrinsicContentSize.height))
        label.frame = NSRect(
            x: 12,
            y: ((bounds.height - textHeight) / 2).rounded(),
            width: max(0, bounds.width - 24),
            height: textHeight
        )
        isHidden = false
        alphaValue = 1
        needsDisplay = true
        dismiss?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                self.animator().alphaValue = 0
            } completionHandler: { [weak self] in
                guard let self, self.alphaValue == 0 else { return }
                self.isHidden = true
            }
        }
        dismiss = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.seconds, execute: item)
    }
}
