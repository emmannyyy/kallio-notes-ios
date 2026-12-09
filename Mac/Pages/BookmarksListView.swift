import AppKit
import KallioEditor
import XoppCore

/// One bookmarked page: a 48 pt thumbnail, "Page 3", an optional name and a remove button. A click
/// on the row (outside the name field) jumps to the page (PDF-10 §4).
private final class BookmarkPageRow: NSView, NSTextFieldDelegate {
    static let height: CGFloat = 62

    var onJump: (() -> Void)?
    var onRemove: (() -> Void)?
    var onLabel: ((String) -> Void)?

    let page: Int
    private let thumb = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let nameField = NSTextField(string: "")
    private let removeButton = NSButton()
    private let paper: NSSize

    init(page: Int, name: String, paper: NSSize, current: Bool, editable: Bool) {
        self.page = page
        self.paper = paper
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.actions = NoAnimation.actions
        layer?.cornerRadius = 6
        if current {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                layer?.backgroundColor = Palette.accent.withAlphaComponent(0.12).cgColor
            }
        }
        setAccessibilityIdentifier("bookmark-row-\(page + 1)")
        thumb.wantsLayer = true
        thumb.imageScaling = .scaleProportionallyUpOrDown
        thumb.layer?.backgroundColor = NSColor.white.cgColor
        thumb.layer?.borderWidth = 1
        effectiveAppearance.performAsCurrentDrawingAppearance {
            thumb.layer?.borderColor = Palette.line.cgColor
        }
        thumb.layer?.masksToBounds = true
        titleField.stringValue = "Page \(page + 1)"
        titleField.font = .systemFont(ofSize: 12, weight: .semibold)
        titleField.textColor = Palette.ink
        titleField.lineBreakMode = .byTruncatingTail
        nameField.stringValue = name
        nameField.font = .systemFont(ofSize: 11)
        nameField.textColor = Palette.ink
        nameField.focusRingType = .none
        nameField.placeholderString = "Add a name"
        nameField.lineBreakMode = .byTruncatingTail
        nameField.isEditable = editable
        nameField.isEnabled = editable
        nameField.delegate = self
        nameField.setAccessibilityIdentifier("bookmark-label-\(page + 1)")
        nameField.setAccessibilityLabel("Name for page \(page + 1)")
        removeButton.image = KallioIconImage.image(.close, side: 11)
        removeButton.isBordered = false
        removeButton.bezelStyle = .inline
        removeButton.contentTintColor = Palette.muted
        removeButton.isEnabled = editable
        removeButton.alphaValue = editable ? 1 : 0.35
        removeButton.target = self
        removeButton.action = #selector(removed)
        removeButton.toolTip = "Remove bookmark from page \(page + 1)"
        removeButton.setAccessibilityLabel("Remove bookmark from page \(page + 1)")
        removeButton.setAccessibilityIdentifier("bookmark-remove-\(page + 1)")
        for child in [thumb, titleField, nameField, removeButton] as [NSView] { addSubview(child) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    func setImage(_ image: CGImage?) {
        thumb.image = image.map { NSImage(cgImage: $0, size: .zero) }
    }

    override func layout() {
        super.layout()
        let ratio = paper.width > 0 ? paper.height / paper.width : 1.414
        let thumbHeight = min(Self.height - 10, (48 * ratio).rounded())
        thumb.frame = NSRect(x: 6, y: ((bounds.height - thumbHeight) / 2).rounded(), width: 48, height: thumbHeight)
        removeButton.frame = NSRect(x: bounds.width - 24, y: 4, width: 18, height: 18)
        let x: CGFloat = 62
        let available = max(20, bounds.width - x - 26)
        titleField.frame = NSRect(x: x, y: 9, width: available, height: 15)
        nameField.frame = NSRect(x: x, y: 27, width: max(20, bounds.width - x - 6), height: 22)
    }

    override func mouseDown(with event: NSEvent) {
        onJump?()
    }

    @objc private func removed() {
        onRemove?()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        onLabel?(nameField.stringValue)
    }

    func textFieldShouldReturn(_ textField: NSTextField) -> Bool {
        // Ending the edit is what commits the name; the sidebar keeps the keyboard afterwards.
        textField.resignFirstResponder()
        return true
    }
}

/// The Bookmarks tab: bookmarked pages in page order, each with an optional name (PDF-10 §4).
final class BookmarksListView: NSView {
    static let emptyText = "Click the ribbon at the top-right corner of any page to bookmark it. Bookmarked pages show up here."

    var onJump: ((Int) -> Void)?
    /// Add or remove the bookmark of a page (the row's `×`, and the toggle at the top).
    var onToggle: ((Int) -> Void)?
    var onLabel: ((Int, String) -> Void)?
    var imageForPage: ((Int) -> CGImage?)?
    var onNeedImage: ((Int) -> Void)?

