import AppKit
import SwiftUI
import XoppCore

/// The window's content: the 44 pt bar slot on top (card 005 fills it) and the canvas below.
final class EditorViewController: NSViewController, NSMenuItemValidation {
    static let barHeight: CGFloat = 44
    /// Pages sidebar shown/hidden preference (card 007 I5). Default hidden.
    static let pagesVisibleKey = "kallio.mac.pagesVisible"

    /// One per window, shared by the bar, the menus and (later) the canvas input.
    let state = EditorState()
    let barContainer = ColorFillView(fillColor: Palette.bar)
    let canvasContainer = ColorFillView(fillColor: Palette.canvasDesk)
    let canvasViewController = CanvasViewController()
    let pagesSidebar = PagesSidebarViewController()
    /// Set by the window controller; the view may load before the document is attached.
    var notebook: NotebookDocument? {
        didSet {
            if isViewLoaded, notebook !== oldValue { reloadNotebook() }
        }
    }

    private let hairline = ColorFillView(fillColor: Palette.line)
    private let pagesDivider = ColorFillView(fillColor: Palette.line)
    /// IMG-01: the panel and normalisation of a picture inserted from disk.
    private let imageInsert = ImageInsertController()
    /// Spec §8: the damaged-page notice is shown once per open notebook.
    private var announcedDamagedPage = false
    private(set) var barHostingView: NSHostingView<EditorBar>?
    private var barHeightConstraint: NSLayoutConstraint!
    private var hairlineHeightConstraint: NSLayoutConstraint!
    private var pagesWidthConstraint: NSLayoutConstraint!
    private var pagesDividerWidthConstraint: NSLayoutConstraint!
    /// `-kallioShowPages` shows the sidebar for one screenshot run, never saving the preference.
    private var shotShowsPages = false
    private var paperPicker: NSHostingController<PaperPickerView>?
    /// A change of Hide toolbar in the Settings window reaches the bar through `EditorState`.
    private var settingsObserver: NSObjectProtocol?
    /// What the bar shows now, so a settings change that touches no bar setting does nothing.
    private var shownBarHidden = false
    /// The Layers panel while it is open (card 015): a popover, or a sheet with the toolbar hidden.
    private var layersController: LayersPanelController?
    private var layersPopover: NSPopover?

