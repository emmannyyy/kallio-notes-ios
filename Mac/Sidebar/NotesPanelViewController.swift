import AppKit
import UniformTypeIdentifiers

/// The Notes panel: the Mac library, shown as a tree of folders and notebooks in one
/// real folder on disk. Local files only, real folders, the OS Trash.
final class NotesPanelViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    /// `NSOutlineView` identifies rows by object identity and does not retain them, so
    /// every row is a retained node; the panel keeps them in `nodes`.
    private final class OutlineNode {
        let item: NotesItem
        var children: [OutlineNode]?
        weak var parent: OutlineNode?

        init(item: NotesItem) {
            self.item = item
        }
    }

    private static let rowIdentifier = NSUserInterfaceItemIdentifier("NotesRow")
    private static let dragType = NSPasteboard.PasteboardType("com.studyszn.kallio.notesItem")
    private static let headerHeight: CGFloat = 36

    private let library: NotesLibrary

    private let background = ColorFillView(fillColor: Palette.bar)
    private let header = NSView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let plusButton = NSButton()
    private let divider = ColorFillView(fillColor: Palette.line)
    private let scrollView = NSScrollView()
    private let outlineView = NotesOutlineView()
    private let emptyLabel = NSTextField(labelWithString: "Nothing here yet.")
    private let firstRunCard = NSView()
    private let useDefaultButton = NSButton()
    private let chooseFolderButton = NSButton()

    private var nodes: [URL: OutlineNode] = [:]
    private var topNodes: [OutlineNode] = []
    private var watcher: NotesFolderWatcher?
    private var editingNode: OutlineNode?
    private var pendingReload = false

    init(library: NotesLibrary = .shared) {
        self.library = library
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        watcher?.stop()
    }

    // MARK: - View

    override func loadView() {
        let root = NSView()
        view = root

        header.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = Palette.ink
        titleLabel.lineBreakMode = .byTruncatingTail

        plusButton.translatesAutoresizingMaskIntoConstraints = false
        plusButton.isBordered = false
        plusButton.imagePosition = .imageOnly
        plusButton.image = NSImage(
            systemSymbolName: "plus",
            accessibilityDescription: "New"
        )?.withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
        plusButton.toolTip = "New"
        plusButton.contentTintColor = Palette.ink
        plusButton.target = self
        plusButton.action = #selector(showNewMenu(_:))

        divider.translatesAutoresizingMaskIntoConstraints = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("NotesColumn"))
        column.resizingMask = .autoresizingMask
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.headerView = nil
        outlineView.style = .sourceList
        outlineView.rowHeight = 28
        outlineView.indentationPerLevel = 14
        outlineView.backgroundColor = .clear
        outlineView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.target = self
        outlineView.action = #selector(rowClicked(_:))
        outlineView.allowsMultipleSelection = false
        outlineView.onReturn = { [weak self] in self?.renameSelection() }
        outlineView.onDelete = { [weak self] in self?.trashSelection() }
        outlineView.registerForDraggedTypes([Self.dragType])
        outlineView.setDraggingSourceOperationMask(.move, forLocal: true)
        let rowMenu = NSMenu()
        rowMenu.delegate = self
        outlineView.menu = rowMenu

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.documentView = outlineView

        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = Palette.muted
        emptyLabel.alignment = .center

        firstRunCard.translatesAutoresizingMaskIntoConstraints = false
        let cardText = NSTextField(wrappingLabelWithString: """
        Keep your notes in one folder on this computer. Kallio shows it here, so you can open and organise them.
        """)
        cardText.translatesAutoresizingMaskIntoConstraints = false
        cardText.alignment = .center
        cardText.font = .systemFont(ofSize: 13)
        cardText.textColor = Palette.ink
        cardText.preferredMaxLayoutWidth = 240
        cardText.widthAnchor.constraint(lessThanOrEqualToConstant: 260).isActive = true

        useDefaultButton.translatesAutoresizingMaskIntoConstraints = false
        useDefaultButton.title = "Use Documents/Kallio Notes"
        useDefaultButton.bezelStyle = .rounded
        useDefaultButton.target = self
        useDefaultButton.action = #selector(useDefaultFolder(_:))
        useDefaultButton.keyEquivalent = "\r"

        chooseFolderButton.translatesAutoresizingMaskIntoConstraints = false
        chooseFolderButton.title = "Choose Folder…"
        chooseFolderButton.bezelStyle = .rounded
        chooseFolderButton.target = self
        chooseFolderButton.action = #selector(chooseFolder(_:))

        let cardStack = NSStackView(views: [cardText, useDefaultButton, chooseFolderButton])
        cardStack.translatesAutoresizingMaskIntoConstraints = false
        cardStack.orientation = .vertical
        cardStack.alignment = .centerX
        cardStack.spacing = 12

        header.addSubview(titleLabel)
        header.addSubview(plusButton)
        firstRunCard.addSubview(cardStack)
        root.addSubview(background)
        root.addSubview(header)
        root.addSubview(divider)
        root.addSubview(scrollView)
        root.addSubview(emptyLabel)
        root.addSubview(firstRunCard)

        NSLayoutConstraint.activate([
            background.topAnchor.constraint(equalTo: root.topAnchor),
            background.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            background.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: Self.headerHeight),

            titleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 14),
            titleLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: plusButton.leadingAnchor, constant: -8),

            plusButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -8),
            plusButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            plusButton.widthAnchor.constraint(equalToConstant: 20),
            plusButton.heightAnchor.constraint(equalToConstant: 20),

            divider.topAnchor.constraint(equalTo: header.bottomAnchor),
            divider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            divider.heightAnchor.constraint(equalToConstant: 1),

            scrollView.topAnchor.constraint(equalTo: divider.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),

            firstRunCard.topAnchor.constraint(equalTo: root.topAnchor),
            firstRunCard.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            firstRunCard.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            firstRunCard.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            cardStack.centerXAnchor.constraint(equalTo: firstRunCard.centerXAnchor),
            cardStack.centerYAnchor.constraint(equalTo: firstRunCard.centerYAnchor),
            cardStack.leadingAnchor.constraint(greaterThanOrEqualTo: firstRunCard.leadingAnchor, constant: 16),
            cardStack.trailingAnchor.constraint(lessThanOrEqualTo: firstRunCard.trailingAnchor, constant: -16),
        ])

        // The scroll view owns the outline's frame, so it starts at the right size.
        outlineView.frame = scrollView.bounds
        outlineView.autoresizingMask = [.width]
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        // A table view manages its own height; its width has to follow the clip view.
        let width = scrollView.contentSize.width
        if width > 0, outlineView.frame.width != width {
            var frame = outlineView.frame
            frame.size.width = width
            outlineView.frame = frame
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(libraryDidChange(_:)),
            name: NotesLibrary.didChange,
            object: library
        )
        updateWatcher()
        reload()
    }

    // MARK: - Reloading

    @objc private func libraryDidChange(_ notification: Notification) {
        updateWatcher()
        requestReload()
    }

    private func updateWatcher() {
        watcher?.stop()
        watcher = nil
        guard let root = library.root else { return }
        watcher = NotesFolderWatcher(url: root) { [weak self] in
            self?.requestReload()
        }
    }

    /// While a row is being edited, a reload is deferred: rebuilding the tree would
    /// destroy the field editor the user is typing in.
    private func requestReload() {
        guard isViewLoaded else { return }
        if editingNode != nil {
            pendingReload = true
            return
        }
        reload()
    }

    private func reload() {
        guard isViewLoaded else { return }
        let expanded = expandedURLs()
        let selected = selectedURL()

        nodes.removeAll()
        topNodes = []
        if let root = library.root {
            topNodes = buildNodes(in: root, parent: nil, ancestors: [NotesLibrary.canonical(root).path])
        }

        outlineView.reloadData()
        for url in expanded {
            if let node = nodes[url] { outlineView.expandItem(node) }
        }
        if let selected, let node = nodes[selected] {
            let row = outlineView.row(forItem: node)
            if row >= 0 {
                outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
        }
        updateState()
    }

    private func buildNodes(in folder: URL, parent: OutlineNode?, ancestors: Set<String>) -> [OutlineNode] {
        guard let items = try? library.children(of: folder) else { return [] }
        return items.map { item in
            let node = OutlineNode(item: item)
            node.parent = parent
            nodes[item.url] = node
            if item.kind == .folder {
                let path = NotesLibrary.canonical(item.url).path
                if !ancestors.contains(path) {
                    node.children = buildNodes(
                        in: item.url,
                        parent: node,
                        ancestors: ancestors.union([path])
                    )
                } else {
                    node.children = []
                }
            }
            return node
        }
    }

    private func updateState() {
        let hasRoot = library.root != nil
        header.isHidden = !hasRoot
        divider.isHidden = !hasRoot
        scrollView.isHidden = !hasRoot
        firstRunCard.isHidden = hasRoot
        emptyLabel.isHidden = !(hasRoot && topNodes.isEmpty)
        titleLabel.stringValue = library.root?.lastPathComponent ?? ""
        // A hidden default button must not swallow the Return key.
        useDefaultButton.keyEquivalent = hasRoot ? "" : "\r"
    }

    private func expandedURLs() -> [URL] {
        guard isViewLoaded else { return [] }
        var urls: [URL] = []
        for row in 0..<outlineView.numberOfRows {
            if let node = outlineView.item(atRow: row) as? OutlineNode,
               outlineView.isItemExpanded(node) {
                urls.append(node.item.url)
            }
        }
        return urls
    }

    private func selectedURL() -> URL? {
        let row = outlineView.selectedRow
        guard row >= 0, let node = outlineView.item(atRow: row) as? OutlineNode else { return nil }
        return node.item.url
    }

    private func node(for url: URL) -> OutlineNode? {
        nodes[NotesLibrary.canonical(url)]
    }

    // MARK: - Outline data source

    private func childNodes(of item: Any?) -> [OutlineNode] {
        guard let node = item as? OutlineNode else { return topNodes }
        return node.children ?? []
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        childNodes(of: item).count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        childNodes(of: item)[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let node = item as? OutlineNode else { return false }
        return node.item.kind == .folder
    }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
        false
    }

    // MARK: - Outline delegate

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? OutlineNode else { return nil }
        let cell = outlineView.makeView(withIdentifier: Self.rowIdentifier, owner: self) as? NSTableCellView
            ?? makeCell()

        cell.textField?.stringValue = node.item.name
        cell.textField?.isEditable = false
        cell.textField?.isSelectable = false
        cell.textField?.textColor = Palette.ink
        cell.imageView?.image = NSImage(
            systemSymbolName: node.item.kind == .folder ? "folder" : "doc",
            accessibilityDescription: nil
        )
        cell.imageView?.contentTintColor = Palette.muted
        return cell
    }

    private func makeCell() -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = Self.rowIdentifier

        let image = NSImageView()
        image.translatesAutoresizingMaskIntoConstraints = false
        image.imageScaling = .scaleProportionallyDown
        image.contentTintColor = Palette.muted

        let text = NSTextField(labelWithString: "")
        text.translatesAutoresizingMaskIntoConstraints = false
        text.font = .systemFont(ofSize: 13)
        text.textColor = Palette.ink
        text.lineBreakMode = .byTruncatingTail
        text.isEditable = false
        text.isSelectable = false
        text.isBezeled = false
        text.drawsBackground = false
        text.focusRingType = .none
        text.delegate = self

        cell.addSubview(image)
        cell.addSubview(text)
        cell.imageView = image
        cell.textField = text

        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 16),
            image.heightAnchor.constraint(equalToConstant: 16),

            text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
            text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    // MARK: - Opening

    @objc private func rowClicked(_ sender: Any?) {
        let row = outlineView.clickedRow
        guard row >= 0,
              let node = outlineView.item(atRow: row) as? OutlineNode,
              node.item.kind == .notebook else { return }
        open(node.item.url)
    }

    private func open(_ url: URL) {
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { [weak self] _, _, error in
            if let error {
                self?.showError(error, name: nil)
            }
        }
    }

    // MARK: - Keyboard actions

    private func renameSelection() {
        let row = outlineView.selectedRow
        guard row >= 0, let node = outlineView.item(atRow: row) as? OutlineNode else { return }
        beginRename(node)
    }

    private func trashSelection() {
        let row = outlineView.selectedRow
        guard row >= 0, let node = outlineView.item(atRow: row) as? OutlineNode else { return }
        confirmAndTrash(node.item)
    }

    // MARK: - In-place rename

    private func beginRename(_ node: OutlineNode) {
        let row = outlineView.row(forItem: node)
        guard row >= 0,
              let cell = outlineView.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView,
              let field = cell.textField else { return }

        editingNode = node
        field.stringValue = node.item.name
        field.isEditable = true
        field.isSelectable = true
        outlineView.window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let node = editingNode else { return }
        editingNode = nil

        let field = obj.object as? NSTextField
        let oldName = node.item.name
        let typed = field?.stringValue ?? oldName
        let movement = (obj.userInfo?["NSTextMovement"] as? Int) ?? 0
        let cancelled = NSTextMovement(rawValue: movement) == NSTextMovement.cancel

        field?.isEditable = false
        field?.isSelectable = false

        if cancelled || typed == oldName {
            field?.stringValue = oldName
        } else {
            do {
                try library.rename(node.item, to: typed)
            } catch {
                field?.stringValue = oldName
                showError(error, name: typed)
            }
        }
        pendingReload = false
        reload()
    }

    // MARK: - Creating

    @objc private func showNewMenu(_ sender: NSButton) {
        let menu = NSMenu()
        addNewItems(to: menu, folder: library.root)
        guard !menu.items.isEmpty else { return }
        // A menu grows downwards, so its top-left corner sits at the button's bottom edge.
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: sender)
    }

    private func addNewItems(to menu: NSMenu, folder: URL?) {
        menu.addItem(newItem("Blank notebook", #selector(newBlankNotebook(_:)), folder: folder))
        menu.addItem(newItem("Whiteboard", #selector(newWhiteboard(_:)), folder: folder))
        menu.addItem(newItem("Notebook from a PDF…", #selector(newNotebookFromPDF(_:)), folder: folder))
        menu.addItem(.separator())
        menu.addItem(newItem("New folder", #selector(newFolder(_:)), folder: folder))
    }

    private func newItem(_ title: String, _ action: Selector, folder: URL?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        if let folder { item.representedObject = folder }
        return item
    }

    private func targetFolder(_ sender: NSMenuItem) -> URL? {
        (sender.representedObject as? URL) ?? library.root
    }

    @objc private func newBlankNotebook(_ sender: NSMenuItem) {
        createNotebook(in: targetFolder(sender), whiteboard: false)
    }

    @objc private func newWhiteboard(_ sender: NSMenuItem) {
        createNotebook(in: targetFolder(sender), whiteboard: true)
    }

    @objc private func newNotebookFromPDF(_ sender: NSMenuItem) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(url)
    }

    @objc private func newFolder(_ sender: NSMenuItem) {
        createFolder(in: targetFolder(sender))
    }

    private func createNotebook(in folder: URL?, whiteboard: Bool) {
        guard let folder else { return }
        do {
            let url = try library.createNotebook(in: folder, whiteboard: whiteboard)
            reload()
            reveal(url)
            open(url)
        } catch {
            showError(error, name: nil)
        }
    }

    private func createFolder(in folder: URL?) {
        guard let folder else { return }
        do {
            let url = try library.createFolder(in: folder)
            reload()
            reveal(url)
            if let node = node(for: url) { beginRename(node) }
        } catch {
            showError(error, name: nil)
        }
    }

    /// Expands the new item's ancestors so it has a row, then selects it.
    private func reveal(_ url: URL) {
        guard let node = node(for: url) else { return }
        var ancestors: [OutlineNode] = []
        var parent = node.parent
        while let current = parent {
            ancestors.append(current)
            parent = current.parent
        }
        for ancestor in ancestors.reversed() {
            outlineView.expandItem(ancestor)
        }
        let row = outlineView.row(forItem: node)
        guard row >= 0 else { return }
        outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        outlineView.scrollRowToVisible(row)
    }

    // MARK: - Context menu

    @objc private func openClicked(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? OutlineNode else { return }
        open(node.item.url)
    }

    @objc private func renameClicked(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? OutlineNode else { return }
        beginRename(node)
    }

    @objc private func showInFinderClicked(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? OutlineNode else { return }
        NSWorkspace.shared.activateFileViewerSelecting([node.item.url])
    }

    @objc private func trashClicked(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? OutlineNode else { return }
        confirmAndTrash(node.item)
    }

    private func nodeMenuItem(_ title: String, _ action: Selector, _ node: OutlineNode) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = node
        return item
    }

    // MARK: - Deleting

    private func confirmAndTrash(_ item: NotesItem) {
        let alert = NSAlert()
        alert.messageText = "Move \"\(item.name)\" to the Trash?"
        alert.informativeText = "You can put it back from the Trash in Finder."
        alert.addButton(withTitle: "Move to Trash")
        alert.buttons.first?.hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let library = self.library
        closeDocuments(for: item)
        do {
            try library.trash(item)
        } catch {
            showError(error, name: item.name)
        }
    }

    /// Closes any open notebook whose file is the item, or inside the folder.
    private func closeDocuments(for item: NotesItem) {
        for document in NSDocumentController.shared.documents {
            guard let url = document.fileURL else { continue }
            let matches = item.kind == .folder
                ? NotesLibrary.isInside(url, item.url)
                : NotesLibrary.canonical(url) == NotesLibrary.canonical(item.url)
            if matches {
                (document as? NotebookDocument)?.closeForTrash() ?? document.close()
            }
        }
    }

    // MARK: - First run

    @objc private func useDefaultFolder(_ sender: Any?) {
        do {
            try library.setRoot(NotesLibrary.defaultRoot, create: true)
        } catch {
            showError(error, name: nil)
        }
    }

    @objc private func chooseFolder(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Use Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try library.setRoot(url, create: false)
        } catch {
            showError(error, name: nil)
        }
    }

    // MARK: - Errors

    private func showError(_ error: Error, name: String?) {
        let message: String
        switch error as? NotesError {
        case .some(.nameTaken):
            message = "\"\(name ?? "This name")\" is already used here. Choose another name."
        case .some(.emptyName):
            message = "A name can't be empty."
        case .some(.invalidName):
            message = "Names can't contain \"/\" or \":\" or start with \".\"."
        case .some(.notInsideRoot), .some(.moveIntoSelf), .none:
            message = error.localizedDescription
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

// MARK: - In-place editing delegate

extension NotesPanelViewController: NSTextFieldDelegate {}

// MARK: - NSMenuDelegate

extension NotesPanelViewController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let row = outlineView.clickedRow
        guard row >= 0, let node = outlineView.item(atRow: row) as? OutlineNode else {
            addNewItems(to: menu, folder: library.root)
            return
        }

        if node.item.kind == .notebook {
            menu.addItem(nodeMenuItem("Open", #selector(openClicked(_:)), node))
            menu.addItem(nodeMenuItem("Rename", #selector(renameClicked(_:)), node))
            menu.addItem(nodeMenuItem("Show in Finder", #selector(showInFinderClicked(_:)), node))
            menu.addItem(.separator())
            menu.addItem(nodeMenuItem("Move to Trash", #selector(trashClicked(_:)), node))
            return
        }

        // A folder row: the + items act inside the folder.
        addNewItems(to: menu, folder: node.item.url)
        menu.addItem(.separator())
        menu.addItem(nodeMenuItem("Rename", #selector(renameClicked(_:)), node))
        menu.addItem(nodeMenuItem("Show in Finder", #selector(showInFinderClicked(_:)), node))
        menu.addItem(.separator())
        menu.addItem(nodeMenuItem("Move to Trash", #selector(trashClicked(_:)), node))
    }
}

// MARK: - Drag and drop

extension NotesPanelViewController {
    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        guard let node = item as? OutlineNode else { return nil }
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setString(node.item.url.path, forType: Self.dragType)
        return pasteboardItem
    }

    private func draggedURL(_ info: NSDraggingInfo) -> URL? {
        guard let path = info.draggingPasteboard.pasteboardItems?
            .lazy
            .compactMap({ $0.string(forType: Self.dragType) })
            .first else { return nil }
        return URL(fileURLWithPath: path)
    }

    func outlineView(
        _ outlineView: NSOutlineView,
        validateDrop info: NSDraggingInfo,
        proposedItem item: Any?,
        proposedChildIndex index: Int
    ) -> NSDragOperation {
        guard let source = draggedURL(info), let sourceNode = node(for: source) else { return [] }
        let sourceURL = sourceNode.item.url

        guard let target = item as? OutlineNode else {
            // Empty space (or between rows, where the response item is the tree's root):
            // a drop into the root folder.
            guard let root = library.root else { return [] }
            if sourceURL.deletingLastPathComponent() == NotesLibrary.canonical(root) { return [] }
            outlineView.setDropItem(nil, dropChildIndex: NSOutlineViewDropOnItemIndex)
            return .move
        }

        guard target.item.kind == .folder else { return [] }
        let targetURL = target.item.url
        // Never into itself or one of its own descendants, nor into where it already is.
        if targetURL == sourceURL { return [] }
        if sourceNode.item.kind == .folder, NotesLibrary.isInside(targetURL, sourceURL) { return [] }
        if sourceURL.deletingLastPathComponent() == targetURL { return [] }
        outlineView.setDropItem(target, dropChildIndex: NSOutlineViewDropOnItemIndex)
        return .move
    }

    func outlineView(
        _ outlineView: NSOutlineView,
        acceptDrop info: NSDraggingInfo,
        item: Any?,
        childIndex index: Int
    ) -> Bool {
        guard let source = draggedURL(info), let sourceNode = node(for: source) else { return false }
        let target: URL
        if let node = item as? OutlineNode, node.item.kind == .folder {
            target = node.item.url
        } else if let root = library.root {
            target = root
        } else {
            return false
        }
        do {
            try library.move(sourceNode.item, into: target)
        } catch {
            showError(error, name: sourceNode.item.name)
            return false
        }
        reload()
        return true
    }
}

// MARK: - The outline view

/// Return starts a rename, ⌘⌫ moves the selection to the Trash, everything else is normal.
final class NotesOutlineView: NSOutlineView {
    var onReturn: (() -> Void)?
    var onDelete: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch event.keyCode {
        case 36, 76: // Return, keypad Enter
            if let onReturn {
                onReturn()
                return
            }
        case 51, 117: // Delete, forward delete
            if flags.contains(.command), let onDelete {
                onDelete()
                return
            }
        default:
            break
        }
        super.keyDown(with: event)
    }
}
