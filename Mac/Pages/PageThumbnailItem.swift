import AppKit

/// The page box inside a thumbnail item: white paper with a 1 pt `line` border, or a 2 pt
/// `accent` outline for the page the canvas is on. The colours are resolved while drawing so
/// they follow light and dark (card 007 I2).
final class PageThumbnailBox: NSView {
    var borderTint: NSColor = Palette.line {
        didSet { needsDisplay = true }
    }
    var borderThickness: CGFloat = 1 {
        didSet { needsDisplay = true }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.actions = [
            "borderColor": NSNull(),
            "borderWidth": NSNull(),
            "backgroundColor": NSNull(),
        ]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.white.cgColor
            layer?.borderColor = borderTint.cgColor
            layer?.borderWidth = borderThickness
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// The page image itself, drawn from the canvas' cached preview.
final class PageThumbnailImageView: NSView {
    var image: CGImage? {
        didSet { needsDisplay = true }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.actions = ["contents": NSNull()]
        layer?.contentsGravity = .resize
        layer?.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.contents = image
    }
}

/// One page in the Pages sidebar: a 120 pt thumbnail with the page number under it (card 007
/// rule 4, I6). The current page's outline is independent of the selection.
final class PageThumbnailItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("PageThumbnailItem")
    static let width: CGFloat = 120
    static let numberHeight: CGFloat = 18

    private let box = PageThumbnailBox()
    private let previewView = PageThumbnailImageView()
    private let numberLabel = NSTextField(labelWithString: "")
    private(set) var pageIndex = -1

    override func loadView() {
        let root = NSView(frame: NSRect(
            x: 0,
            y: 0,
            width: Self.width,
            height: Self.width * 1.414 + Self.numberHeight
        ))
        box.addSubview(previewView)
        root.addSubview(box)
        numberLabel.font = .systemFont(ofSize: 11)
        numberLabel.textColor = Palette.muted
        numberLabel.alignment = .center
        numberLabel.lineBreakMode = .byTruncatingTail
        root.addSubview(numberLabel)
        view = root
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        layoutParts()
    }

    private func layoutParts() {
        let thumbnailHeight = max(0, view.bounds.height - Self.numberHeight)
        box.frame = NSRect(x: 0, y: Self.numberHeight, width: view.bounds.width, height: thumbnailHeight)
        previewView.frame = box.bounds
        numberLabel.frame = NSRect(x: 0, y: 0, width: view.bounds.width, height: Self.numberHeight)
    }

    /// Page numbers are 1-based for the reader.
    func configure(page: Int, current: Bool, thumbnail: CGImage?) {
        loadViewIfNeeded()
        pageIndex = page
        numberLabel.stringValue = "\(page + 1)"
        setCurrent(current)
        setThumbnail(thumbnail, for: page)
        updateSelection()
        view.needsLayout = true
        layoutParts()
    }

    func setCurrent(_ current: Bool) {
        box.borderTint = current ? Palette.accent : Palette.line
        box.borderThickness = current ? 2 : 1
    }

    /// An async render lands later; it only shows when the item still stands for that page.
    func setThumbnail(_ image: CGImage?, for page: Int) {
        guard page == pageIndex, page >= 0 else { return }
        previewView.image = image
    }

    func clearThumbnail() {
        previewView.image = nil
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        pageIndex = -1
        previewView.image = nil
        numberLabel.stringValue = ""
    }

    /// Selection (for delete/move/drag) tints the page number; the page the canvas is on keeps
    /// the 2 pt outline, so the two states never look alike.
    override var isSelected: Bool {
        didSet { updateSelection() }
    }

    private func updateSelection() {
        numberLabel.textColor = isSelected ? Palette.accent : Palette.muted
    }
}
