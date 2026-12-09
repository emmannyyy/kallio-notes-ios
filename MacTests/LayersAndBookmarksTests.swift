import AppKit
import PDFKit
import XCTest
import XoppCore
@testable import KallioMac

/// Card 015: the Layers panel's commands, the bookmark store, the on-page ribbon geometry and the
/// PDF contents tree.
final class LayersAndBookmarksTests: XCTestCase {
    private var pushes: [(step: StructureStep, pages: [Int])] = []
    private var visibility: [Int] = []
    private var editable = true

    override func setUp() {
        super.setUp()
        pushes = []
        visibility = []
        editable = true
    }

    // MARK: Helpers

    private func actions(_ document: XoppDocument, history: History) -> LayerActions {
        LayerActions(
            model: document,
            push: { [self] step, pages in
                history.pushStructure(step, document: document, pages: pages)
                pushes.append((step, pages))
            },
            visibilityChanged: { [self] page in visibility.append(page) },
            isEditable: { [self] _ in editable }
        )
    }

    private func threePages() throws -> XoppDocument {
        let document = blankLinedDocument()
        _ = try insertBlankPage(document, 1, like: 0)
        _ = try insertBlankPage(document, 2, like: 0)
        return document
    }

    private func testDefaults(_ name: String = UUID().uuidString) -> UserDefaults {
        let suite = "kallio.layers-bookmarks.\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    // MARK: Layers

    func testAddLayerIsOneUndoStepAndBumpsTheRevision() {
        let document = blankLinedDocument()
        let history = History()
        let layerActions = actions(document, history: history)
        let page = document.pages[0]
        let before = page.revision
        XCTAssertEqual(page.layers.count, 1)

        XCTAssertTrue(layerActions.add(0))

        XCTAssertEqual(page.layers.count, 2)
        XCTAssertEqual(pushes.count, 1)
        XCTAssertEqual(pushes.first?.pages, [0])
        XCTAssertGreaterThan(page.revision, before)

        _ = history.undo(document)
        XCTAssertEqual(page.layers.count, 1)
        _ = history.redo(document)
        XCTAssertEqual(page.layers.count, 2)
    }

    func testRenameIsUndoable() {
        let document = blankLinedDocument()
        let history = History()
        let layerActions = actions(document, history: history)
        let page = document.pages[0]
        XCTAssertNil(page.layers[0].name)

        XCTAssertTrue(layerActions.rename(0, 0, "Notes"))
        XCTAssertEqual(page.layers[0].name, "Notes")
        XCTAssertEqual(pushes.count, 1)

        _ = history.undo(document)
        XCTAssertNil(page.layers[0].name)
    }

    func testHidingALayerRepaintsAndIsNotAnUndoStep() {
        let document = blankLinedDocument()
        let layerActions = actions(document, history: History())
        let page = document.pages[0]
        let before = page.revision

        XCTAssertTrue(layerActions.toggle(0, 0))

        XCTAssertFalse(page.layers[0].visible)
        XCTAssertEqual(visibility, [0])
        XCTAssertTrue(pushes.isEmpty)
        XCTAssertGreaterThan(page.revision, before)

        XCTAssertTrue(layerActions.toggle(0, 0))
        XCTAssertTrue(page.layers[0].visible)
        XCTAssertEqual(visibility, [0, 0])
    }

    func testMovingALayerSwapsTheOrderAndUndoRestoresIt() {
        let document = blankLinedDocument()
        let history = History()
        let layerActions = actions(document, history: history)
        let page = document.pages[0]
        XCTAssertTrue(layerActions.add(0))
        XCTAssertTrue(layerActions.rename(0, 1, "Top"))
        let before = page.layers.map(\.name)

        XCTAssertTrue(layerActions.move(0, 0, to: 1))

        XCTAssertEqual(page.layers.count, 2)
        XCTAssertEqual(page.activeLayer, 1)
        _ = history.undo(document)
        XCTAssertEqual(page.layers.map(\.name), before)
    }

    func testDeletingTheOnlyLayerIsBlocked() {
        let document = blankLinedDocument()
        let layerActions = actions(document, history: History())
        let page = document.pages[0]

        XCTAssertFalse(layerActions.canDelete(0, 0))
        XCTAssertFalse(layerActions.delete(0, 0))

        XCTAssertEqual(page.layers.count, 1)
        XCTAssertTrue(pushes.isEmpty)
    }

    func testDeletingALayerIsUndoable() {
        let document = blankLinedDocument()
        let history = History()
        let layerActions = actions(document, history: history)
        let page = document.pages[0]
        XCTAssertTrue(layerActions.add(0))
        XCTAssertEqual(page.layers.count, 2)

        XCTAssertTrue(layerActions.delete(0, 1))

        XCTAssertEqual(page.layers.count, 1)
        _ = history.undo(document)
        XCTAssertEqual(page.layers.count, 2)
    }

    func testAReadOnlyPageRefusesEveryLayerCommand() {
        editable = false
        let document = blankLinedDocument()
        let layerActions = actions(document, history: History())
        let page = document.pages[0]

        XCTAssertFalse(layerActions.add(0))
        XCTAssertFalse(layerActions.rename(0, 0, "Notes"))
        XCTAssertFalse(layerActions.toggle(0, 0))
        XCTAssertFalse(layerActions.move(0, 0, to: 1))
        XCTAssertFalse(layerActions.delete(0, 0))
        XCTAssertFalse(layerActions.select(0, 0))

        XCTAssertEqual(page.layers.count, 1)
        XCTAssertTrue(page.layers[0].visible)
        XCTAssertTrue(pushes.isEmpty)
        XCTAssertTrue(visibility.isEmpty)
    }

    func testSelectingAHiddenLayerShowsIt() {
        let document = blankLinedDocument()
        let layerActions = actions(document, history: History())
        let page = document.pages[0]
        XCTAssertTrue(layerActions.toggle(0, 0))
        XCTAssertFalse(page.layers[0].visible)

        XCTAssertTrue(layerActions.select(0, 0))

        XCTAssertEqual(page.activeLayer, 0)
        XCTAssertTrue(page.layers[0].visible)
        XCTAssertEqual(visibility, [0, 0])
    }

    // MARK: Bookmarks

    func testToggleAddsAndRemoves() throws {
        let document = try threePages()
        let page = document.pages[0]
        let store = MacBookmarkStore(defaults: testDefaults())
        store.load(key: "file:test:3", pages: document.pages)

        XCTAssertFalse(store.has(page))
        store.toggle(page, pages: document.pages)
        XCTAssertTrue(store.has(page))
        XCTAssertEqual(store.label(page), "")
        XCTAssertEqual(store.indexes(in: document.pages), [0])

        store.toggle(page, pages: document.pages)
        XCTAssertFalse(store.has(page))
        XCTAssertEqual(store.indexes(in: document.pages), [])
    }

    func testMovingAPageKeepsItsBookmarkOnThePageObject() throws {
        let document = try threePages()
        let page = document.pages[0]
        let defaults = testDefaults()
        let store = MacBookmarkStore(defaults: defaults)
        store.load(key: "file:test:3", pages: document.pages)
        store.set(page, label: "", pages: document.pages)

        XCTAssertNotNil(movePage(document, from: 0, to: 2))
        XCTAssertTrue(store.has(page))
        XCTAssertEqual(store.indexes(in: document.pages), [2])

        // The stored indexes follow the move.
        store.save(pages: document.pages, key: "file:test:3")
        let fresh = MacBookmarkStore(defaults: defaults)
        fresh.load(key: "file:test:3", pages: document.pages)
        XCTAssertEqual(fresh.indexes(in: document.pages), [2])
    }

    func testLabelEditPersistsThroughUserDefaults() throws {
        let document = try threePages()
        let defaults = testDefaults()
        let store = MacBookmarkStore(defaults: defaults)
        store.load(key: "file:test:3", pages: document.pages)

        store.set(document.pages[1], label: "Chapter", pages: document.pages)

        XCTAssertNotNil(defaults.array(forKey: MacBookmarkStore.prefix + "file:test:3"))
        let fresh = MacBookmarkStore(defaults: defaults)
        fresh.load(key: "file:test:3", pages: document.pages)
        XCTAssertEqual(fresh.indexes(in: document.pages), [1])
        XCTAssertEqual(fresh.label(document.pages[1]), "Chapter")
    }

    func testKallioModeWritesLabelsByPageIdThroughTheCallback() throws {
        let document = try threePages()
        var saved: [String: String] = [:]
        let store = MacBookmarkStore(defaults: testDefaults())
        store.load(pages: document.pages, labelsByPageId: [:], defaultsKey: nil) { saved = $0 }

        store.toggle(document.pages[2], pages: document.pages)
        XCTAssertEqual(saved, [document.pages[2].id: ""])

        store.set(document.pages[2], label: "End", pages: document.pages)
        XCTAssertEqual(saved, [document.pages[2].id: "End"])

        store.set(document.pages[2], label: nil, pages: document.pages)
        XCTAssertEqual(saved, [:])
    }

    func testALoadedManifestLabelsItsPages() throws {
        let document = try threePages()
        let store = MacBookmarkStore(defaults: testDefaults())
        store.load(
            pages: document.pages,
            labelsByPageId: [document.pages[1].id: "Middle"],
            defaultsKey: nil
        ) { _ in }

        XCTAssertEqual(store.indexes(in: document.pages), [1])
        XCTAssertEqual(store.label(document.pages[1]), "Middle")
    }

    func testANewPaperKeepsTheBookmarkOnTheSamePageId() throws {
        let document = try threePages()
        let store = MacBookmarkStore(defaults: testDefaults())
        store.load(key: "file:test:3", pages: document.pages)
        store.set(document.pages[0], label: "Start", pages: document.pages)
        let old = document.pages[0]
        let id = old.id

        let step = try XCTUnwrap(changePagePaper(document, 0, style: "graph", color: templateColors[0].id))
        _ = step
        XCTAssertFalse(document.pages[0] === old)
        XCTAssertEqual(document.pages[0].id, id)

        store.save(pages: document.pages)

        XCTAssertEqual(store.indexes(in: document.pages), [0])
        XCTAssertEqual(store.label(document.pages[0]), "Start")
    }

    func testSaveBeforeLoadWritesNothing() throws {
        let document = try threePages()
        let defaults = testDefaults()
        let store = MacBookmarkStore(defaults: defaults)

        store.save(pages: document.pages, key: "file:test:3")

        XCTAssertNil(defaults.array(forKey: MacBookmarkStore.prefix + "file:test:3"))
    }

    func testStopMirroringDefaultsStopsUserDefaultsWrites() throws {
        let document = try threePages()
        let defaults = testDefaults()
        var saved: [String: String] = [:]
        let store = MacBookmarkStore(defaults: defaults)
        store.load(
            pages: document.pages,
            labelsByPageId: [:],
            defaultsKey: "file:test:3"
        ) { saved = $0 }

        store.stopMirroringDefaults()
        store.toggle(document.pages[0], pages: document.pages)

        XCTAssertEqual(saved, [document.pages[0].id: ""])
        XCTAssertNil(defaults.array(forKey: MacBookmarkStore.prefix + "file:test:3"))
    }

    func testSeedManifestBookmarksPopulatesWithoutDirtyingDocument() {
        let document = NotebookDocument(model: blankLinedDocument())
        XCTAssertFalse(document.isDocumentEdited)

        document.seedManifestBookmarks(["p1": "Intro"])

        XCTAssertEqual(document.manifestBookmarks, ["p1": "Intro"])
        XCTAssertFalse(document.isDocumentEdited)
    }

    // MARK: Ribbon

    func testTheRibbonTargetIsHiddenOnNarrowPages() {
        XCTAssertNil(PageRibbon.target(page: Box(minX: 0, minY: 0, maxX: 159, maxY: 600)))
        XCTAssertNotNil(PageRibbon.target(page: Box(minX: 0, minY: 0, maxX: 160, maxY: 600)))
    }

    func testTheRibbonTargetSitsAtTheTopRightCorner() throws {
        let target = try XCTUnwrap(PageRibbon.target(page: Box(minX: 0, minY: 0, maxX: 400, maxY: 600)))

        XCTAssertEqual(target.maxX - target.minX, 44, accuracy: 0.001)
        XCTAssertEqual(target.maxY - target.minY, 44, accuracy: 0.001)
        // 12 pt in from the top and the right, around a 22 pt glyph.
        XCTAssertEqual(target.maxX, 399, accuracy: 0.001)
        XCTAssertEqual(target.minY, 1, accuracy: 0.001)
    }

    func testAPencilPassesThroughTheRibbon() {
        let middle = Pt(x: 377, y: 23)
        let targets = [0: Box(minX: 355, minY: 1, maxX: 399, maxY: 45)]

        XCTAssertNil(PageRibbon.hit(.pencil, at: middle, targets: targets))
        XCTAssertEqual(PageRibbon.hit(.pointer, at: middle, targets: targets), 0)
        XCTAssertEqual(PageRibbon.hit(.finger, at: middle, targets: targets), 0)
        XCTAssertNil(PageRibbon.hit(.pointer, at: Pt(x: 100, y: 23), targets: targets))
        XCTAssertTrue(PageRibbon.isTap(from: middle, to: Pt(x: 380, y: 25)))
        XCTAssertFalse(PageRibbon.isTap(from: middle, to: Pt(x: 377, y: 60)))
    }

    // MARK: Contents

    private func outlinePDF() throws -> PDFDocument {
        let document = PDFDocument()
        for index in 0..<2 {
            let image = NSImage(size: NSSize(width: 100, height: 140))
            image.lockFocus()
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: 100, height: 140).fill()
            image.unlockFocus()
            let page = try XCTUnwrap(PDFPage(image: image))
            document.insert(page, at: index)
        }
        let first = PDFOutline()
        first.label = "Chapter 1"
        first.destination = PDFDestination(page: try XCTUnwrap(document.page(at: 0)), at: .zero)
        let section = PDFOutline()
        section.label = "Section 1.1"
        section.destination = PDFDestination(page: try XCTUnwrap(document.page(at: 1)), at: .zero)
        first.insertChild(section, at: 0)
        let second = PDFOutline()
        second.label = "Chapter 2"
        second.destination = PDFDestination(page: try XCTUnwrap(document.page(at: 0)), at: .zero)
        let root = PDFOutline()
        root.insertChild(first, at: 0)
        root.insertChild(second, at: 1)
        document.outlineRoot = root
        return document
    }

