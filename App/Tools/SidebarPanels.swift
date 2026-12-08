import PDFKit
import UIKit
import XoppCore

/// Page bookmarks (web `src/ui/bookmarks.ts`). A `.kallio` notebook keeps them in its file; any
/// other keeps them outside the `.xopp` in UserDefaults. A bookmark
/// belongs to the page object, so it follows its page through moves and undo; indexes are only
/// written to storage, rewritten on every page change (`save`). A deleted page keeps its entry
/// here (an undo brings it back) but is left out of storage.
final class BookmarkStore {
    static let prefix = "xw-bookmarks:"
    private var labels: [ObjectIdentifier: (page: Page, label: String)] = [:]
    private(set) var key = ""
    private let defaults: UserDefaults
    /// Set for a notebook that stores bookmarks itself: UserDefaults is then not written.
    private var persist: (([String: String]) -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The storage key: the cloud notebook id, else the file name and page count.
    static func key(notebookId: String?, filename: String, count: Int) -> String {
        if let notebookId, !notebookId.isEmpty { return "id:\(notebookId)" }
        return "file:\(filename):\(count)"
    }

    func load(key: String, pages: [Page]) {
        labels.removeAll()
        persist = nil
        self.key = key
        read(key, pages: pages)
    }

    /// Bookmarks by page id, as the notebook stores them; `persist` takes every change.
    func load(labelsByPageId stored: [String: String], pages: [Page], persist: @escaping ([String: String]) -> Void) {
        labels.removeAll()
        key = ""
        self.persist = persist
        for page in pages {
            if let label = stored[page.id] { labels[ObjectIdentifier(page)] = (page, label) }
        }
    }

    func labelsByPageId(pages: [Page]) -> [String: String] {
        var out: [String: String] = [:]
        for page in pages {
            if let label = label(page) { out[page.id] = label }
        }
        return out
    }

    private func read(_ key: String, pages: [Page]) {
        guard let list = defaults.array(forKey: Self.prefix + key) as? [[Any]] else { return }
        for entry in list {
            guard entry.count == 2, let index = (entry[0] as? NSNumber)?.intValue,
                  pages.indices.contains(index) else { continue }
            let page = pages[index]
            if labels[ObjectIdentifier(page)] == nil {
                labels[ObjectIdentifier(page)] = (page, entry[1] as? String ?? "")
            }
        }
    }

    func has(_ page: Page) -> Bool { labels[ObjectIdentifier(page)] != nil }
    func label(_ page: Page) -> String? { labels[ObjectIdentifier(page)]?.label }

    /// Add (with `label`) or, with `label` nil, remove a bookmark, and save.
    func set(_ page: Page, label: String?, pages: [Page]) {
        if let label {
            labels[ObjectIdentifier(page)] = (page, label)
        } else {
            labels.removeValue(forKey: ObjectIdentifier(page))
        }
        save(pages: pages)
    }

    func toggle(_ page: Page, pages: [Page]) {
        set(page, label: has(page) ? nil : "", pages: pages)
    }

    /// Bookmarked page indexes, in page order.
    func indexes(in pages: [Page]) -> [Int] {
        pages.indices.filter { has(pages[$0]) }
    }

    /// Write the current page indexes under `newKey` (default: the current key), moving them off
    /// the old key. A notebook that just got its cloud id first takes in what is stored under it.
    func save(pages: [Page], key newKey: String? = nil) {
        if let persist {
            persist(labelsByPageId(pages: pages))
            return
        }
        let target = newKey ?? key
        if target != key, target.hasPrefix("id:"), !key.hasPrefix("id:") {
            read(target, pages: pages)
        }
        let list: [[Any]] = pages.enumerated().compactMap { index, page in
            guard let label = label(page) else { return nil }
            return [index, label]
        }
        if !key.isEmpty, target != key {
            defaults.removeObject(forKey: Self.prefix + key)
        }
        key = target
        if list.isEmpty {
            defaults.removeObject(forKey: Self.prefix + target)
        } else {
            defaults.set(list, forKey: Self.prefix + target)
        }
    }
}

/// One row of the PDF outline (web `OutlinePanel`), flattened with its depth.
struct OutlineRow {
    let title: String
    let depth: Int
    /// 0-based PDF page the entry points at, or nil (no destination).
    let pdfPage: Int?
    let childCount: Int
    let path: [Int]
}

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
                out.append(OutlineRow(
                    title: child.label?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? child.label! : "Untitled",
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

/// Icon, title, a plain explanation and an optional button: an empty sidebar tab that says what it is for.
final class SidebarEmptyState: UIView {
    var onAction: (() -> Void)?
    private let icon = UIImageView()
    private let title = UILabel()
    let text = UILabel()
    private let button = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        icon.contentMode = .center
        icon.tintColor = BarChrome.muted
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.textColor = BarChrome.ink
        text.font = .systemFont(ofSize: 13)
        text.textColor = BarChrome.muted
        for label in [title, text] {
            label.numberOfLines = 0
            label.textAlignment = .center
        }
        var config = UIButton.Configuration.filled()
        config.baseBackgroundColor = BarChrome.chip
        config.baseForegroundColor = BarChrome.ink
        config.cornerStyle = .medium
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .systemFont(ofSize: 14, weight: .semibold)
            return out
        }
        button.configuration = config
        button.addAction(UIAction { [weak self] _ in self?.onAction?() }, for: .touchUpInside)
        for child in [icon, title, text, button] as [UIView] { addSubview(child) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(icon image: UIImage, title heading: String, text body: String, button label: String? = nil, buttonId: String? = nil) {
        icon.image = image
        title.text = heading
        text.text = body
        button.configuration?.title = label
        button.accessibilityIdentifier = buttonId
        button.isHidden = label == nil
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = max(0, bounds.width - 28)
        let limit = CGSize(width: width, height: .greatestFiniteMagnitude)
        icon.frame = CGRect(x: 14, y: 24, width: width, height: 28)
        let titleHeight = ceil(title.sizeThatFits(limit).height)
        title.frame = CGRect(x: 14, y: icon.frame.maxY + 10, width: width, height: titleHeight)
        let textHeight = ceil(text.sizeThatFits(limit).height)
        text.frame = CGRect(x: 14, y: title.frame.maxY + 8, width: width, height: textHeight)
        let size = button.sizeThatFits(limit)
        let buttonWidth = min(width, ceil(size.width) + 8)
        button.frame = CGRect(x: (bounds.width - buttonWidth) / 2, y: text.frame.maxY + 16, width: buttonWidth, height: 40)
    }
}

/// One heading of the table of contents: indented title on up to two lines, page number at the right.
private final class OutlineCell: UITableViewCell {
    static let pageWidth: CGFloat = 36
    static let chevronWidth: CGFloat = 28
    /// Right of the chevron: narrower than the system's accessory margin, so headings get the room.
    static let trailing: CGFloat = 4
    let title = UILabel()
    let page = UILabel()
    var indent: CGFloat = 8

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        title.numberOfLines = 2
        title.lineBreakMode = .byTruncatingTail
        page.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        page.textColor = BarChrome.muted
        page.textAlignment = .right
        page.adjustsFontSizeToFitWidth = true
        page.minimumScaleFactor = 0.8
        title.isAccessibilityElement = false
        page.isAccessibilityElement = false
        contentView.addSubview(title)
        contentView.addSubview(page)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let chevronX = bounds.width - Self.chevronWidth - Self.trailing
        accessoryView?.frame = CGRect(x: chevronX, y: (bounds.height - 44) / 2, width: Self.chevronWidth, height: 44)
        contentView.frame = CGRect(x: 0, y: 0, width: max(0, chevronX), height: bounds.height)
        let width = contentView.bounds.width
        page.frame = CGRect(x: width - Self.pageWidth - 2, y: 0, width: Self.pageWidth, height: contentView.bounds.height)
        title.frame = CGRect(x: indent, y: 0, width: max(0, page.frame.minX - indent - 4), height: contentView.bounds.height)
    }
}

/// The Contents tab: the PDF's table of contents as a collapsible list.
final class OutlinePanelView: UIView, UITableViewDataSource, UITableViewDelegate {
    var onJump: ((Int) -> Void)?
    /// Resolves a PDF page to a model page (nil: not in this notebook).
    var modelPage: ((Int) -> Int?)?
    /// The rows changed (expanded, collapsed, reloaded).
    var onChanged: (() -> Void)?
    /// The empty state's "Go to Bookmarks".
    var onBookmarks: (() -> Void)?

    static let captionText = "The PDF's own table of contents. Tap a heading to go there."
    private static let source = "Contents come from a PDF's built-in table of contents."
    private static let useBookmarks = "To mark pages yourself, use Bookmarks."

    private let caption = UILabel()
    private let table = UITableView(frame: .zero, style: .plain)
    private let empty = SidebarEmptyState()
    private let missing = UILabel()
    private var document: PDFDocument?
    private var documentURL: URL?
    private var hasPdf = false
    private var open = Set<[Int]>()
    private var current = 0
    private var currentRow: Int?
    /// Each row's page in this notebook (nil: no destination, or not here).
    private var rowPages: [Int?] = []
    private(set) var rows: [OutlineRow] = []

    var currentTitle: String { currentRow.map { rows[$0].title } ?? "" }

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "outline-panel"
        caption.text = Self.captionText
        caption.font = .systemFont(ofSize: 13)
        caption.textColor = BarChrome.muted
        caption.numberOfLines = 0
        caption.accessibilityIdentifier = "outline-caption"
        addSubview(caption)
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.separatorStyle = .none
        table.accessibilityIdentifier = "outline-list"
        table.register(OutlineCell.self, forCellReuseIdentifier: "row")
        addSubview(table)
        empty.text.accessibilityIdentifier = "outline-empty"
        empty.onAction = { [weak self] in self?.onBookmarks?() }
        addSubview(empty)
        missing.text = "That page is not in this notebook."
        missing.font = .systemFont(ofSize: 13)
        missing.textColor = BarChrome.muted
        missing.numberOfLines = 0
        missing.isHidden = true
        addSubview(missing)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// `current`: the page in view, whose section is tinted.
    func load(pdfURL: URL?, current page: Int) {
        hasPdf = pdfURL != nil
        current = page
        if pdfURL != documentURL {
            documentURL = pdfURL
            document = pdfURL.flatMap { PDFDocument(url: $0) }
            open.removeAll()
            missing.isHidden = true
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
        empty.show(icon: ToolbarIcon.contents, title: title, text: text, button: "Go to Bookmarks", buttonId: "outline-go-bookmarks")
        empty.isHidden = !rows.isEmpty
        caption.isHidden = rows.isEmpty
        table.isHidden = rows.isEmpty
        table.reloadData()
        setNeedsLayout()
        onChanged?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        empty.frame = bounds
        let width = max(0, bounds.width - 24)
        let captionHeight = ceil(caption.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        caption.frame = CGRect(x: 12, y: 4, width: width, height: captionHeight)
        let top = caption.frame.maxY + 6
        let missingHeight: CGFloat = missing.isHidden ? 0 : 44
        let resized = table.frame.width != bounds.width
        table.frame = CGRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top - missingHeight))
        missing.frame = CGRect(x: 12, y: bounds.height - missingHeight, width: width, height: missingHeight)
        // Row heights depend on the width.
        if resized { table.reloadData() }
    }

    private static func font(depth: Int) -> UIFont {
        .systemFont(ofSize: 14, weight: depth == 0 ? .semibold : .regular)
    }

    private static func indent(depth: Int) -> CGFloat { 10 + CGFloat(min(depth, 4)) * 10 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        let row = rows[indexPath.row]
        // The page number and the chevron take the right-hand side of the row.
        let room = tableView.bounds.width - Self.indent(depth: row.depth) - OutlineCell.pageWidth - OutlineCell.chevronWidth - OutlineCell.trailing - 6
        let font = Self.font(depth: row.depth)
        let height = (row.title as NSString).boundingRect(
            with: CGSize(width: max(40, room), height: .greatestFiniteMagnitude),
            options: .usesLineFragmentOrigin,
            attributes: [.font: font],
            context: nil
        ).height
        return max(44, ceil(min(height, font.lineHeight * 2)) + 14)
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath) as! OutlineCell
        let row = rows[indexPath.row]
        let number = rowPages[indexPath.row].map { "p. \($0 + 1)" }
        let isCurrent = indexPath.row == currentRow
        cell.indent = Self.indent(depth: row.depth)
        cell.title.text = row.title
        cell.title.font = Self.font(depth: row.depth)
        cell.title.textColor = row.pdfPage == nil ? BarChrome.muted : BarChrome.ink
        cell.page.text = number
        cell.setNeedsLayout()
        cell.backgroundColor = isCurrent ? BarChrome.chip : .clear
        cell.accessibilityLabel = row.title
        cell.accessibilityValue = number
        cell.accessibilityTraits = isCurrent ? [.button, .selected] : .button
        cell.accessibilityIdentifier = "outline-\(row.path.map(String.init).joined(separator: "."))"
        let frame = CGRect(x: 0, y: 0, width: OutlineCell.chevronWidth, height: 44)
        if row.childCount > 0 {
            let button = UIButton(type: .system)
            button.setImage(open.contains(row.path) ? ToolbarIcon.chevronDown : ToolbarIcon.chevronRight, for: .normal)
            button.tintColor = BarChrome.ink
            button.accessibilityLabel = "\(open.contains(row.path) ? "Collapse" : "Expand") \(row.title)"
            button.frame = frame
            button.addAction(UIAction { [weak self] _ in self?.toggle(row.path) }, for: .touchUpInside)
            cell.accessoryView = button
        } else {
            // Keeps the page numbers in one column.
            cell.accessoryView = UIView(frame: frame)
        }
        return cell
    }

    private func toggle(_ path: [Int]) {
        if open.contains(path) { open.remove(path) } else { open.insert(path) }
        reload()
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        let row = rows[indexPath.row]
        guard let pdfPage = row.pdfPage else { return }
        if let index = modelPage?(pdfPage) {
            missing.isHidden = true
            onJump?(index)
        } else {
            missing.isHidden = false
        }
        setNeedsLayout()
    }
}

/// One bookmarked page: thumbnail, "Page 3", its name and a remove button. The whole row jumps.
private final class BookmarkRow: UIView {
    static let height: CGFloat = 78
    let page: Int
    let go = UIButton(type: .custom)
    let thumb = UIImageView()
    private let title = UILabel()
    let field = UITextField()
    let remove = UIButton(type: .system)
    private let paper: CGSize

