import PDFKit
import UIKit
import XoppCore

/// Page bookmarks (web `src/ui/bookmarks.ts`), kept outside the .xopp in UserDefaults. A bookmark
/// belongs to the page object, so it follows its page through moves and undo; indexes are only
/// written to storage, rewritten on every page change (`save`). A deleted page keeps its entry
/// here (an undo brings it back) but is left out of storage.
final class BookmarkStore {
    static let prefix = "xw-bookmarks:"
    private var labels: [ObjectIdentifier: (page: Page, label: String)] = [:]
    private(set) var key = ""
    private let defaults: UserDefaults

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
        self.key = key
        read(key, pages: pages)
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

/// The Outline tab: the PDF's table of contents as a collapsible list.
final class OutlinePanelView: UIView, UITableViewDataSource, UITableViewDelegate {
    var onJump: ((Int) -> Void)?
    /// Resolves a PDF page to a model page (nil: not in this notebook).
    var modelPage: ((Int) -> Int?)?
    /// The rows changed (expanded, collapsed, reloaded).
    var onChanged: (() -> Void)?

    private let table = UITableView(frame: .zero, style: .plain)
    private let empty = UILabel()
    private let missing = UILabel()
    private var document: PDFDocument?
    private var documentURL: URL?
    private var hasPdf = false
    private var open = Set<[Int]>()
    private(set) var rows: [OutlineRow] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "outline-panel"
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 44
        table.separatorStyle = .none
        table.accessibilityIdentifier = "outline-list"
        table.register(UITableViewCell.self, forCellReuseIdentifier: "row")
        addSubview(table)
        for label in [empty, missing] {
            label.font = .systemFont(ofSize: 14)
            label.textColor = BarChrome.muted
            label.numberOfLines = 0
            addSubview(label)
        }
        empty.accessibilityIdentifier = "outline-empty"
        missing.text = "That page is not in this notebook."
        missing.isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func load(pdfURL: URL?) {
        hasPdf = pdfURL != nil
        if pdfURL != documentURL {
            documentURL = pdfURL
            document = pdfURL.flatMap { PDFDocument(url: $0) }
            open.removeAll()
        }
        reload()
    }