    func testOutlineRowsShowChildrenOnlyUnderAnOpenParent() throws {
        let document = try outlinePDF()

        let closed = PdfOutline.rows(document, open: [])
        XCTAssertEqual(closed.map(\.title), ["Chapter 1", "Chapter 2"])
        XCTAssertEqual(closed.map(\.depth), [0, 0])
        XCTAssertEqual(closed.first?.childCount, 1)

        let open = PdfOutline.rows(document, open: [[0]])
        XCTAssertEqual(open.map(\.title), ["Chapter 1", "Section 1.1", "Chapter 2"])
        XCTAssertEqual(open.map(\.depth), [0, 1, 0])
        XCTAssertEqual(open[1].pdfPage, 1)
        XCTAssertEqual(open[0].pdfPage, 0)
    }

    func testOutlineSectionPicksTheRowHoldingThePage() {
        XCTAssertEqual(OutlineSection.row(pages: [0, 1, 2], current: 1), 1)
        XCTAssertEqual(OutlineSection.row(pages: [0, 1, 2], current: 0), 0)
        // Rows on the same page: the last one wins.
        XCTAssertEqual(OutlineSection.row(pages: [0, 0, 2], current: 1), 1)
        // A row that points past the page in view is not the section being read.
        XCTAssertEqual(OutlineSection.row(pages: [0, 3], current: 1), 0)
        XCTAssertNil(OutlineSection.row(pages: [nil, nil], current: 0))
    }

