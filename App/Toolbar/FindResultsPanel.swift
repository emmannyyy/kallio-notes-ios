import UIKit
import XoppFind

/// The results list under the find bar (spec §4.3): a source filter, then one row per matching
/// page with its Pages-sidebar thumbnail, match count, snippet and source.
final class FindResultsPanel: UIView, UITableViewDataSource, UITableViewDelegate {
    static let defaultsKey = "xournal-find-source"
    static let rowHeight: CGFloat = 84
    private static let headerHeight: CGFloat = 52
    /// The filter and one row: the least worth showing.
    static var minimumHeight: CGFloat { headerHeight + rowHeight }
    private static let emptyHeight: CGFloat = 48

    static let filters = FindFilter.allCases

    static func storedFilter() -> FindFilter {
        let raw = UserDefaults.standard.string(forKey: defaultsKey) ?? ""
        let stored = FindFilter(rawValue: raw) ?? .all
        return filters.contains(stored) ? stored : .all
    }

    static func store(_ filter: FindFilter) {
        UserDefaults.standard.set(filter.rawValue, forKey: defaultsKey)
    }

    var onFilter: ((FindFilter) -> Void)?
    var onSelect: ((FindResultRow) -> Void)?
    var imageForPage: ((Int) -> CGImage?)?
    var onNeedImage: ((Int) -> Void)?
    /// A whiteboard is one page without a page number.
    var whiteboard = false

