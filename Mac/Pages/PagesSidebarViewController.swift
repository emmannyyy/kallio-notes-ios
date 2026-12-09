import AppKit
import XoppCore

/// The vertical page thumbnail list left of the canvas (card 007 rule 4, I1, I6).
/// Thumbnails come from the canvas' preview cache: the sidebar only asks for the pages it shows
/// and reports that set back so the canvas keeps their render jobs.
final class PagesSidebarViewController: NSViewController {
    static let width: CGFloat = 168
    /// Private drag type for reordering pages within the list.
    static let pageIndexType = NSPasteboard.PasteboardType("com.studyszn.kallio.page-index")

    weak var canvas: CanvasViewController?
    var notebook: NotebookDocument? {
        didSet {
            if isViewLoaded { reload() }
        }
    }
    /// Page commands from the item menu. The editor runs them (and confirms a delete).
    var onCommand: ((PageCommand, Int) -> Void)?
    var onDelete: (([Int]) -> Void)?
    var onMove: (([Int], Int) -> Void)?
    var onPaper: ((Int) -> Void)?

    private(set) var currentPage = 0
    private var visiblePages: Set<Int> = []
    private var isActive = false

    private let scrollView = NSScrollView()
    private let collectionView = PagesCollectionView()
    private let flow = NSCollectionViewFlowLayout()

    // MARK: View

    override func loadView() {
        let root = NSView()
        root.wantsLayer = true

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay

        flow.scrollDirection = .vertical
        flow.minimumLineSpacing = 10
        flow.minimumInteritemSpacing = 0
        flow.itemSize = NSSize(width: PageThumbnailItem.width, height: PageThumbnailItem.width * 1.414 + PageThumbnailItem.numberHeight)
        flow.sectionInset = NSEdgeInsets(
            top: 12,
            left: (Self.width - PageThumbnailItem.width) / 2,
            bottom: 12,
            right: (Self.width - PageThumbnailItem.width) / 2
        )

        collectionView.collectionViewLayout = flow
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.isSelectable = true
        collectionView.allowsMultipleSelection = true
        collectionView.allowsEmptySelection = true
        collectionView.backgroundColors = [.clear]
        collectionView.register(
            PageThumbnailItem.self,
            forItemWithIdentifier: PageThumbnailItem.identifier
        )
        collectionView.registerForDraggedTypes([Self.pageIndexType])
        collectionView.setDraggingSourceOperationMask(.move, forLocal: true)
        collectionView.onDeleteKey = { [weak self] in self?.deleteSelection() }
        collectionView.onContextMenu = { [weak self] _, index in self?.menu(for: index) }

        scrollView.documentView = collectionView
        root.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: root.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        view = root
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        layoutList()
    }

    /// The flow layout needs a real width before it can report its content height.
    private func layoutList() {
        let width = scrollView.contentSize.width
        guard width > 1 else { return }
        if collectionView.frame.width != width {
            collectionView.frame.size.width = width
            flow.invalidateLayout()
        }
        let height = max(flow.collectionViewContentSize.height, scrollView.contentSize.height)
        if abs(collectionView.frame.height - height) > 0.5 {
            collectionView.frame.size.height = height
        }
    }

    // MARK: State

    /// Hidden on whiteboards and when the preference is off; the caller only calls this when the
    /// sidebar is shown.
    func setActive(_ active: Bool) {
        guard active != isActive else {
            if active { reloadVisibleThumbnails() }
            return
        }
        isActive = active
        if active {
            reload()
        } else {
            visiblePages.removeAll()
            canvas?.setVisibleThumbnails([])
        }
    }

    /// Reloads the page list, e.g. after an insert, delete, move or a document reload.
    func reload() {
        loadViewIfNeeded()
        let count = notebook?.model.pages.count ?? 0
        if currentPage >= count { currentPage = max(0, count - 1) }
        visiblePages.removeAll()
        collectionView.deselectAll(nil)
        collectionView.reloadData()
        flow.invalidateLayout()
        view.layoutSubtreeIfNeeded()
        layoutList()
        canvas?.setVisibleThumbnails(visiblePages)
        reloadVisibleThumbnails()
    }

