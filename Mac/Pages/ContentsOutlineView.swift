import AppKit
import KallioEditor
import PDFKit
import XoppCore

/// One row of the PDF outline, flattened with its depth (ported from the iPad's `PdfOutline`).
struct OutlineRow: Equatable {
    let title: String
    let depth: Int
    /// 0-based PDF page the entry points at, or nil (no destination).
    let pdfPage: Int?
    let childCount: Int
    let path: [Int]
}

/// The PDF's own table of contents, read from PDFKit. `OutlineSection` (XoppCore) then says which
/// row holds the page in view.
enum PdfOutline {
    /// The outline tree's rows, children shown only under expanded entries (`open` holds paths).
    static func rows(_ document: PDFDocument?, open: Set<[Int]>) -> [OutlineRow] {
        guard let document, let root = document.outlineRoot else { return [] }
        var out: [OutlineRow] = []
        func walk(_ node: PDFOutline, depth: Int, path: [Int]) {
            for index in 0..<node.numberOfChildren {
                guard let child = node.child(at: index) else { continue }
                let here = path + [index]
                var page: Int?
                if let target = child.destination?.page {
                    page = document.index(for: target)
                } else if let action = child.action as? PDFActionGoTo, let target = action.destination.page {
                    page = document.index(for: target)
                }
                let label = child.label?.trimmingCharacters(in: .whitespacesAndNewlines)
                out.append(OutlineRow(
                    title: label?.isEmpty == false ? label! : "Untitled",
                    depth: depth,
                    pdfPage: page,
                    childCount: child.numberOfChildren,
                    path: here
                ))
                if child.numberOfChildren > 0, open.contains(here) {
                    walk(child, depth: depth + 1, path: here)
                }
            }
        }
        walk(root, depth: 0, path: [])
        return out
    }

    /// The first model page whose background is PDF page `pdfPage`, or nil.
    static func modelPage(_ pages: [Page], pdfPage: Int) -> Int? {
        pages.firstIndex { page in
            if case .pdf(let index, _, _) = page.background { return index == pdfPage }
            return false
        }
    }
}

/// A flipped container: sidebar rows are laid out from their top edge.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// One heading of the table of contents: an indented title (up to two lines), the page number at
/// the right and, for a heading with children, a disclosure chevron.
private final class OutlineRowView: NSView {
    static let pageWidth: CGFloat = 32
    static let chevronWidth: CGFloat = 20
    static let trailing: CGFloat = 4

    var onJump: (() -> Void)?
    var onToggle: (() -> Void)?

    private let titleField = NSTextField(labelWithString: "")
    private let pageField = NSTextField(labelWithString: "")
    private let chevron = NSButton()
    private let indent: CGFloat
    private let hasChevron: Bool

    init(row: OutlineRow, open: Bool, current: Bool, reachable: Bool) {
        indent = 8 + CGFloat(min(row.depth, 4)) * 10
        hasChevron = row.childCount > 0
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.actions = NoAnimation.actions
        layer?.cornerRadius = 5
        if current {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                layer?.backgroundColor = Palette.accent.withAlphaComponent(0.12).cgColor
            }
        }
        titleField.stringValue = row.title
        titleField.font = .systemFont(ofSize: 12, weight: row.depth == 0 ? .semibold : .regular)
        titleField.textColor = reachable ? Palette.ink : Palette.muted
        titleField.lineBreakMode = .byTruncatingTail
        titleField.maximumNumberOfLines = 2
        pageField.stringValue = row.pdfPage.map { "p. \($0 + 1)" } ?? ""
        pageField.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        pageField.textColor = Palette.muted
        pageField.alignment = .right
        addSubview(titleField)
        addSubview(pageField)
        if hasChevron {
            chevron.image = KallioIconImage.image(open ? .chevronDown : .chevronRight, side: 12)
            chevron.isBordered = false
            chevron.bezelStyle = .inline
            chevron.target = self
            chevron.action = #selector(toggled)
            chevron.toolTip = open ? "Collapse" : "Expand"
            chevron.setAccessibilityLabel("\(open ? "Collapse" : "Expand") \(row.title)")
            addSubview(chevron)
        }
        setAccessibilityIdentifier("outline-\(row.path.map(String.init).joined(separator: "."))")
        setAccessibilityLabel(row.title)
        setAccessibilityValue(pageField.stringValue)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    static func height(title: String, depth: Int, width: CGFloat) -> CGFloat {
        let indent = 8 + CGFloat(min(depth, 4)) * 10
        let room = max(40, width - indent - pageWidth - chevronWidth - trailing - 6)
        let font = NSFont.systemFont(ofSize: 12)
        let rect = (title as NSString).boundingRect(
            with: NSSize(width: room, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin],
            attributes: [.font: font]
        )
        let lineHeight = font.ascender - font.descender
        return max(28, min(ceil(rect.height), ceil(lineHeight) * 2) + 10)
    }

    override func layout() {
        super.layout()
        chevron.frame = NSRect(x: 2, y: 0, width: Self.chevronWidth, height: Self.chevronWidth)
        chevron.sizeToFit()
        chevron.frame = NSRect(
            x: 2,
            y: ((bounds.height - chevron.frame.height) / 2).rounded(),
            width: max(Self.chevronWidth, chevron.frame.width),
            height: chevron.frame.height
        )
        pageField.frame = NSRect(
            x: bounds.width - Self.pageWidth - Self.trailing - 2,
            y: ((bounds.height - 14) / 2).rounded(),
            width: Self.pageWidth,
            height: 14
        )
        let titleX = Self.chevronWidth + indent - 8
        let titleWidth = max(20, pageField.frame.minX - titleX - 4)
        let lineHeight = ceil(titleField.font?.boundingRectForFont.height ?? 14)
        let height = min(bounds.height, lineHeight * 2 + 2)
        titleField.frame = NSRect(
            x: titleX,
            y: ((bounds.height - height) / 2).rounded(),
            width: titleWidth,
            height: height
        )
    }