    func testAPdfPageMapsToItsModelPage() {
        let document = documentFromPdf(
            filename: "test.pdf",
            pages: [(width: 595, height: 842), (width: 595, height: 842)]
        )
        XCTAssertEqual(PdfOutline.modelPage(document.pages, pdfPage: 1), 1)
        XCTAssertEqual(PdfOutline.modelPage(document.pages, pdfPage: 0), 0)
        XCTAssertNil(PdfOutline.modelPage(document.pages, pdfPage: 4))
    }

    // MARK: Panels & bounds safety

    private func findSubview<T: NSView>(in root: NSView, as type: T.Type, where predicate: (T) -> Bool = { _ in true }) -> T? {
        if let typed = root as? T, predicate(typed) { return typed }
        for child in root.subviews {
            if let match = findSubview(in: child, as: type, where: predicate) { return match }
        }
        return nil
    }

    func testLayersSheetCloseButtonAndCancelOperationClosePanel() throws {
        let controller = LayersPanelController()
        var closeCount = 0
        controller.onClose = { closeCount += 1 }
        controller.loadViewIfNeeded()
        controller.panel.showsCloseButton = true

        let done = try XCTUnwrap(findSubview(in: controller.panel, as: NSButton.self) {
            $0.accessibilityIdentifier() == "layer-close"
        })
        XCTAssertFalse(done.isHidden)
        done.performClick(nil)
        controller.cancelOperation(nil)
        XCTAssertEqual(closeCount, 2)
    }