    private(set) var rows: [FindResultRow] = []
    private(set) var currentPage: Int?
    private var pagesVersion = 0
    /// Thumbnails asked for and not yet delivered.
    private var awaited = Set<Int>()
    private let filterControl = UISegmentedControl(items: FindResultsPanel.filters.map(\.title))
    private let table = UITableView(frame: .zero, style: .plain)
    private let empty = UILabel()
    private let clip = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (panel: FindResultsPanel, _: UITraitCollection) in
            panel.layer.borderColor = BarChrome.line.resolvedColor(with: panel.traitCollection).cgColor
        }
        backgroundColor = BarChrome.bar
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = BarChrome.line.cgColor
        layer.shadowColor = BarChrome.shadow.cgColor
        layer.shadowOpacity = 1
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 6)
        accessibilityIdentifier = "find-results"
        isHidden = true

        clip.clipsToBounds = true
        clip.layer.cornerRadius = 12
        clip.layer.cornerCurve = .continuous
        addSubview(clip)

        filterControl.selectedSegmentIndex = 0
        filterControl.accessibilityIdentifier = "find-source"
        filterControl.accessibilityLabel = "Search in"
        filterControl.addTarget(self, action: #selector(filterChanged), for: .valueChanged)
        clip.addSubview(filterControl)

        table.dataSource = self
        table.delegate = self
        table.backgroundColor = .clear
        table.separatorColor = BarChrome.line
        table.separatorInset = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        table.rowHeight = Self.rowHeight
        table.estimatedRowHeight = Self.rowHeight
        table.register(FindResultCell.self, forCellReuseIdentifier: FindResultCell.reuse)
        // Arrow keys and Return move through the list with a hardware keyboard.
        table.allowsFocus = true
        table.accessibilityIdentifier = "find-results-list"
        clip.addSubview(table)

        empty.font = .systemFont(ofSize: 14)
        empty.textColor = BarChrome.muted
        empty.textAlignment = .center
        empty.numberOfLines = 2
        empty.accessibilityIdentifier = "find-results-empty"
        clip.addSubview(empty)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var filter: FindFilter {
        get { Self.filters[max(0, min(filterControl.selectedSegmentIndex, Self.filters.count - 1))] }
        set { filterControl.selectedSegmentIndex = Self.filters.firstIndex(of: newValue) ?? 0 }
    }

    /// `emptyText` shows when there are no rows. The table reloads only when something changed:
    /// the rows, or `version` (pages moved, so the thumbnails belong elsewhere).
    func show(rows next: [FindResultRow], currentPage page: Int?, emptyText: String, version: Int = 0) {
        let changed = next != rows || version != pagesVersion
        if version != pagesVersion || next.isEmpty { awaited.removeAll() }
        pagesVersion = version
        let moved = page != currentPage
        let previous = currentPage
        rows = next
        currentPage = page
        if empty.text != emptyText { empty.text = emptyText }
        empty.isHidden = !rows.isEmpty || emptyText.isEmpty
        if changed {
            table.reloadData()
            setNeedsLayout()
            superview?.setNeedsLayout()
        } else if moved {
            for row in [previous, page].compactMap({ self.row(of: $0) }) {
                let path = IndexPath(row: row, section: 0)
                (table.cellForRow(at: path) as? FindResultCell)?.setCurrent(rows[row].page == currentPage)
            }
        }
        if changed || moved, let row = row(of: page) {
            layoutIfNeeded()
            let path = IndexPath(row: row, section: 0)
            if table.bounds.height >= Self.rowHeight, !table.bounds.contains(table.rectForRow(at: path)) {
                table.scrollToRow(at: path, at: .none, animated: false)
            }
        }
    }

    private func row(of page: Int?) -> Int? {
        guard let page else { return nil }
        return rows.firstIndex { $0.page == page }
    }

    /// Pages whose thumbnail the list shows or is waiting for, so their render jobs are not
    /// cancelled. The waited-for ones matter: a canvas sync can run just after the list reloads,
    /// before the table has any visible rows to report.
    var pagesToKeep: Set<Int> {
        awaited.union((table.indexPathsForVisibleRows ?? []).compactMap { rows.indices.contains($0.row) ? rows[$0.row].page : nil })
    }

    private func needImage(_ page: Int) {
        awaited.insert(page)
        onNeedImage?(page)
    }

    func noteImage(_ page: Int) {
        awaited.remove(page)
        guard !isHidden, let row = row(of: page),
              let cell = table.cellForRow(at: IndexPath(row: row, section: 0)) as? FindResultCell else { return }
        cell.setImage(imageForPage?(page))
    }

    /// Pages of rows on screen that still show an empty thumbnail (screenshot checks).
    var pagesWithoutThumbnail: [Int] {
        table.visibleCells.compactMap { cell in
            guard let cell = cell as? FindResultCell, !cell.hasImage else { return nil }
            return cell.page
        }
    }

    /// The height the content wants, never more than `maxHeight`.
    func height(maxHeight: CGFloat) -> CGFloat {
        let body = rows.isEmpty ? Self.emptyHeight : CGFloat(rows.count) * Self.rowHeight
        return min(Self.headerHeight + body, max(maxHeight, Self.headerHeight + Self.emptyHeight))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        clip.frame = bounds
        filterControl.frame = CGRect(x: 8, y: 10, width: max(0, bounds.width - 16), height: 32)
        let body = CGRect(x: 0, y: Self.headerHeight, width: bounds.width, height: max(0, bounds.height - Self.headerHeight))
        if table.frame != body { table.frame = body }
        empty.frame = body.insetBy(dx: 12, dy: 0)
    }

    @objc private func filterChanged() {
        Self.store(filter)
        onFilter?(filter)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        rows.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: FindResultCell.reuse, for: indexPath) as! FindResultCell
        let row = rows[indexPath.row]
        let image = imageForPage?(row.page)
        cell.fill(row, whiteboard: whiteboard, image: image, current: row.page == currentPage)
        if image == nil { needImage(row.page) }
        return cell
    }

    /// The table prepares some cells before they show: a thumbnail that arrived (or whose render
    /// was cancelled) in between would never reach the cell, so look again as it appears.
    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        guard rows.indices.contains(indexPath.row), let cell = cell as? FindResultCell else { return }
        let page = rows[indexPath.row].page
        let image = imageForPage?(page)
        cell.setImage(image)
        if image == nil { needImage(page) }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        guard rows.indices.contains(indexPath.row) else { return }
        onSelect?(rows[indexPath.row])
    }
}