    override func loadView() {
        let root = DropView()
        root.onDragIn = { [weak self] info in
            self?.dropOperation(for: info) ?? []
        }
        root.onDrop = { [weak self] info in
            self?.performDrop(info) ?? false
        }
        view = root

        hairline.translatesAutoresizingMaskIntoConstraints = false
        barContainer.translatesAutoresizingMaskIntoConstraints = false
        canvasContainer.translatesAutoresizingMaskIntoConstraints = false
        barContainer.clipsToBounds = true

        addChild(canvasViewController)
        addChild(pagesSidebar)
        pagesSidebar.canvas = canvasViewController
        let canvas = canvasViewController.view
        canvas.translatesAutoresizingMaskIntoConstraints = false
        let sidebar = pagesSidebar.view
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        pagesDivider.translatesAutoresizingMaskIntoConstraints = false
        canvasContainer.addSubview(sidebar)
        canvasContainer.addSubview(pagesDivider)
        canvasContainer.addSubview(canvas)

        canvasViewController.onPreviewStored = { [weak self] page, image in
            self?.pagesSidebar.previewStored(page: page, image: image)
        }
        canvasViewController.onPagesChanged = { [weak self] in
            guard let self else { return }
            self.saveBookmarkIndexes()
            self.pagesSidebar.reload()
            self.reloadLayersPanel()
        }
        canvasViewController.onCurrentPageChange = { [weak self] page in
            guard let self else { return }
            self.pagesSidebar.setCurrentPage(page)
            self.reloadLayersPanel()
        }
        canvasViewController.onBookmarksChanged = { [weak self] in
            self?.bookmarksDidChange()
        }
        canvasViewController.onDamagedPageSeen = { [weak self] in
            self?.announceDamagedPage()
        }
        pagesSidebar.onCommand = { [weak self] command, index in
            self?.runPageCommand(command, at: index)
        }
        pagesSidebar.onDelete = { [weak self] indexes in
            self?.confirmDelete(indexes)
        }
        pagesSidebar.onMove = { [weak self] indexes, destination in
            self?.movePages(indexes, to: destination)
        }
        pagesSidebar.onPaper = { [weak self] index in
            self?.showPaperPicker(for: index)
        }
        pagesSidebar.isBookmarked = { [weak self] index in
            self?.isPageBookmarked(index) ?? false
        }
        pagesSidebar.onBookmark = { [weak self] index in
            self?.toggleBookmarkOnPage(index, announce: true)
        }
        pagesSidebar.onBookmarkLabel = { [weak self] index, label in
            self?.setBookmarkLabel(label, for: index)
        }

        root.addSubview(barContainer)
        root.addSubview(hairline)
        root.addSubview(canvasContainer)

        barHeightConstraint = barContainer.heightAnchor.constraint(equalToConstant: Self.barHeight)
        hairlineHeightConstraint = hairline.heightAnchor.constraint(equalToConstant: 1)
        pagesWidthConstraint = sidebar.widthAnchor.constraint(equalToConstant: 0)
        pagesDividerWidthConstraint = pagesDivider.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            barContainer.topAnchor.constraint(equalTo: root.topAnchor),
            barContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            barContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            barHeightConstraint,

            hairline.topAnchor.constraint(equalTo: barContainer.bottomAnchor),
            hairline.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            hairlineHeightConstraint,

            canvasContainer.topAnchor.constraint(equalTo: hairline.bottomAnchor),
            canvasContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            canvasContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            canvasContainer.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            sidebar.topAnchor.constraint(equalTo: canvasContainer.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: canvasContainer.bottomAnchor),
            sidebar.leadingAnchor.constraint(equalTo: canvasContainer.leadingAnchor),
            pagesWidthConstraint,

            pagesDivider.topAnchor.constraint(equalTo: canvasContainer.topAnchor),
            pagesDivider.bottomAnchor.constraint(equalTo: canvasContainer.bottomAnchor),
            pagesDivider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            pagesDividerWidthConstraint,

            canvas.topAnchor.constraint(equalTo: canvasContainer.topAnchor),
            canvas.leadingAnchor.constraint(equalTo: pagesDivider.trailingAnchor),
            canvas.trailingAnchor.constraint(equalTo: canvasContainer.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: canvasContainer.bottomAnchor),
        ])

        installBar()
        canvasViewController.attachInput(state: state)
        applyBarHidden()
        applyPagesVisibility()
        settingsObserver = NotificationCenter.default.addObserver(
            forName: MacSettings.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.state.barHidden != self.shownBarHidden else { return }
            self.applyBarHidden()
        }
        if notebook != nil { reloadNotebook() }
    }

    deinit {
        if let settingsObserver {
            NotificationCenter.default.removeObserver(settingsObserver)
        }
    }

    // MARK: - Bar

    private func installBar() {
        let bar = EditorBar(
            state: state,
            viewport: canvasViewController.viewport,
            send: { selector in NSApp.sendAction(selector, to: nil, from: nil) },
            goToPage: { [weak self] index in self?.goToPage(index) },
            refocus: { [weak self] in self?.focusCanvas() },
            showFileMenu: { [weak self] anchor in self?.showFileMenu(from: anchor) },
            showShareMenu: { [weak self] anchor in self?.showShareMenu(from: anchor) }
        )
        let hosting = NSHostingView(rootView: bar)
        // The bar is sized by its container, never by its content.
        hosting.sizingOptions = []
        hosting.translatesAutoresizingMaskIntoConstraints = false
        barContainer.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.topAnchor.constraint(equalTo: barContainer.topAnchor),
            hosting.leadingAnchor.constraint(equalTo: barContainer.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: barContainer.trailingAnchor),
            hosting.bottomAnchor.constraint(equalTo: barContainer.bottomAnchor),
        ])
        barHostingView = hosting
    }

    /// Collapses the bar (and its hairline) to nothing, so the canvas takes the space.
    private func applyBarHidden() {
        let hidden = state.barHidden
        shownBarHidden = hidden
        barHeightConstraint.constant = hidden ? 0 : Self.barHeight
        hairlineHeightConstraint.constant = hidden ? 0 : 1
        barContainer.isHidden = hidden
        hairline.isHidden = hidden
    }

    @objc func toggleEditorBar(_ sender: Any?) {
        state.barHidden.toggle()
        applyBarHidden()
    }

    /// Gives the keyboard back to the canvas: after the page field, and before undo / redo.
    func focusCanvas() {
        view.window?.makeFirstResponder(canvasViewController.documentView)
    }

    // MARK: - Menus

    private func showFileMenu(from anchor: NSView?) {
        guard let anchor else { return }
        BarMenus.fileMenu(barHidden: state.barHidden)
            .popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 4), in: anchor)
    }

    private func showShareMenu(from anchor: NSView?) {
        guard let anchor else { return }
        BarMenus.shareMenu()
            .popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 4), in: anchor)
    }

    // MARK: - Tools

    @objc func selectPenTool(_ sender: Any?) { choose(.pen) }
    @objc func selectHighlighterTool(_ sender: Any?) { choose(.highlighter) }
    @objc func selectEraserTool(_ sender: Any?) { choose(.eraser) }
    @objc func selectShapesTool(_ sender: Any?) { choose(.shape) }
    @objc func selectTextTool(_ sender: Any?) { choose(.text) }
    @objc func selectSelectTool(_ sender: Any?) { choose(.select) }
    @objc func selectLaserTool(_ sender: Any?) { choose(.laser) }
    @objc func insertLatex(_ sender: Any?) { choose(.latex) }

    /// Journal → Insert Image… and the File menu: a picture from disk lands on the current page.
    @objc func insertImage(_ sender: Any?) {
        imageInsert.presentOpenPanel(from: self)
    }

    @objc func selectRulerTool(_ sender: Any?) {
        state.rulerOn.toggle()
    }

    /// A menu pick selects the tool outright: it never toggles a popover the way a bar click does.
    private func choose(_ tool: EditorTool) {
        state.tool = tool
        state.toolPopoverOpen = false
    }

    /// The page chip and the page menu both land here.
    func goToPage(_ index: Int) {
        canvasViewController.reveal(page: index)
        focusCanvas()
    }

    // MARK: - Pages

    /// View → Show/Hide Pages and the bar's Pages button (card 007 rule 4).
    @objc func togglePagesSidebar(_ sender: Any?) {
        guard let notebook, !notebook.model.isWhiteboard else { return }
        UserDefaults.standard.set(!pagesPreference, forKey: Self.pagesVisibleKey)
        applyPagesVisibility()
    }

    /// `-kallioShowPages`: show the sidebar for this run only, never writing the preference.
    func showPagesSidebarForShot() {
        shotShowsPages = true
        applyPagesVisibility()
        pagesSidebar.reloadVisibleThumbnails()
    }

    @objc func insertPageAfter(_ sender: Any?) {
        runPageCommand(.insertAfter, at: currentPageIndex)
    }

    @objc func duplicatePage(_ sender: Any?) {
        runPageCommand(.duplicate, at: currentPageIndex)
    }

    @objc func deletePage(_ sender: Any?) {
        confirmDelete([currentPageIndex])
    }

    @objc func choosePaperStyle(_ sender: Any?) {
        showPaperPicker(for: currentPageIndex)
    }

    private var pagesPreference: Bool {
        UserDefaults.standard.object(forKey: Self.pagesVisibleKey) as? Bool ?? false
    }

    /// Stored preference, minus the cases the sidebar must stay hidden in (UI_SPEC §5).
    private var showsPages: Bool {
        guard notebook != nil, notebook?.model.isWhiteboard != true else { return false }
        return pagesPreference || shotShowsPages
    }

    private func applyPagesVisibility() {
        let visible = showsPages
        pagesWidthConstraint.constant = visible ? PagesSidebarViewController.width : 0
        pagesDividerWidthConstraint.constant = visible ? 1 : 0
        pagesSidebar.view.isHidden = !visible
        pagesDivider.isHidden = !visible
        pagesSidebar.setActive(visible)
        view.needsLayout = true
    }

    private var canEditPages: Bool {
        guard let notebook else { return false }
        return !notebook.model.isWhiteboard && !notebook.isReadOnly
    }

    private func isUndamagedPage(_ index: Int) -> Bool {
        guard let notebook, notebook.model.pages.indices.contains(index) else { return false }
        let page = notebook.model.pages[index]
        page.load()
        return page.damage == nil
    }

    private var currentPageIndex: Int {
        let count = notebook?.model.pages.count ?? 0
        guard count > 0 else { return 0 }
        return min(max(canvasViewController.viewport.currentPage, 0), count - 1)
    }

    private var pageActions: PageActions? {
        guard let notebook, let ink = canvasViewController.ink else { return nil }
        return PageActions(model: notebook.model) { step, pages in
            ink.pushStructure(step, pages: pages)
        }
    }

    private func runPageCommand(_ command: PageCommand, at index: Int) {
        guard canEditPages, let actions = pageActions else { return }
        switch command {
        case .delete:
            confirmDelete([index])
            return
        case .duplicate:
            guard isUndamagedPage(index) else { return }
        default:
            break
        }
        setLayersAside()
        do {
            if let shown = try actions.run(command, at: index) {
                canvasViewController.reveal(page: shown)
            }
        } catch {
            presentError(error)
        }
    }

    private func movePages(_ indexes: [Int], to destination: Int) {
        guard canEditPages, let actions = pageActions else { return }
        setLayersAside()
        if let shown = actions.move(indexes, to: destination) {
            canvasViewController.reveal(page: shown)
        }
    }

    private func deletePages(_ indexes: [Int]) {
        guard canEditPages, let actions = pageActions else { return }
        setLayersAside()
        if let shown = actions.delete(indexes) {
            canvasViewController.reveal(page: shown)
        }
    }

    /// One alert for one page or several (card 007 I3).
    private func confirmDelete(_ indexes: [Int]) {
        guard canEditPages, let notebook else { return }
        let valid = indexes.filter { notebook.model.pages.indices.contains($0) }.sorted()
        guard !valid.isEmpty, notebook.model.pages.count > valid.count else { return }
        let alert = NSAlert()
        alert.messageText = valid.count == 1 ? "Delete page \(valid[0] + 1)?" : "Delete \(valid.count) pages?"
        alert.informativeText = "You can undo this."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        guard let window = view.window else {
            if alert.runModal() == .alertFirstButtonReturn { deletePages(valid) }
            return
        }
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            self?.deletePages(valid)
        }
    }

    /// The "Page paper" sheet for one page (card 007 rule 7, I7).
    private func showPaperPicker(for index: Int) {
        guard canEditPages, isUndamagedPage(index), paperPicker == nil, view.window != nil,
              let notebook, notebook.model.pages.indices.contains(index) else { return }
        let page = notebook.model.pages[index]
        guard case .solid(let rgba, let style, _) = page.background else { return }
        let colorId = templateColors.first { $0.color == rgba }?.id ?? "white"
        let sizeId = paperSizes.first {
            abs($0.width - page.width) <= 0.5 && abs($0.height - page.height) <= 0.5
        }?.id
        let picker = PaperPickerView(
            initialStyle: style,
            initialColor: colorId,
            initialSize: sizeId,
            onCancel: { [weak self] in self?.dismissPaperPicker() },
            onApply: { [weak self] style, color, size in
                self?.applyPaper(at: index, style: style, color: color, size: size)
                self?.dismissPaperPicker()
            }
        )
        let hosting = NSHostingController(rootView: picker)
        hosting.preferredContentSize = NSSize(width: 360, height: 236)
        paperPicker = hosting
        presentAsSheet(hosting)
    }

    private func dismissPaperPicker() {
        guard let picker = paperPicker else { return }
        paperPicker = nil
        dismiss(picker)
    }

    private func applyPaper(
        at index: Int,
        style: String,
        color: String,
        size: (width: Double, height: Double)?
    ) {
        guard canEditPages, isUndamagedPage(index), let actions = pageActions else { return }
        setLayersAside()
        do {
            if try actions.setPaper(at: index, style: style, color: color, size: size) {
                canvasViewController.reveal(page: index)
            }
        } catch {
            presentError(error)
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let action = menuItem.action else { return false }
        switch action {
        case #selector(toggleEditorBar(_:)):
            menuItem.title = state.barHidden ? "Show Toolbar" : "Hide Toolbar"
            return true
        case #selector(togglePagesSidebar(_:)):
            menuItem.title = showsPages ? "Hide Pages" : "Show Pages"
            return notebook != nil && notebook?.model.isWhiteboard != true
        case #selector(insertPageAfter(_:)):
            return canEditPages
        case #selector(duplicatePage(_:)):
            return canEditPages && isUndamagedPage(currentPageIndex)
        case #selector(deletePage(_:)):
            return canEditPages && (notebook?.model.pages.count ?? 0) > 1
        case #selector(choosePaperStyle(_:)):
            guard canEditPages, isUndamagedPage(currentPageIndex), let notebook,
                  case .solid = notebook.model.pages[currentPageIndex].background else { return false }
            return true
        case #selector(showLayers(_:)):
            return notebook != nil
        case #selector(toggleBookmark(_:)):
            menuItem.title = isPageBookmarked(currentPageIndex) ? "Remove Bookmark" : "Bookmark This Page"
            guard let notebook, !notebook.isReadOnly, !notebook.model.isWhiteboard else { return false }
            return notebook.model.pages.indices.contains(currentPageIndex)
        case #selector(showContents(_:)):
            guard let notebook else { return false }
            return !notebook.model.isWhiteboard
        case #selector(selectPenTool(_:)): return mark(menuItem, state.tool == .pen)
        case #selector(selectHighlighterTool(_:)): return mark(menuItem, state.tool == .highlighter)
        case #selector(selectEraserTool(_:)): return mark(menuItem, state.tool == .eraser)
        case #selector(selectShapesTool(_:)): return mark(menuItem, state.tool == .shape)
        case #selector(selectTextTool(_:)): return mark(menuItem, state.tool == .text)
        case #selector(selectSelectTool(_:)): return mark(menuItem, state.tool == .select)
        case #selector(selectLaserTool(_:)): return mark(menuItem, state.tool == .laser)
        case #selector(insertLatex(_:)): return mark(menuItem, state.tool == .latex)
        case #selector(selectRulerTool(_:)): return mark(menuItem, state.rulerOn)
        case #selector(insertImage(_:)):
            // A whiteboard has a page too, so this is not `canEditPages` (which excludes it).
            guard let notebook, !notebook.isReadOnly,
                  notebook.model.pages.indices.contains(currentPageIndex) else { return false }
            let page = notebook.model.pages[currentPageIndex]
            page.load()
            return page.damage == nil
        default:
            return false
        }
    }

    private func mark(_ item: NSMenuItem, _ on: Bool) -> Bool {
        item.state = on ? .on : .off
        return true
    }

    /// Shows a tool's options popover as the second click on its button would. Screenshot runs
    /// use it (`-kallioOpenPopover pen`).
    func openToolPopover(_ tool: EditorTool) {
        guard EditorTool.popoverTools.contains(tool) else { return }
        state.tool = tool
        state.toolPopoverOpen = true
    }

    // MARK: - Layers & Bookmarks

    // MARK: Layers (PAG-11–PAG-16)

    /// Journal → Layers… and the File menu: the Layers panel for the page on screen.
    @objc func showLayers(_ sender: Any?) {
        guard notebook != nil, layersController == nil else { return }
        let controller = LayersPanelController()
        wire(controller.panel)
        controller.onClose = { [weak self] in self?.closeLayersPanel() }
        layersController = controller
        reloadLayersPanel()
        if !state.barHidden, let window = barContainer.window, window.isVisible, barContainer.bounds.height > 1 {
            let popover = NSPopover()
            popover.behavior = .semitransient
            popover.contentViewController = controller
            popover.contentSize = controller.preferredContentSize
            popover.delegate = self
            popover.show(
                relativeTo: NSRect(x: 78, y: 0, width: 32, height: barContainer.bounds.height),
                of: barContainer,
                preferredEdge: .maxY
            )
            layersPopover = popover
        } else {
            controller.panel.showsCloseButton = true
            presentAsSheet(controller)
        }
    }

    private func closeLayersPanel() {
        layersPopover?.close()
        layersPopover = nil
        if let controller = layersController, controller.presentingViewController != nil {
            dismiss(controller)
        }
        layersController = nil
    }

    /// The panel's buttons land here. Each mutation goes through `LayerActions`, one undo step.
    private func wire(_ panel: LayersPanelView) {
        panel.onAdd = { [weak self] page in self?.addLayerOnPage(page) }
        panel.onSelect = { [weak self] page, index in self?.selectLayerOnPage(page, index) }
        panel.onRename = { [weak self] page, index, name in self?.renameLayerOnPage(page, index, name) }
        panel.onToggle = { [weak self] page, index in self?.toggleLayerOnPage(page, index) }
        panel.onMove = { [weak self] page, index, to in self?.moveLayerOnPage(page, index, to: to) }
        panel.onAskDelete = { [weak self] page, index in self?.askDeleteLayerOnPage(page, index) }
    }

    private var layerActions: LayerActions? {
        guard let notebook, let ink = canvasViewController.ink else { return nil }
        return LayerActions(
            model: notebook.model,
            push: { step, pages in ink.pushStructure(step, pages: pages) },
            visibilityChanged: { [weak self] index in
                notebook.noteEdit()
                self?.canvasViewController.pageDidChange(index)
                self?.canvasViewController.schedulePreviewRefresh(page: index)
            },
            isEditable: { [weak notebook] page in
                guard let notebook, !notebook.isReadOnly else { return false }
                // A lazy page has to be read before it can say whether it is damaged.
                page.load()
                return page.damage == nil
            }
        )
    }

    /// An open text box and the selection would fight a new layout (card 015 M1).
    private func setLayersAside() {
        canvasViewController.textTool?.commit()
        canvasViewController.selection?.clear()
    }

    /// Shows the page the canvas is on in the open panel; the panel follows a page change.
    private func reloadLayersPanel() {
        guard let controller = layersController, let notebook else { return }
        let index = currentPageIndex
        guard notebook.model.pages.indices.contains(index) else { return }
        let page = notebook.model.pages[index]
        page.load()
        controller.reload(page: page, index: index, editable: layerEditAllowed(page))
    }

    private func layerEditAllowed(_ page: Page) -> Bool {
        guard let notebook else { return false }
        return !notebook.isReadOnly && page.damage == nil
    }

    private func addLayerOnPage(_ page: Int) {
        setLayersAside()
        guard let actions = layerActions else { return }
        _ = actions.add(page)
    }

    private func selectLayerOnPage(_ page: Int, _ index: Int) {
        setLayersAside()
        guard let actions = layerActions else { return }
        _ = actions.select(page, index)
        reloadLayersPanel()
    }

    private func renameLayerOnPage(_ page: Int, _ index: Int, _ name: String) {
        setLayersAside()
        guard let actions = layerActions else { return }
        _ = actions.rename(page, index, name)
    }

    private func toggleLayerOnPage(_ page: Int, _ index: Int) {
        setLayersAside()
        guard let actions = layerActions else { return }
        _ = actions.toggle(page, index)
        reloadLayersPanel()
    }

    private func moveLayerOnPage(_ page: Int, _ index: Int, to destination: Int) {
        setLayersAside()
        guard let actions = layerActions else { return }
        _ = actions.move(page, index, to: destination)
    }

    /// Deleting a layer with something on it asks first; an empty one goes at once. The panel is
    /// closed around the alert and opened again after it, so the two cannot race (card 015 M2).
    private func askDeleteLayerOnPage(_ page: Int, _ index: Int) {
        guard let notebook, notebook.model.pages.indices.contains(page) else { return }
        let modelPage = notebook.model.pages[page]
        modelPage.load()
        guard modelPage.layers.indices.contains(index), layerEditAllowed(modelPage) else { return }
        let layer = modelPage.layers[index]
        guard !layer.elements.isEmpty else {
            applyDeleteLayerOnPage(page, index)
            return
        }
        let name = layer.name ?? "Layer \(index + 1)"
        let window = view.window
        closeLayersPanel()
        let alert = NSAlert()
        alert.messageText = "Delete layer \"\(name)\"?"
        alert.informativeText = "You can undo this."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self else { return }
            if response == .alertFirstButtonReturn {
                self.applyDeleteLayerOnPage(page, index)
            }
            self.showLayers(nil)
        }
        if let window {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }

    private func applyDeleteLayerOnPage(_ page: Int, _ index: Int) {
        setLayersAside()
        guard let actions = layerActions else { return }
        _ = actions.delete(page, index)
    }

    // MARK: Bookmarks (PDF-10)

    /// The storage key of a notebook that is not a `.kallio` file: its name and page count.
    private var bookmarkKey: String {
        guard let notebook else { return "" }
        let name = notebook.fileURL?.lastPathComponent ?? notebook.displayName ?? "Untitled"
        return MacBookmarkStore.key(notebookId: nil, filename: name, count: notebook.model.pages.count)
    }

    private func loadBookmarks() {
        guard let notebook else { return }
        // A `.kallio` keeps them in the file; an import keeps them in UserDefaults as well.
        let defaultsKey = notebook.kallioNotebook == nil ? bookmarkKey : nil
        canvasViewController.loadBookmarks(defaultsKey: defaultsKey)
    }

    /// Pages moved, added or deleted: write the indexes again, at the key the page count makes.
    private func saveBookmarkIndexes() {
        guard let notebook else { return }
        canvasViewController.bookmarks.save(pages: notebook.model.pages, key: bookmarkKey)
    }

    private func bookmarksDidChange() {
        pagesSidebar.reload()
    }

    private func isPageBookmarked(_ index: Int) -> Bool {
        guard let pages = notebook?.model.pages, pages.indices.contains(index) else { return false }
        return canvasViewController.bookmarks.has(pages[index])
    }

    private func toggleBookmarkOnPage(_ index: Int, announce: Bool = false) {
        canvasViewController.toggleBookmark(index, announce: announce)
    }

    /// Navigation → Bookmark This Page / Remove Bookmark (⌘D).
    @objc func toggleBookmark(_ sender: Any?) {
        toggleBookmarkOnPage(currentPageIndex, announce: true)
    }

    private func setBookmarkLabel(_ label: String, for index: Int) {
        guard let notebook, !notebook.isReadOnly else { return }
        let pages = notebook.model.pages
        guard pages.indices.contains(index) else { return }
        let page = pages[index]
        guard canvasViewController.bookmarks.has(page),
              canvasViewController.bookmarks.label(page) != label else { return }
        canvasViewController.bookmarks.set(page, label: label, pages: pages)
        canvasViewController.bookmarksDidChange()
    }

    /// Navigation → Contents: reveals the sidebar and shows the PDF's table of contents.
    @objc func showContents(_ sender: Any?) {
        guard let notebook, !notebook.model.isWhiteboard else { return }
        if !showsPages {
            UserDefaults.standard.set(true, forKey: Self.pagesVisibleKey)
            applyPagesVisibility()
        }
        pagesSidebar.select(.contents)
        focusCanvas()
    }

    // MARK: Screenshots

    /// `-kallioShowLayers`: the panel open, on a page with a few layers to look at.
    func showLayersForShot() {
        seedLayersForShot()
        showLayers(nil)
    }

    /// `-kallioSidebarTab bookmarks`: the sidebar on that tab for the shot.
    func showSidebarTabForShot(_ tab: PagesSidebarViewController.Tab) {
        pagesSidebar.select(tab)
    }

    /// `-kallioBookmarkPages 1,2`: bookmarks pages in memory, so the shot shows the ribbon and the
    /// list without writing a UserDefaults key.
    func seedBookmarksForShot(_ indexes: [Int]) {
        guard let notebook else { return }
        let pages = notebook.model.pages
        for index in indexes where pages.indices.contains(index) {
            canvasViewController.bookmarks.mark(pages[index])
        }
        canvasViewController.bookmarksDidChange()
    }

    /// A screenshot page reads better with more than one layer than with the empty original.
    private func seedLayersForShot() {
        guard let notebook, notebook.model.pages.indices.contains(currentPageIndex) else { return }
        let index = currentPageIndex
        for name in ["Highlights", "Notes"] {
            _ = try? addLayer(notebook.model, pageIndex: index, placement: .above)
            let layers = notebook.model.pages[index].layers
            if let last = layers.indices.last {
                _ = try? renameLayer(notebook.model, pageIndex: index, last, name)
            }
        }
        canvasViewController.pageDidChange(index)
        reloadLayersPanel()
    }

    // MARK: - Document

    /// Shows the notebook's current model from the top: on attach, and after a revert.
    func reloadNotebook() {
        announcedDamagedPage = false
        // The old notebook's bookmarks must not be written into the new one.
        canvasViewController.bookmarks.unload()
        if let notebook {
            canvasViewController.load(notebook)
            pagesSidebar.notebook = notebook
            loadBookmarks()
        } else {
            canvasViewController.unload()
            pagesSidebar.notebook = nil
        }
        applyPagesVisibility()
    }

    // MARK: - Damaged pages

    /// Spec §8: one non-blocking sheet per open notebook, the first time a damaged page shows.
    /// Tests, screenshots and benchmarks never get a sheet (it would block the run).
    private func announceDamagedPage() {
        guard !announcedDamagedPage else { return }
        announcedDamagedPage = true
        guard let window = view.window, !LaunchArgs.isAutomatedRun else { return }
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = KallioMessage.damagedPageTitle
        alert.informativeText = KallioMessage.damagedPageBody
        alert.beginSheetModal(for: window)
    }

    // MARK: - Drag and drop

    /// Only a notebook or a PDF is accepted; anything else refuses the drop.
    private func dropOperation(for info: NSDraggingInfo) -> NSDragOperation {
        let urls = Self.fileURLs(from: info)
        guard !urls.isEmpty, urls.allSatisfy(Self.isNotebookOrPDF) else { return [] }
        return .copy
    }

    private func performDrop(_ info: NSDraggingInfo) -> Bool {
        guard dropOperation(for: info) != [] else { return false }
        for url in Self.fileURLs(from: info) {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                guard let error else { return }
                DispatchQueue.main.async { _ = NSApp.presentError(error) }
            }
        }
        return true
    }

    private static func fileURLs(from info: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let objects = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options)
        return objects as? [URL] ?? []
    }

    private static func isNotebookOrPDF(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ["kallio", "xopp", "xoj", "pdf"].contains(ext)
    }
}