    override func mouseDown(with event: NSEvent) {
        onJump?()
    }

    @objc private func toggled() {
        onToggle?()
    }
}

/// The Contents tab: the PDF's own table of contents as a collapsible list (PDF-09).
final class ContentsOutlineView: NSView {
    static let captionText = "The PDF's own table of contents. Click a heading to go there."

    var onJump: ((Int) -> Void)?
    /// The empty state's "Go to Bookmarks".
    var onBookmarks: (() -> Void)?
    /// The rows changed (expanded, collapsed, reloaded).
    var onChanged: (() -> Void)?
    /// Resolves a PDF page to a model page (nil: not in this notebook).
    var modelPage: ((Int) -> Int?)?

    private static let source = "Contents come from a PDF's built-in table of contents."
    private static let useBookmarks = "To mark pages yourself, use Bookmarks."

    private let captionLabel = NSTextField(labelWithString: ContentsOutlineView.captionText)
    private let scroll = NSScrollView()
    private let rowsView = FlippedView()
    private let empty = SidebarEmptyStateView()
    private var document: PDFDocument?
    private var documentURL: URL?
    private var hasPdf = false
    private var open = Set<[Int]>()
    private var current = 0
    private var currentRow: Int?
    /// Each row's page in this notebook (nil: no destination, or not here).
    private var rowPages: [Int?] = []
    private(set) var rows: [OutlineRow] = []
    private var rowViews: [OutlineRowView] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityIdentifier("outline-panel")
        captionLabel.font = .systemFont(ofSize: 11)
        captionLabel.textColor = Palette.muted
        captionLabel.lineBreakMode = .byWordWrapping
        captionLabel.maximumNumberOfLines = 0
        captionLabel.setAccessibilityIdentifier("outline-caption")
        addSubview(captionLabel)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = rowsView
        scroll.setAccessibilityIdentifier("outline-list")
        addSubview(scroll)
        empty.onAction = { [weak self] in self?.onBookmarks?() }
        empty.setAccessibilityIdentifier("outline-empty")
        addSubview(empty)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    /// `current`: the page in view, whose section is tinted.
    func load(pdfURL: URL?, current page: Int) {
        hasPdf = pdfURL != nil
        current = page
        if pdfURL != documentURL {
            documentURL = pdfURL
            document = pdfURL.flatMap { PDFDocument(url: $0) }
            open.removeAll()
        }
        reload()
    }

    func reload() {
        rows = PdfOutline.rows(document, open: open)
        rowPages = rows.map { row in row.pdfPage.flatMap { modelPage?($0) } }
        currentRow = OutlineSection.row(pages: rowPages, current: current)
        let title = hasPdf ? "This PDF has no table of contents" : "No contents"
        let text = hasPdf
            ? "\(Self.source) \(Self.useBookmarks)"
            : "\(Self.source) This notebook has no PDF. \(Self.useBookmarks)"
        empty.show(icon: .contents, title: title, text: text, button: "Go to Bookmarks")
        empty.isHidden = !rows.isEmpty
        captionLabel.isHidden = rows.isEmpty
        scroll.isHidden = rows.isEmpty
        rebuildRows()
        needsLayout = true
        onChanged?()
    }

    private func toggle(_ path: [Int]) {
        if open.contains(path) {
            open.remove(path)
        } else {
            open.insert(path)
        }
        reload()
    }

    private func rebuildRows() {
        rowViews.forEach { $0.removeFromSuperview() }
        rowViews = rows.enumerated().map { index, row in
            let view = OutlineRowView(
                row: row,
                open: open.contains(row.path),
                current: index == currentRow,
                reachable: rowPages[index] != nil
            )
            let path = row.path
            let target = rowPages[index]
            view.onJump = { [weak self] in
                guard let self, let target else { return }
                self.onJump?(target)
            }
            view.onToggle = { [weak self] in self?.toggle(path) }
            rowsView.addSubview(view)
            return view
        }
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        let textWidth = max(0, width - 24)
        let captionHeight = Self.height(of: Self.captionText, width: textWidth)
        captionLabel.frame = NSRect(x: 12, y: 8, width: textWidth, height: captionHeight)
        let top = captionLabel.frame.maxY + 6
        empty.frame = NSRect(x: 0, y: top, width: width, height: max(0, bounds.height - top))
        scroll.frame = NSRect(x: 0, y: top, width: width, height: max(0, bounds.height - top))
        let rowWidth = scroll.contentSize.width
        var y: CGFloat = 2
        for (index, view) in rowViews.enumerated() {
            let height = OutlineRowView.height(title: rows[index].title, depth: rows[index].depth, width: rowWidth)
            view.frame = NSRect(x: 0, y: y, width: rowWidth, height: height)
            y += height + 1
        }
        rowsView.frame = NSRect(x: 0, y: 0, width: rowWidth, height: max(y, scroll.contentSize.height))
    }

    private static func height(of text: String, width: CGFloat) -> CGFloat {
        let rect = (text as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin],
            attributes: [.font: NSFont.systemFont(ofSize: 11)]
        )
        return ceil(rect.height) + 2
    }
}