    init(page: Int, name: String, paper: CGSize, current: Bool) {
        self.page = page
        self.paper = paper
        super.init(frame: .zero)
        accessibilityIdentifier = "bookmark-row-\(page + 1)"
        backgroundColor = current ? BarChrome.chip : .clear
        layer.cornerRadius = 8
        go.accessibilityLabel = "Page \(page + 1)"
        go.accessibilityIdentifier = "bookmark-go-\(page + 1)"
        go.accessibilityTraits = current ? [.button, .selected] : .button
        thumb.backgroundColor = .white
        thumb.contentMode = .scaleAspectFit
        thumb.layer.borderWidth = 1
        thumb.layer.borderColor = BarChrome.line.cgColor
        thumb.accessibilityIdentifier = "bookmark-thumb-\(page + 1)"
        title.text = "Page \(page + 1)"
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textColor = BarChrome.ink
        title.isAccessibilityElement = false
        field.text = name
        field.font = .systemFont(ofSize: 13)
        field.textColor = BarChrome.ink
        field.borderStyle = .none
        field.backgroundColor = BarChrome.pop
        field.layer.cornerRadius = 8
        field.layer.borderWidth = 1
        field.layer.borderColor = BarChrome.line.cgColor
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 8, height: 8))
        field.leftViewMode = .always
        field.attributedPlaceholder = NSAttributedString(string: "Add a name", attributes: [.foregroundColor: BarChrome.muted])
        field.accessibilityLabel = "Name for page \(page + 1)"
        field.accessibilityIdentifier = "bookmark-label-\(page + 1)"
        field.returnKeyType = .done
        field.tag = page
        remove.setImage(ToolbarIcon.close, for: .normal)
        remove.tintColor = BarChrome.muted
        remove.accessibilityLabel = "Remove bookmark from page \(page + 1)"
        remove.accessibilityIdentifier = "bookmark-remove-\(page + 1)"
        for child in [go, thumb, title, field, remove] as [UIView] { addSubview(child) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        go.frame = bounds
        let ratio = paper.width > 0 ? paper.height / paper.width : 1.414
        let thumbHeight = min(Self.height - 10, (48 * ratio).rounded())
        thumb.frame = CGRect(x: 6, y: (bounds.height - thumbHeight) / 2, width: 48, height: thumbHeight)
        let x: CGFloat = 62
        remove.frame = CGRect(x: bounds.width - 40, y: 0, width: 40, height: 38)
        title.frame = CGRect(x: x, y: 8, width: max(0, remove.frame.minX - x), height: 22)
        // Below the middle of the row, so a tap in the middle jumps.
        field.frame = CGRect(x: x, y: 42, width: max(0, bounds.width - x - 6), height: 30)
    }
}