extension EditorViewController: NSPopoverDelegate {
    /// The user clicked away from the Layers popover: it is gone for good.
    func popoverDidClose(_ notification: Notification) {
        guard (notification.object as? NSPopover) === layersPopover else { return }
        layersPopover = nil
        layersController = nil
    }
}

extension EditorTool {
    /// The tools whose second click opens an options popover.
    static let popoverTools: Set<EditorTool> = [.pen, .highlighter, .eraser, .shape, .select, .text]
}

/// The editor's root view: it accepts file drops and forwards them to the controller.
private final class DropView: NSView {
    var onDragIn: ((NSDraggingInfo) -> NSDragOperation)?
    var onDrop: ((NSDraggingInfo) -> Bool)?

    init() {
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragIn?(sender) ?? []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragIn?(sender) ?? []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDrop?(sender) ?? false
    }
}

/// A view that paints itself with a dynamic colour, so it follows light and dark.
class ColorFillView: NSView {
    var fillColor: NSColor {
        didSet { needsDisplay = true }
    }

    init(fillColor: NSColor) {
        self.fillColor = fillColor
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        // A dynamic colour only resolves against the appearance that is current while
        // drawing, so the layer gets the light or dark value, not the launch-time one.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = fillColor.cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// UI_SPEC colours. Light value first, dark value second.
enum Palette {
    static let bar = color(light: 0xF7F8FA, dark: 0x1F2430)
    static let line = color(light: 0xDFE3EA, dark: 0x343B4C)
    static let canvasDesk = color(light: 0xD5D8E0, dark: 0x141821)
    static let ink = color(light: 0x1B1F2A, dark: 0xF4F6FB)
    static let muted = color(light: 0x4F566A, dark: 0xC5CADA)
    static let accent = color(light: 0x2F62E6, dark: 0x3B6BF0)

    static func color(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return srgb(isDark ? dark : light)
        }
    }

    private static func srgb(_ hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