    func testLayersPanelReEntrantShowWhileRenamingCommitsToOriginalPageWithNoDuplicateRows() throws {
        let document = try threePages()
        _ = try addLayer(document, pageIndex: 1, placement: .above)
        let page0 = document.pages[0]
        let page1 = document.pages[1]

        let panel = LayersPanelView(frame: NSRect(x: 0, y: 0, width: 380, height: 280))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 280),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = panel
        window.layoutIfNeeded()

        var renames: [(page: Int, index: Int, name: String)] = []
        panel.onRename = { page, index, name in
            renames.append((page, index, name))
            // Mimic EditorViewController firing a synchronous reload from `structureDidChange`.
            panel.show(page: page0, index: 0, editable: true)
        }

        panel.show(page: page0, index: 0, editable: true)
        let renameChip = try XCTUnwrap(findSubview(in: panel, as: NSButton.self) {
            $0.accessibilityLabel() == "Rename layer 1"
        })
        renameChip.performClick(nil)
        window.layoutIfNeeded()

        let field = try XCTUnwrap(findSubview(in: panel, as: NSTextField.self) {
            $0.accessibilityLabel() == "Layer name"
        })
        XCTAssertTrue(window.makeFirstResponder(field))
        field.currentEditor()?.string = "Base renamed"