private final class FindResultCell: UITableViewCell {
    static let reuse = "find-result"
    private let thumbnail = UIImageView()
    private let title = UILabel()
    private let snippet = UILabel()
    private let chip = UILabel()
    private var isCurrentRow = false
    private(set) var page = 0
    var hasImage: Bool { thumbnail.image != nil }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        let pressed = UIView()
        pressed.backgroundColor = BarChrome.pressed
        selectedBackgroundView = pressed

        thumbnail.contentMode = .scaleAspectFit
        thumbnail.backgroundColor = .white
        thumbnail.clipsToBounds = true
        thumbnail.layer.cornerRadius = 4
        thumbnail.layer.borderWidth = 1
        contentView.addSubview(thumbnail)

        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textColor = BarChrome.ink
        contentView.addSubview(title)

        snippet.numberOfLines = 2
        snippet.lineBreakMode = .byTruncatingTail
        contentView.addSubview(snippet)

        chip.font = .systemFont(ofSize: 11, weight: .medium)
        chip.textColor = BarChrome.muted
        chip.backgroundColor = BarChrome.chip
        chip.textAlignment = .center
        chip.layer.cornerRadius = 5
        chip.clipsToBounds = true
        contentView.addSubview(chip)

        isAccessibilityElement = true
        accessibilityTraits = .button
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (cell: FindResultCell, _: UITraitCollection) in
            cell.updateBorder()
        }
        updateBorder()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func updateBorder() {
        thumbnail.layer.borderColor = BarChrome.line.resolvedColor(with: traitCollection).cgColor
    }

    func fill(_ row: FindResultRow, whiteboard: Bool, image: CGImage?, current: Bool) {
        let name = whiteboard ? "Whiteboard" : "Page \(row.page + 1)"
        let count = row.count == 1 ? "1 match" : "\(row.count) matches"
        title.text = "\(name) · \(count)"
        let text = row.snippet?.text ?? ""
        let attributed = NSMutableAttributedString(
            string: text,
            attributes: [.font: UIFont.systemFont(ofSize: 13), .foregroundColor: BarChrome.muted]
        )
        if let range = row.snippet?.highlight, range.length > 0, NSMaxRange(range) <= (text as NSString).length {
            attributed.addAttributes(
                [.font: UIFont.systemFont(ofSize: 13, weight: .bold), .foregroundColor: BarChrome.ink],
                range: range
            )
        }
        snippet.attributedText = attributed
        chip.text = row.source.title
        page = row.page
        setImage(image)
        accessibilityIdentifier = "find-result-\(row.page + 1)"
        accessibilityLabel = "\(name), \(count), \(row.source.title). \(text)"
        setCurrent(current)
        setNeedsLayout()
    }

    func setImage(_ image: CGImage?) {
        thumbnail.image = image.map { UIImage(cgImage: $0) }
    }

    func setCurrent(_ current: Bool) {
        isCurrentRow = current
        backgroundColor = current ? BarChrome.accent.withAlphaComponent(0.1) : .clear
        accessibilityTraits = current ? [.button, .selected] : .button
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = contentView.bounds
        thumbnail.frame = CGRect(x: 12, y: (bounds.height - 64) / 2, width: 48, height: 64)
        let x = thumbnail.frame.maxX + 10
        let width = max(0, bounds.width - x - 12)
        let chipWidth = ceil(chip.intrinsicContentSize.width) + 12
        chip.frame = CGRect(x: bounds.width - 12 - chipWidth, y: 11, width: chipWidth, height: 18)
        title.frame = CGRect(x: x, y: 10, width: max(0, chip.frame.minX - x - 8), height: 20)
        let fit = snippet.sizeThatFits(CGSize(width: width, height: 40))
        snippet.frame = CGRect(x: x, y: 34, width: width, height: min(40, ceil(fit.height)))
    }
}