    /// Asks for the thumbnails of the items on screen. Called after a PDF arrives or a page
    /// edit, when the canvas may have dropped the old previews.
    func reloadVisibleThumbnails() {
        guard isViewLoaded, isActive else { return }
        for indexPath in collectionView.indexPathsForVisibleItems() {
            let index = indexPath.item
            guard let item = collectionView.item(at: indexPath) as? PageThumbnailItem else { continue }
            item.setCurrent(index == currentPage)
            if let image = canvas?.requestThumbnail(page: index) {
                item.setThumbnail(image, for: index)
            }
        }
    }

    /// The canvas moved to a page: move the 2 pt outline, leave the selection alone.
    func setCurrentPage(_ index: Int) {
        guard index != currentPage else { return }
        let previous = currentPage
        currentPage = index
        for page in [previous, index] {
            guard let item = collectionView.item(at: IndexPath(item: page, section: 0)) as? PageThumbnailItem else {
                continue
            }
            item.setCurrent(page == index)
        }
    }

    /// A preview job for one page landed on the canvas.
    func previewStored(page: Int, image: CGImage) {
        guard isViewLoaded, isActive, visiblePages.contains(page) else { return }
        guard let item = collectionView.item(at: IndexPath(item: page, section: 0)) as? PageThumbnailItem else {
            return
        }
        item.setThumbnail(image, for: page)
    }

    // MARK: Commands

    private var canEdit: Bool {
        guard let notebook else { return false }
        return !notebook.isReadOnly && !notebook.model.isWhiteboard
    }

    private var pageCount: Int { notebook?.model.pages.count ?? 0 }

    private func selectedIndexes() -> [Int] {
        collectionView.selectionIndexPaths.map(\.item).sorted()
    }

    private func deleteSelection() {
        guard canEdit else { return }
        let indexes = selectedIndexes()
        guard !indexes.isEmpty else { return }
        onDelete?(indexes)
    }