    struct Mark {
        var page: Int
        var name: String
        /// The page's size, for the thumbnail's shape.
        var paper: NSSize
    }

    private struct PendingReload {
        let current: Int
        let currentMarked: Bool
        let marks: [Mark]
        let editable: Bool
    }

    private let toggleButton = NSButton()
    private let empty = SidebarEmptyStateView()
    private let scroll = NSScrollView()
    private let rowsView = FlippedView()
    private var rowViews: [BookmarkPageRow] = []
    private var current = 0
    private var editable = true
    private var isReloading = false
    private var pendingReload: PendingReload?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityIdentifier("bookmark-panel")
        toggleButton.bezelStyle = .rounded
        toggleButton.controlSize = .small
        toggleButton.font = .systemFont(ofSize: 11, weight: .semibold)
        toggleButton.imagePosition = .imageLeading
        toggleButton.target = self
        toggleButton.action = #selector(toggled)
        toggleButton.setAccessibilityIdentifier("bookmark-toggle")
        addSubview(toggleButton)
        empty.show(icon: .bookmark, title: "No bookmarks yet", text: Self.emptyText)
        empty.setAccessibilityIdentifier("bookmark-empty")
        addSubview(empty)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = rowsView
        addSubview(scroll)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    /// `marks` in page order.
    func reload(current: Int, currentMarked: Bool, marks: [Mark], editable: Bool) {
        let request = PendingReload(
            current: current,
            currentMarked: currentMarked,
            marks: marks,
            editable: editable
        )
        if isReloading {
            pendingReload = request
            return
        }
        isReloading = true
        defer { isReloading = false }

        var next = request
        while true {
            pendingReload = nil
            let oldRows = rowViews
            rowViews.removeAll()
            oldRows.forEach { $0.removeFromSuperview() }
            rowsView.subviews.forEach { $0.removeFromSuperview() }

            if let queued = pendingReload {
                next = queued
                pendingReload = nil
            }

            self.current = next.current
            self.editable = next.editable
            let title = next.currentMarked
                ? "Remove bookmark from page \(next.current + 1)"
                : "Bookmark page \(next.current + 1)"
            toggleButton.title = title
            toggleButton.image = KallioIconImage.image(
                next.currentMarked ? .bookmarkFilled : .bookmark,
                side: 12,
                color: next.currentMarked ? BookmarkGlyph.red : nil
            )
            toggleButton.contentTintColor = Palette.ink
            toggleButton.toolTip = title
            toggleButton.isEnabled = next.editable
            toggleButton.setAccessibilityLabel(title)
            toggleButton.setAccessibilityValue(next.currentMarked ? "on" : "off")
            rowViews = next.marks.map(makeRow)
            rowViews.forEach(rowsView.addSubview)
            empty.isHidden = !next.marks.isEmpty
            scroll.isHidden = next.marks.isEmpty
            needsLayout = true

            if let again = pendingReload {
                next = again
                continue
            }
            break
        }
    }

    /// A preview landed on the canvas: put it under that page's row.
    func noteImage(page: Int, image: CGImage) {
        rowViews.first { $0.page == page }?.setImage(image)
    }

    private func makeRow(_ mark: Mark) -> BookmarkPageRow {
        let index = mark.page
        let row = BookmarkPageRow(
            page: index,
            name: mark.name,
            paper: mark.paper,
            current: index == current,
            editable: editable
        )
        row.onJump = { [weak self] in self?.onJump?(index) }
        row.onRemove = { [weak self] in
            guard let self, self.editable else { return }
            self.onToggle?(index)
        }
        row.onLabel = { [weak self] label in
            guard let self, self.editable else { return }
            self.onLabel?(index, label)
        }
        if let image = imageForPage?(index) {
            row.setImage(image)
        } else {
            onNeedImage?(index)
        }
        return row
    }

    @objc private func toggled() {
        guard editable else { return }
        onToggle?(current)
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        toggleButton.sizeToFit()
        let fit = toggleButton.frame.size
        toggleButton.frame = NSRect(x: 8, y: 6, width: width - 16, height: max(24, fit.height))
        let top = toggleButton.frame.maxY + 8
        empty.frame = NSRect(x: 0, y: top, width: width, height: max(0, bounds.height - top))
        scroll.frame = empty.frame
        let rowWidth = max(1, scroll.contentSize.width)
        var y: CGFloat = 2
        for row in rowViews {
            row.frame = NSRect(x: 0, y: y, width: rowWidth, height: BookmarkPageRow.height)
            y += BookmarkPageRow.height + 4
        }
        rowsView.frame = NSRect(x: 0, y: 0, width: rowWidth, height: max(y, scroll.contentSize.height))
    }
}