/// The Bookmarks tab: bookmarked pages in page order, each with an optional name.
final class BookmarkPanelView: UIView, UITextFieldDelegate {
    var onJump: ((Int) -> Void)?
    var onToggle: ((Int) -> Void)?
    var onLabel: ((Int, String) -> Void)?
    var imageForPage: ((Int) -> CGImage?)?
    var onNeedImage: ((Int) -> Void)?

    static let emptyText = "Tap the ribbon at the top-right corner of any page to bookmark it. Bookmarked pages show up here."

    private let toggleButton = UIButton(type: .system)
    private let empty = SidebarEmptyState()
    private let scroll = UIScrollView()
    private var rowViews: [BookmarkRow] = []
    private var current = 0

    struct Mark {
        var page: Int
        var name: String
        /// The page's size, for the thumbnail's shape.
        var paper: CGSize
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "bookmark-panel"
        var config = UIButton.Configuration.filled()
        config.baseBackgroundColor = BarChrome.chip
        config.baseForegroundColor = BarChrome.ink
        config.cornerStyle = .medium
        config.imagePadding = 6
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
        config.titleLineBreakMode = .byWordWrapping
        config.titleAlignment = .leading
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .systemFont(ofSize: 14, weight: .semibold)
            return out
        }
        toggleButton.configuration = config
        toggleButton.accessibilityIdentifier = "bookmark-toggle"
        toggleButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.onToggle?(self.current)
        }, for: .touchUpInside)
        addSubview(toggleButton)
        empty.show(icon: ToolbarIcon.bookmark, title: "No bookmarks yet", text: Self.emptyText)
        empty.text.accessibilityIdentifier = "bookmark-empty"
        addSubview(empty)
        addSubview(scroll)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// `marks` in page order.
    func reload(current: Int, currentMarked: Bool, marks: [Mark]) {
        self.current = current
        let title = currentMarked ? "Remove bookmark from page \(current + 1)" : "Bookmark page \(current + 1)"
        toggleButton.configuration?.title = title
        toggleButton.configuration?.image = currentMarked ? ToolbarIcon.bookmarkFilled : ToolbarIcon.bookmark
        let tint = currentMarked ? PageRibbonController.red : BarChrome.ink
        toggleButton.configuration?.imageColorTransformer = UIConfigurationColorTransformer { _ in tint }
        toggleButton.accessibilityLabel = title
        toggleButton.accessibilityValue = currentMarked ? "on" : "off"
        rowViews.forEach { $0.removeFromSuperview() }
        rowViews = marks.map(makeRow)
        rowViews.forEach(scroll.addSubview)
        empty.isHidden = !marks.isEmpty
        scroll.isHidden = marks.isEmpty
        setNeedsLayout()
    }

    func noteImage(_ page: Int) {
        guard let row = rowViews.first(where: { $0.page == page }), let image = imageForPage?(page) else { return }
        row.thumb.image = UIImage(cgImage: image)
    }

    private func makeRow(_ mark: Mark) -> BookmarkRow {
        let index = mark.page
        let row = BookmarkRow(page: index, name: mark.name, paper: mark.paper, current: index == current)
        row.go.addAction(UIAction { [weak self] _ in self?.onJump?(index) }, for: .touchUpInside)
        row.remove.addAction(UIAction { [weak self] _ in self?.onToggle?(index) }, for: .touchUpInside)
        row.field.delegate = self
        if let image = imageForPage?(index) {
            row.thumb.image = UIImage(cgImage: image)
        } else {
            onNeedImage?(index)
        }
        return row
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        onLabel?(textField.tag, textField.text ?? "")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let fit = toggleButton.sizeThatFits(CGSize(width: width - 16, height: .greatestFiniteMagnitude))
        toggleButton.frame = CGRect(x: 8, y: 4, width: width - 16, height: max(44, ceil(fit.height)))
        let top = toggleButton.frame.maxY + 8
        empty.frame = CGRect(x: 0, y: top, width: width, height: max(0, bounds.height - top))
        scroll.frame = empty.frame
        var y: CGFloat = 0
        for row in rowViews {
            row.frame = CGRect(x: 8, y: y, width: width - 16, height: BookmarkRow.height)
            y += BookmarkRow.height + 6
        }
        scroll.contentSize = CGSize(width: width, height: y)
    }
}