    /// Right-click menu for the page at `index` (titles are exact, card 007 rule 5).
    private func menu(for index: Int) -> NSMenu? {
        guard let notebook, notebook.model.pages.indices.contains(index) else { return nil }
        if !collectionView.selectionIndexPaths.contains(IndexPath(item: index, section: 0)) {
            collectionView.deselectAll(nil)
            collectionView.selectItems(
                at: [IndexPath(item: index, section: 0)],
                scrollPosition: []
            )
        }
        let editable = canEdit
        let count = notebook.model.pages.count
        var solid = false
        if case .solid = notebook.model.pages[index].background { solid = true }

        let menu = NSMenu()
        menu.autoenablesItems = false
        add(menu, "Insert page before", #selector(insertBefore(_:)), index, editable)
        add(menu, "Insert page after", #selector(insertAfter(_:)), index, editable)
        add(menu, "Duplicate page", #selector(duplicate(_:)), index, editable)
        add(menu, "Delete page…", #selector(deletePage(_:)), index, editable && count > 1)
        menu.addItem(.separator())
        add(menu, "Move page up", #selector(contextMoveUp(_:)), index, editable && index > 0)
        add(menu, "Move page down", #selector(contextMoveDown(_:)), index, editable && index < count - 1)
        menu.addItem(.separator())
        add(menu, "Page paper…", #selector(pagePaper(_:)), index, editable && solid)
        return menu
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ index: Int, _ enabled: Bool) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = index
        item.isEnabled = enabled
        menu.addItem(item)
    }

    private func index(of sender: Any?) -> Int? {
        (sender as? NSMenuItem)?.representedObject as? Int
    }

    @objc private func insertBefore(_ sender: Any?) {
        guard let index = index(of: sender) else { return }
        onCommand?(.insertBefore, index)
    }

    @objc private func insertAfter(_ sender: Any?) {
        guard let index = index(of: sender) else { return }
        onCommand?(.insertAfter, index)
    }

    @objc private func duplicate(_ sender: Any?) {
        guard let index = index(of: sender) else { return }
        onCommand?(.duplicate, index)
    }

    @objc private func deletePage(_ sender: Any?) {
        guard let index = index(of: sender) else { return }
        onDelete?([index])
    }

    @objc private func contextMoveUp(_ sender: Any?) {
        guard let index = index(of: sender) else { return }
        onCommand?(.moveUp, index)
    }

    @objc private func contextMoveDown(_ sender: Any?) {
        guard let index = index(of: sender) else { return }
        onCommand?(.moveDown, index)
    }

    @objc private func pagePaper(_ sender: Any?) {
        guard let index = index(of: sender) else { return }
        onPaper?(index)
    }
}

// MARK: - Collection view

extension PagesSidebarViewController: NSCollectionViewDataSource {
    func numberOfSections(in collectionView: NSCollectionView) -> Int { 1 }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        pageCount
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        itemForRepresentedObjectAt indexPath: IndexPath
    ) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: PageThumbnailItem.identifier, for: indexPath)
        guard let thumbnail = item as? PageThumbnailItem else { return item }
        let index = indexPath.item
        thumbnail.configure(
            page: index,
            current: index == currentPage,
            thumbnail: canvas?.requestThumbnail(page: index)
        )
        return thumbnail
    }
}

extension PagesSidebarViewController: NSCollectionViewDelegateFlowLayout {
    func collectionView(
        _ collectionView: NSCollectionView,
        layout collectionViewLayout: NSCollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> NSSize {
        let aspect: CGFloat
        if let page = notebook?.model.pages[indexPath.item], page.width > 0 {
            aspect = CGFloat(page.height / page.width)
        } else {
            aspect = 1.414
        }
        let height = (PageThumbnailItem.width * aspect).rounded() + PageThumbnailItem.numberHeight
        return NSSize(width: PageThumbnailItem.width, height: height)
    }
}

extension PagesSidebarViewController: NSCollectionViewDelegate {
    func collectionView(
        _ collectionView: NSCollectionView,
        willDisplay item: NSCollectionViewItem,
        forRepresentedObjectAt indexPath: IndexPath
    ) {
        guard let thumbnail = item as? PageThumbnailItem else { return }
        let index = indexPath.item
        if let image = canvas?.requestThumbnail(page: index) {
            thumbnail.setThumbnail(image, for: index)
        }
        visiblePages.insert(index)
        canvas?.setVisibleThumbnails(visiblePages)
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        didEndDisplaying item: NSCollectionViewItem,
        forRepresentedObjectAt indexPath: IndexPath
    ) {
        (item as? PageThumbnailItem)?.clearThumbnail()
        visiblePages.remove(indexPath.item)
        canvas?.setVisibleThumbnails(visiblePages)
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        guard let first = indexPaths.map(\.item).sorted().first else { return }
        canvas?.reveal(page: first)
    }

    // MARK: Drag to reorder

    func collectionView(
        _ collectionView: NSCollectionView,
        pasteboardWriterForItemAt indexPath: IndexPath
    ) -> NSPasteboardWriting? {
        guard canEdit else { return nil }
        let item = NSPasteboardItem()
        item.setString(String(indexPath.item), forType: Self.pageIndexType)
        return item
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        validateDrop draggingInfo: NSDraggingInfo,
        proposedIndexPath: AutoreleasingUnsafeMutablePointer<NSIndexPath>,
        dropOperation: UnsafeMutablePointer<NSCollectionView.DropOperation>
    ) -> NSDragOperation {
        guard canEdit, draggingInfo.draggingPasteboard.availableType(from: [Self.pageIndexType]) != nil else {
            return []
        }
        dropOperation.pointee = .before
        return .move
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        acceptDrop draggingInfo: NSDraggingInfo,
        indexPath: IndexPath,
        dropOperation: NSCollectionView.DropOperation
    ) -> Bool {
        guard canEdit else { return false }
        let indexes = (draggingInfo.draggingPasteboard.pasteboardItems ?? []).compactMap { item -> Int? in
            item.string(forType: Self.pageIndexType).flatMap(Int.init)
        }
        guard !indexes.isEmpty else { return false }
        onMove?(indexes, indexPath.item)
        return true
    }
}

/// The list itself: ⌫ asks to delete the selected pages and right-click opens the page menu.
final class PagesCollectionView: NSCollectionView {
    var onDeleteKey: (() -> Void)?
    var onContextMenu: ((NSEvent, Int) -> NSMenu?)?

    override func keyDown(with event: NSEvent) {
        // Delete (51) and Forward Delete (117).
        if event.keyCode == 51 || event.keyCode == 117 {
            onDeleteKey?()
            return
        }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard let indexPath = indexPathForItem(at: point) else { return super.menu(for: event) }
        return onContextMenu?(event, indexPath.item) ?? super.menu(for: event)
    }
}
