import KallioEditor
import UIKit
import XoppCore
import XoppRender

extension CanvasViewController {
    func layoutStructureChrome() {
        if layerPanel.superview == nil {
            view.addSubview(layerPanel)
            view.addSubview(pageSidebar)
        }
        if !structureWired {
            structureWired = true
            wireStructureChrome()
        }
        let top = view.safeAreaInsets.top + (toolbar.isHidden ? 0 : EditorToolbar.barHeight)
        let height = max(0, view.bounds.height - top - view.safeAreaInsets.bottom)
        let layerWidth = min(376, view.bounds.width - 16)
        let layerInset: CGFloat = layerWidth < 376 ? 8 : 12
        layerPanel.frame = CGRect(x: view.bounds.width - layerWidth - layerInset, y: top + 8, width: layerWidth, height: min(360, height - 16))
        pageSidebar.frame = CGRect(x: 0, y: top, width: PageSidebar.width, height: height)
        view.bringSubviewToFront(layerPanel)
        view.bringSubviewToFront(pageSidebar)
        view.bringSubviewToFront(toolbar)
        latex?.keepOnTop()
    }

    func wireStructureChrome() {
        FileMenu.pageHandler = { [weak self] command in self?.runPageCommand(command) }
        FileMenu.canDeletePage = { [weak self] in (self?.document.pages.count ?? 0) > 1 }
        FileMenu.canMoveUp = { [weak self] in (self?.currentPageIndex ?? 0) > 0 }
        FileMenu.canChangePaper = { [weak self] in
            guard let self else { return false }
            return self.canChangePaper(self.currentPageIndex)
        }
        FileMenu.canMoveDown = { [weak self] in
            guard let self else { return false }
            return self.currentPageIndex < self.document.pages.count - 1
        }
        FileMenu.isWhiteboard = { [weak self] in self?.document.isWhiteboard == true }
        FileMenu.isCurrentBookmarked = { [weak self] in
            guard let self, self.document.pages.indices.contains(self.currentPageIndex) else { return false }
            return self.bookmarks.has(self.document.pages[self.currentPageIndex])
        }
        if let button = toolbar.subviews.compactMap({ $0 as? UIButton }).first(where: { $0.accessibilityIdentifier == "toolbar-pages" }),
           button.allTargets.isEmpty {
            button.addTarget(self, action: #selector(togglePageSidebar), for: .touchUpInside)
        }
        layerPanel.onAdd = { [weak self] page in self?.addLayerAbove(page) }
        layerPanel.onSelect = { [weak self] page, index in self?.selectLayer(page, index) }
        layerPanel.onRename = { [weak self] page, index, name in self?.applyRename(page, index, name) }
        layerPanel.onToggle = { [weak self] page, index in self?.toggleLayer(page, index) }
        layerPanel.onMove = { [weak self] page, from, to in self?.applyMoveLayer(page, from, to) }
        layerPanel.onAskDelete = { [weak self] page, index in self?.askDeleteLayer(page, index) }
        pageSidebar.imageForPage = { [weak self] page in self?.thumbnail(page) }
        pageSidebar.onNeedImage = { [weak self] page in self?.requestThumbnail(page) }
        pageSidebar.onJump = { [weak self] page in self?.jumpToPage(page) }
        pageSidebar.onToggle = { [weak self] page in self?.togglePageSelection(page) }
        pageSidebar.onMove = { [weak self] from, to in self?.reorderPages(from: from, to: to) }
        pageSidebar.onMoveMany = { [weak self] indexes, to in self?.reorderPages(indexes, to: to) }
        pageSidebar.onEndDisplaying = { [weak self] page in self?.cancelSidebarPreview(page) }
        pageSidebar.onAdd = { [weak self] in self?.presentTemplatePicker(after: self?.currentPageIndex ?? 0) }
        pageSidebar.onDeleteSelection = { [weak self] in self?.deleteSelectedPages() }
        pageSidebar.onPageAction = { [weak self] page, command in self?.runPageCommand(command, page: page) }
        pageSidebar.isBookmarked = { [weak self] index in
            guard let self, self.document.pages.indices.contains(index) else { return false }
            return self.bookmarks.has(self.document.pages[index])
        }
        pageSidebar.onTab = { [weak self] _ in
            self?.refreshStructureChrome()
            self?.publishDebug()
        }
        pageSidebar.outlinePanel.onJump = { [weak self] index in self?.jumpToPage(index) }
        pageSidebar.outlinePanel.onChanged = { [weak self] in self?.publishDebug() }
        pageSidebar.outlinePanel.onBookmarks = { [weak self] in self?.pageSidebar.select(.bookmarks) }
        pageSidebar.outlinePanel.modelPage = { [weak self] pdfPage in
            guard let self else { return nil }
            return PdfOutline.modelPage(self.document.pages, pdfPage: pdfPage)
        }
        pageSidebar.bookmarkPanel.onJump = { [weak self] index in self?.jumpToPage(index) }
        pageSidebar.bookmarkPanel.imageForPage = { [weak self] page in self?.thumbnail(page) }
        pageSidebar.bookmarkPanel.onNeedImage = { [weak self] page in self?.requestThumbnail(page) }
        pageSidebar.bookmarkPanel.onToggle = { [weak self] index in self?.toggleBookmark(index) }
        pageSidebar.bookmarkPanel.onLabel = { [weak self] index, label in
            guard let self, self.notebookAcceptsEdit(), self.document.pages.indices.contains(index) else { return }
            let page = self.document.pages[index]
            guard self.bookmarks.has(page), self.bookmarks.label(page) != label else { return }
            self.bookmarks.set(page, label: label, pages: self.document.pages)
            self.publishDebug()
        }
        onPreviewStored = { [weak self] page, _ in
            self?.pageSidebar.noteImage(page)
            self?.findResults.noteImage(page)
            self?.pageSidebar.bookmarkPanel.noteImage(page)
        }
    }

    @objc func togglePageSidebar() {
        // A whiteboard has no pages to list (web #30).
        if document.isWhiteboard {
            pageSidebar.isHidden = true
            return
        }
        pageSidebar.isHidden.toggle()
        if !pageSidebar.isHidden { refreshStructureChrome() }
        publishDebug()
    }

    func noteWorkingPage(_ page: Int) {
        guard document.pages.indices.contains(page) else { return }
        focusPage = page
        focusIndicator = currentPageIndex
    }

    /// The page the layer panel is about: the selection's page, else the page under the
    /// last pen while the indicator has not moved, else the indicator page.
    func workingPageIndex() -> Int {
        if let page = selection?.selection?.pageIndex, document.pages.indices.contains(page) {
            return page
        }
        let indicator = currentPageIndex
        if let focusPage, focusIndicator == indicator, document.pages.indices.contains(focusPage) {
            return focusPage
        }
        return indicator
    }

    func refreshStructureChrome() {
        let page = workingPageIndex()
        if !layerPanel.isHidden, document.pages.indices.contains(page) {
            layerPanel.reload(document.pages[page], index: page)
        }
        if !pageSidebar.isHidden {
            pageSidebar.pageCount = document.pages.count
            pageSidebar.current = currentPageIndex
            switch pageSidebar.tab {
            case .pages:
                pageSidebar.reload()
            case .outline:
                pageSidebar.outlinePanel.load(pdfURL: rasterizer.pdfDocument?.url, current: currentPageIndex)
            case .bookmarks:
                reloadBookmarkPanel()
            }
        }
    }

    var currentPageIndex: Int {
        guard !document.pages.isEmpty else { return 0 }
        return min(max(0, scrollView.pageNearestCenter), document.pages.count - 1)
    }

    func runPageCommand(_ command: PageCommand, page explicit: Int? = nil) {
        if document.isWhiteboard, command != .layers { return }
        if command != .sidebar && command != .layers {
            guard notebookAcceptsEdit() else { return }
        }
        let page = explicit ?? currentPageIndex
        switch command {
        case .insertBefore:
            insertPage(at: page, like: page)
        case .insertAfter:
            insertPage(at: page + 1, like: page)
        case .duplicate:
            duplicate(page)
        case .delete:
            askDeletePage(page)
        case .moveUp:
            moveOnePage(from: page, to: page - 1)
        case .moveDown:
            moveOnePage(from: page, to: page + 1)
        case .layers:
            showLayers()
        case .sidebar:
            pageSidebar.isHidden = false
            refreshStructureChrome()
        case .addPage:
            presentTemplatePicker(after: page)
        case .paper:
            presentPaperPicker(for: page)
        case .bookmark:
            // From the File menu (no page given) the change may be off screen: say what happened.
            toggleBookmark(page, announce: explicit == nil)
        case .appendPdf:
            presentAppendPdf()
        }
    }

    // MARK: - Bookmarks (PDF-10)

    var bookmarkKey: String {
        let name = session?.title ?? rasterizer.pdfDocument?.url.lastPathComponent ?? "Untitled"
        return BookmarkStore.key(notebookId: session?.notebookId, filename: name, count: document.pages.count)
    }

    func loadBookmarks() {
        if let session, session.notebook != nil {
            bookmarks.load(labelsByPageId: session.bookmarkLabels, pages: document.pages) { [weak session] in
                session?.setBookmarks($0)
            }
        } else {
            bookmarks.load(key: bookmarkKey, pages: document.pages)
        }
    }

    /// Pages moved, added or deleted: write the new indexes (and the key, which has the page
    /// count for a file without an id).
    func saveBookmarkIndexes() {
        bookmarks.save(pages: document.pages, key: bookmarkKey)
    }

    /// `announce`: show the short message at the bottom of the canvas.
    func toggleBookmark(_ index: Int, announce: Bool = false) {
        guard notebookAcceptsEdit(), document.pages.indices.contains(index) else { return }
        bookmarks.toggle(document.pages[index], pages: document.pages)
        ribbons.update()
        if announce {
            showBookmarkToast(bookmarks.has(document.pages[index]) ? "Page \(index + 1) bookmarked" : "Bookmark removed")
        }
        if !pageSidebar.isHidden {
            pageSidebar.reload()
            if pageSidebar.tab == .bookmarks { reloadBookmarkPanel() }
        }
        publishDebug()
    }

    func showBookmarkToast(_ message: String, hold: Bool = false) {
        // Above the floating page number, which stands in while the toolbar is hidden.
        let lift: CGFloat = toolbar.isHidden ? 60 : 16
        bookmarkToast.show(message, in: view, bottom: view.safeAreaInsets.bottom + lift, hold: hold)
        // The message leaves on its own: publish again so the debug state follows.
        DispatchQueue.main.asyncAfter(deadline: .now() + BookmarkToast.seconds + 0.3) { [weak self] in
            self?.publishDebug()
        }
    }

    func reloadBookmarkPanel() {
        let pages = document.pages
        let marks = bookmarks.indexes(in: pages).map { index in
            BookmarkPanelView.Mark(
                page: index,
                name: bookmarks.label(pages[index]) ?? "",
                paper: CGSize(width: pages[index].width, height: pages[index].height)
            )
        }
        let current = currentPageIndex
        let marked = pages.indices.contains(current) && bookmarks.has(pages[current])
        pageSidebar.bookmarkPanel.reload(current: current, currentMarked: marked, marks: marks)
    }

    func showLayers() {
        layerPanel.isHidden = false
        layoutStructureChrome()
        refreshStructureChrome()
    }

    func addLayerAbove(_ page: Int) {
        guard pageIndexAcceptsEdit(page) else { return }
        guard let step = try? addLayer(document, pageIndex: page, placement: .above) else { return }
        commitStructure(step, focus: page)
    }

    func selectLayer(_ pageIndex: Int, _ index: Int) {
        guard document.pages.indices.contains(pageIndex) else { return }
        let page = document.pages[pageIndex]
        guard page.layers.indices.contains(index) else { return }
        page.activeLayer = index
        if !page.layers[index].visible, pageIndexAcceptsEdit(pageIndex) {
            setLayerVisible(page, index, true)
            session?.noteMetadataEdit()
            redraw(pageIndex)
        }
        refreshStructureChrome()
        publishDebug()
    }

    func applyRename(_ page: Int, _ index: Int, _ name: String) {
        guard pageIndexAcceptsEdit(page) else { return }
        guard let step = try? renameLayer(document, pageIndex: page, index, name) else { return }
        commitStructure(step, focus: page)
    }

    func toggleLayer(_ pageIndex: Int, _ index: Int) {
        guard pageIndexAcceptsEdit(pageIndex) else { return }
        let page = document.pages[pageIndex]
        guard page.layers.indices.contains(index) else { return }
        setLayerVisible(page, index, !page.layers[index].visible)
        session?.noteMetadataEdit()
        redraw(pageIndex)
        refreshStructureChrome()
        publishDebug()
    }

    func applyMoveLayer(_ page: Int, _ from: Int, _ to: Int) {
        guard pageIndexAcceptsEdit(page) else { return }
        guard let step = try? moveLayer(document, pageIndex: page, from: from, to: to) else { return }
        commitStructure(step, focus: page)
    }

    func askDeleteLayer(_ page: Int, _ index: Int) {
        guard pageIndexAcceptsEdit(page), document.pages[page].layers.count > 1 else { return }
        confirm("Delete this layer?", confirmTitle: "Delete layer") { [weak self] in
            self?.applyDeleteLayer(page, index)
        }
    }

    func applyDeleteLayer(_ page: Int, _ index: Int) {
        guard pageIndexAcceptsEdit(page) else { return }
        guard let step = try? deleteLayer(document, pageIndex: page, index) else { return }
        commitStructure(step, focus: page)
    }

    func insertPage(at index: Int, like: Int) {
        guard notebookAcceptsEdit() else { return }
        guard let step = try? insertBlankPage(document, index, like: like) else { return }
        commitStructure(step, focus: index)
    }

    func duplicate(_ index: Int) {
        guard notebookAcceptsEdit() else { return }
        guard let step = try? duplicatePage(document, index) else { return }
        commitStructure(step, focus: index + 1)
    }

    func askDeletePage(_ index: Int) {
        guard notebookAcceptsEdit(), document.pages.count > 1 else { return }
        confirm("Delete this page?", confirmTitle: "Delete page") { [weak self] in
            guard let self, self.notebookAcceptsEdit(), let step = deletePage(self.document, index) else { return }
            let focus = min(index, self.document.pages.count - 1)
            self.commitStructure(step, focus: focus)
        }
    }

    func moveOnePage(from: Int, to: Int) {
        guard notebookAcceptsEdit() else { return }
        guard let step = movePage(document, from: from, to: to) else { return }
        commitStructure(step, focus: to)
    }

    func reorderPages(from: Int, to: Int) {
        reorderPages([from], to: to)
    }

    /// One drop rule for a single page and a selection: moving down inserts after the
    /// target cell, moving up inserts before it.
    func reorderPages(_ indexes: [Int], to: Int) {
        guard notebookAcceptsEdit() else { return }
        let sorted = indexes.sorted()
        guard let first = sorted.first else { return }
        let gap = to > first ? to + 1 : to
        guard let move = movePages(document, indexes, to: gap) else { return }
        pageSidebar.selected.removeAll()
        commitStructure(move.step, focus: nil)
    }

    func deleteSelectedPages() {
        guard notebookAcceptsEdit() else { return }
        let indexes = Array(pageSidebar.selected)
        guard let step = deletePages(document, indexes) else { return }
        pageSidebar.selected.removeAll()
        commitStructure(step, focus: currentPageIndex)
    }

    func togglePageSelection(_ index: Int) {
        if pageSidebar.selected.contains(index) {
            pageSidebar.selected.remove(index)
        } else {
            pageSidebar.selected.insert(index)
        }
        pageSidebar.reload()
    }

    func presentTemplatePicker(after index: Int) {
        guard notebookAcceptsEdit() else { return }
        let picker = TemplatePicker()
        picker.modalPresentationStyle = .formSheet
        picker.preferredContentSize = CGSize(width: 420, height: 360)
        picker.onInsert = { [weak self, weak picker] template in
            picker?.dismiss(animated: true)
            self?.insertTemplate(template, after: index)
        }
        present(picker, animated: true)
    }

    /// PAG-08: solid pages only; a PDF or image page keeps its background.
    func canChangePaper(_ index: Int) -> Bool {
        guard document.pages.indices.contains(index), !document.isWhiteboard else { return false }
        if case .solid = document.pages[index].background { return true }
        return false
    }

    func presentPaperPicker(for index: Int) {
        guard canChangePaper(index), case .solid(let rgba, let style, _) = document.pages[index].background else { return }
        let page = document.pages[index]
        let colorId = templateColors.first { $0.color == rgba }?.id ?? "white"
        let picker = PagePaperPicker(style: style, color: colorId, width: page.width, height: page.height)
        picker.modalPresentationStyle = .formSheet
        picker.onApply = { [weak self, weak picker] style, color, size in
            picker?.dismiss(animated: true)
            guard let self, let step = try? changePagePaper(self.document, index, style: style, color: color, size: size) else { return }
            self.commitStructure(step, focus: index)
        }
        present(picker, animated: true)
    }

    func insertTemplate(_ template: PageTemplate, after index: Int) {
        guard let step = try? insertTemplatePage(document, index + 1, like: index, template) else { return }
        commitStructure(step, focus: index + 1)
    }

    func requestThumbnail(_ page: Int) {
        _ = enqueuePreview(page: page, priority: RasterPriority.sidebarThumbnail, attach: false)
    }

    func jumpToPage(_ index: Int) {
        guard document.pages.indices.contains(index) else { return }
        scrollView.revealPage(index)
        markFrameDirty()
        sync(.settled)
        refreshStructureChrome()
        publishDebug()
    }

    func cancelSidebarPreview(_ page: Int) {
        let center = scrollView.pageNearestCenter
        if abs(page - center) <= 3 { return }
        let id = previewIdentifier(page)
        guard !id.isEmpty else { return }
        rasterizer.cancel(id: id)
    }

    func commitStructure(_ step: StructureStep, focus: Int?) {
        selection?.clear()
        pageSidebar.selected.removeAll()
        coordinator.pushStructure(step, pages: Array(document.pages.indices))
        cachedStrokeCounts = nil
        flushPageIndexCaches()
        if document.isWhiteboard {
            // One page: a layer change keeps the user's place on the board.
        } else if let focus, document.pages.indices.contains(focus) {
            scrollView.revealPage(focus)
        } else if !document.pages.isEmpty, scrollView.pageNearestCenter >= document.pages.count {
            scrollView.revealPage(document.pages.count - 1)
        }
        markFrameDirty()
        sync(.settled)
        refreshStructureChrome()
        publishDebug()
    }

    func redraw(_ page: Int) {
        cachedStrokeCounts = nil
        publishHashes = true
        invalidatePageTiles(page)
        markFrameDirty()
        sync(.settled)
    }

    func thumbnail(_ page: Int) -> CGImage? {
        guard document.pages.indices.contains(page) else { return nil }
        let model = document.pages[page]
        return previews.image(page: page, revision: model.revision, structure: document.structureGeneration)
    }

    func confirm(_ title: String, confirmTitle: String, action: @escaping () -> Void) {
        let alert = UIAlertController(title: title, message: "This can be undone.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: confirmTitle, style: .destructive) { _ in action() })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    static func markedPagesDocument() -> XoppDocument? {
        let pages = (1...3).map { number in
            """
            <page width="220" height="300">
            <background type="solid" color="#ffffffff" style="plain"/>
            <layer><text font="Sans" size="18" x="20" y="40">\(number)</text></layer>
            </page>
            """
        }.joined()
        let xml = """
        <?xml version="1.0" standalone="no"?>
        <xournal creator="xournal-ios" fileversion="4">
        <title>Pages</title>
        \(pages)
        </xournal>
        """
        return try? readXopp(Data(xml.utf8))
    }

    static func launchInt(_ args: [String], _ flag: String) -> Int? {
        guard let index = args.firstIndex(of: flag), args.indices.contains(index + 1) else { return nil }
        return Int(args[index + 1])
    }

    func layerDump(_ pageIndex: Int) -> String {
        guard document.pages.indices.contains(pageIndex) else { return "" }
        return document.pages[pageIndex].layers.map { layer in
            let attrs = layer.node.attrs.map { "\($0.name)=\"\($0.value)\"" }.joined(separator: " ")
            return "<layer \(attrs)/>"
        }.joined()
    }

    func pageBackgrounds() -> String {
        document.pages.map { page in
            switch page.background {
            case .solid(let color, let style, _):
                return "solid:\(style):\(formatXoppColor(color, alpha: 255)):\(page.width)x\(page.height)"
            case .pdf:
                return "pdf:\(page.width)x\(page.height)"
            case .pixmap:
                return "pixmap:\(page.width)x\(page.height)"
            }
        }.joined(separator: "|")
    }

    func pageMarks() -> String {
        document.pages.map { page in
            // Debug state never loads a page.
            for layer in page.isLoaded ? page.layers : [] {
                for element in layer.elements {
                    if case .text(let box) = element { return box.text }
                }
            }
            return ""
        }.joined(separator: ",")
    }

    func writtenMarks() -> String {
        guard document.pages.count <= 6, document.pages.allSatisfy(\.isLoaded) else { return "" }
        let xml = String(decoding: document.saver.xml(document), as: UTF8.self)
        var marks: [String] = []
        var rest = xml[...]
        while let start = rest.range(of: "<text ") {
            rest = rest[start.upperBound...]
            guard let close = rest.range(of: ">"), let end = rest[close.upperBound...].range(of: "</text>") else { break }
            marks.append(String(rest[close.upperBound..<end.lowerBound]))
            rest = rest[end.upperBound...]
        }
        return marks.joined(separator: ",")
    }

    func visibleStrokeCounts() -> [Int] {
        document.pages.map { page in
            (page.isLoaded ? page.layers : []).reduce(0) { count, layer in
                guard layer.visible else { return count }
                return count + layer.elements.reduce(0) { $0 + ($1.stroke == nil ? 0 : 1) }
            }
        }
    }

    func rulingPixelCount() -> Int {
        let index = currentPageIndex
        guard document.pages.indices.contains(index) else { return 0 }
        let snapshot = PageSnapshot(page: document.pages[index])
        let pixelWidth = 160
        let pixelHeight = max(1, Int((Double(pixelWidth) * snapshot.height / max(snapshot.width, 1)).rounded()))
        guard let bitmap = BitmapContext(width: pixelWidth, height: pixelHeight) else { return 0 }
        PageRenderer.render(
            snapshot: snapshot,
            region: CGRect(x: 0, y: 0, width: snapshot.width, height: snapshot.height),
            scale: Double(pixelWidth) / max(snapshot.width, 1),
            into: bitmap,
            cache: rasterizer.images,
            assets: rasterizer.assets,
            pdf: nil
        )
        guard let image = bitmap.makeImage(), let data = image.dataProvider?.data else { return 0 }
        let bytes = CFDataGetBytePtr(data)
        let length = CFDataGetLength(data)
        guard let bytes else { return 0 }
        var ruled = 0
        var indexByte = 0
        while indexByte + 2 < length {
            if bytes[indexByte] < 230 || bytes[indexByte + 1] < 230 || bytes[indexByte + 2] < 230 {
                ruled += 1
            }
            indexByte += 4
        }
        return ruled
    }
}