        panel.show(page: page1, index: 1, editable: true)

        XCTAssertEqual(renames.count, 1)
        XCTAssertEqual(renames.first?.page, 0)
        XCTAssertEqual(renames.first?.index, 0)
        XCTAssertEqual(renames.first?.name, "Base renamed")
        XCTAssertEqual(panel.pageIndex, 1)

        let rowsView = try XCTUnwrap(findSubview(in: panel, as: NSScrollView.self)?.documentView)
        XCTAssertEqual(rowsView.subviews.count, page1.layers.count)
    }

    func testBookmarksListReEntrantReloadWhileEditingNameKeepsUpdatedLabelAndSingleRow() throws {
        let view = BookmarksListView(frame: NSRect(x: 0, y: 0, width: 220, height: 320))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 320),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = view

        let paper = NSSize(width: 595, height: 842)
        view.onLabel = { page, label in
            view.reload(
                current: 0,
                currentMarked: true,
                marks: [BookmarksListView.Mark(page: page, name: label, paper: paper)],
                editable: true
            )
        }
        view.reload(
            current: 0,
            currentMarked: true,
            marks: [BookmarksListView.Mark(page: 0, name: "Old", paper: paper)],
            editable: true
        )
        window.layoutIfNeeded()

        let field = try XCTUnwrap(findSubview(in: view, as: NSTextField.self) {
            $0.accessibilityIdentifier() == "bookmark-label-1"
        })
        XCTAssertTrue(window.makeFirstResponder(field))
        field.currentEditor()?.string = "Fresh"

        view.reload(
            current: 0,
            currentMarked: true,
            marks: [BookmarksListView.Mark(page: 0, name: "Old", paper: paper)],
            editable: true
        )

        let rowsView = try XCTUnwrap(findSubview(in: view, as: NSScrollView.self)?.documentView)
        XCTAssertEqual(rowsView.subviews.count, 1)
        let surviving = try XCTUnwrap(findSubview(in: view, as: NSTextField.self) {
            $0.accessibilityIdentifier() == "bookmark-label-1"
        })
        XCTAssertEqual(surviving.stringValue, "Fresh")
    }

    func testPagesSidebarSizeForOutOfBoundsItemFallsBackSafely() throws {
        let sidebar = PagesSidebarViewController()
        sidebar.notebook = NotebookDocument(model: blankLinedDocument())
        sidebar.loadViewIfNeeded()

        let collection = try XCTUnwrap(findSubview(in: sidebar.view, as: NSCollectionView.self))
        let layout = try XCTUnwrap(collection.collectionViewLayout)
        let size = sidebar.collectionView(collection, layout: layout, sizeForItemAt: IndexPath(item: 99, section: 0))

        XCTAssertEqual(size.width, PageThumbnailItem.width)
        XCTAssertGreaterThan(size.height, 0)
    }
}