    func reload() {
        rows = PdfOutline.rows(document, open: open)
        empty.text = hasPdf ? "This PDF has no outline." : "Only PDFs have an outline."
        empty.isHidden = !rows.isEmpty
        table.reloadData()
        setNeedsLayout()
        onChanged?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        empty.frame = CGRect(x: 12, y: 8, width: bounds.width - 24, height: 44)
        let missingHeight: CGFloat = missing.isHidden ? 0 : 44
        table.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - missingHeight))
        missing.frame = CGRect(x: 12, y: bounds.height - missingHeight, width: bounds.width - 24, height: missingHeight)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        let row = rows[indexPath.row]
        var config = cell.defaultContentConfiguration()
        config.text = row.title
        config.textProperties.font = .systemFont(ofSize: 14, weight: row.depth == 0 ? .semibold : .regular)
        config.textProperties.color = row.pdfPage == nil ? BarChrome.muted : BarChrome.ink
        config.textProperties.numberOfLines = 2
        config.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 4, leading: 8 + CGFloat(row.depth) * 14, bottom: 4, trailing: 8)
        cell.contentConfiguration = config
        cell.backgroundColor = .clear
        cell.accessibilityLabel = row.title
        cell.accessibilityTraits = .button
        cell.accessibilityIdentifier = "outline-\(row.path.map(String.init).joined(separator: "."))"
        if row.childCount > 0 {
            let button = UIButton(type: .system)
            button.setImage(open.contains(row.path) ? ToolbarIcon.chevronDown : ToolbarIcon.chevronRight, for: .normal)
            button.tintColor = BarChrome.ink
            button.accessibilityLabel = "\(open.contains(row.path) ? "Collapse" : "Expand") \(row.title)"
            button.frame = CGRect(x: 0, y: 0, width: 40, height: 40)
            button.addAction(UIAction { [weak self] _ in self?.toggle(row.path) }, for: .touchUpInside)
            cell.accessoryView = button
        } else {
            cell.accessoryView = nil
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

/// The Bookmarks tab: bookmarked pages in page order, each with an optional label.
final class BookmarkPanelView: UIView, UITextFieldDelegate {
    var onJump: ((Int) -> Void)?
    var onToggle: ((Int) -> Void)?
    var onLabel: ((Int, String) -> Void)?

    private let toggleButton = UIButton(type: .system)
    private let empty = UILabel()
    private let scroll = UIScrollView()
    private var rowViews: [UIView] = []
    private var current = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "bookmark-panel"
        var config = UIButton.Configuration.filled()
        config.baseBackgroundColor = BarChrome.chip
        config.baseForegroundColor = BarChrome.ink
        config.cornerStyle = .medium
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
        empty.text = "No bookmarks yet."
        empty.font = .systemFont(ofSize: 14)
        empty.textColor = BarChrome.muted
        addSubview(empty)
        addSubview(scroll)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// `marks`: (page index, label) in page order.
    func reload(current: Int, currentMarked: Bool, marks: [(Int, String)]) {
        self.current = current
        let title = currentMarked ? "Remove bookmark on page \(current + 1)" : "Bookmark page \(current + 1)"
        toggleButton.configuration?.title = title
        toggleButton.accessibilityLabel = title
        toggleButton.accessibilityValue = currentMarked ? "on" : "off"
        rowViews.forEach { $0.removeFromSuperview() }
        rowViews = marks.map(makeRow)
        rowViews.forEach(scroll.addSubview)
        empty.isHidden = !marks.isEmpty
        setNeedsLayout()
    }

    private func makeRow(_ mark: (Int, String)) -> UIView {
        let (index, label) = mark
        let row = UIView()
        row.accessibilityIdentifier = "bookmark-row-\(index + 1)"
        let go = UIButton(type: .system)
        go.setTitle("Page \(index + 1)", for: .normal)
        go.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        go.contentHorizontalAlignment = .leading
        go.accessibilityIdentifier = "bookmark-go-\(index + 1)"
        go.addAction(UIAction { [weak self] _ in self?.onJump?(index) }, for: .touchUpInside)
        let field = UITextField()
        field.text = label
        field.font = .systemFont(ofSize: 14)
        field.textColor = BarChrome.ink
        field.borderStyle = .none
        field.backgroundColor = BarChrome.pop
        field.layer.cornerRadius = 8
        field.layer.borderWidth = 1
        field.layer.borderColor = BarChrome.line.cgColor
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 8, height: 8))
        field.leftViewMode = .always
        field.attributedPlaceholder = NSAttributedString(string: "Label", attributes: [.foregroundColor: BarChrome.muted])
        field.accessibilityLabel = "Label for page \(index + 1)"
        field.accessibilityIdentifier = "bookmark-label-\(index + 1)"
        field.returnKeyType = .done
        field.tag = index
        field.delegate = self
        let remove = UIButton(type: .system)
        remove.setImage(ToolbarIcon.close, for: .normal)
        remove.tintColor = BarChrome.ink
        remove.accessibilityLabel = "Remove bookmark on page \(index + 1)"
        remove.accessibilityIdentifier = "bookmark-remove-\(index + 1)"
        remove.addAction(UIAction { [weak self] _ in self?.onToggle?(index) }, for: .touchUpInside)
        for child in [go, field, remove] { row.addSubview(child) }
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
        toggleButton.frame = CGRect(x: 8, y: 8, width: width - 16, height: 40)
        empty.frame = CGRect(x: 12, y: 56, width: width - 24, height: 32)
        scroll.frame = CGRect(x: 0, y: 56, width: width, height: max(0, bounds.height - 56))
        var y: CGFloat = 0
        for row in rowViews {
            row.frame = CGRect(x: 8, y: y, width: width - 16, height: 76)
            let subs = row.subviews
            if subs.count == 3 {
                subs[0].frame = CGRect(x: 0, y: 0, width: row.bounds.width - 44, height: 32)
                subs[2].frame = CGRect(x: row.bounds.width - 40, y: 0, width: 40, height: 32)
                subs[1].frame = CGRect(x: 0, y: 36, width: row.bounds.width, height: 34)
            }
            y += 84
        }
        scroll.contentSize = CGSize(width: width, height: y)
    }
}
