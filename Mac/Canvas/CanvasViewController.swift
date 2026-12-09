import AppKit
import KallioEditor
import QuartzCore
import XoppCore
import XoppRender

/// The editor canvas: a magnifying scroll view over the stacked pages. Only the pages near
/// the viewport have layers. Scrolling and zooming mark the canvas dirty; at most once per
/// display frame it mounts pages, plans tiles and queues renders on the shared rasteriser.
/// All per-frame work is proportional to the mounted pages, never to the page count.
final class CanvasViewController: NSViewController, NSMenuItemValidation {
    /// A desktop window is wider than a tablet, so an uncapped fit would open A4 at ~240 %.
    static let initialFitCap = 1.25
    static let zoomStep: CGFloat = 1.25
    /// Tiles wait this long after the last fast scroll step or ⌘-wheel step.
    static let settleDelay: CFTimeInterval = 0.15
    /// Faster than this many viewport heights per second, only previews are rendered.
    static let fastViewportsPerSecond: CGFloat = 2
    private static let idleStop: CFTimeInterval = 0.5

    let viewport = ViewportState()
    let rasterizer = PageRasterizer()
    let counters = PerfCounters()
    let previews = PagePreviewStore()
    /// Starts empty: the first fit waits for a real size.
    let scrollView = CanvasScrollView(frame: .zero)
    let documentView = CanvasDocumentView(frame: .zero)
    let ticker = FrameTicker()

    /// Called after a rendered tile has been put on screen.
    var onTilesLanded: (() -> Void)?
    /// The same, saying which tile: held wet ink is released when its tiles are in.
    var onTileInstalled: ((Int, TileIndex) -> Void)?
    /// A page preview landed (card 007 I1): the Pages sidebar shows it under that page.
    var onPreviewStored: ((Int, CGImage) -> Void)?
    /// The page list changed, a notebook was loaded or the PDF arrived: reload the sidebar.
    var onPagesChanged: (() -> Void)?
    /// The canvas moved to another page (card 007 I5).
    var onCurrentPageChange: ((Int) -> Void)?
    /// Pen and highlighter input, undo and redo. Set by `attachInput`.
    private(set) var ink: InkController?
    /// Eraser input: it is asked for a press before the pen is.
    private(set) var eraser: EraserController?
    /// Text boxes: it is asked after the eraser and before the pen (card 013).
    private(set) var textTool: TextToolController?
    private(set) var wetView: MacWetInkView?
    /// The ring under the pointer while the eraser tool is active.
    private(set) var eraserRing: EraserRingView?
    /// Select-tool input: rectangle/lasso, move, resize, rotate and the clipboard actions.
    private(set) var selection: SelectionController?
    /// The selection frame, handles and rubber band, above the wet ink.
    private(set) var selectionChrome: SelectionChromeView?
    /// While a stroke is down no tile is planned or evicted; releasing it refreshes once.
    var penDown = false {
        didSet {
            guard oldValue, !penDown else { return }
            refresh()
            setNeedsRefresh()
        }
    }
    /// Benchmark: called at the start of every frame (the ticker keeps running while set).
    var onFrameStart: ((CFTimeInterval) -> Void)?
    /// Benchmark: called after the frame's refresh with the seconds the refresh took.
    var onFrameEnd: ((CFTimeInterval, Double) -> Void)?
    /// Benchmark: render as if the display had this many pixels per point.
    var backingScaleOverride: CGFloat?
    /// Seconds the last `load` took on the main thread.
    private(set) var lastLoadSeconds: Double = 0

    private(set) var notebook: NotebookDocument?
    private(set) var mount = PageMount(placements: [])
    /// Layers of the mounted pages only, by page index.
    private(set) var mountedPages: [Int: MacPageLayers] = [:]
    /// Pages whose thumbnails the sidebar shows. Their preview jobs survive a refresh's cancel.
    private(set) var thumbnailPages: Set<Int> = []
    private var contentWidth: Double = 1
    private var isWhiteboard = false
    private var structure = 0
    /// Pixel scale the page origins and tiles were last placed for. Unchanged during a pinch.
    private var placedScale: Double = 1
    private var pendingInitialFit = false
    /// The initial fit was applied before the window was on screen, so a new size fits again.
    private var fitIsProvisional = false
    private var laidOutSize = CGSize.zero
    private var needsRefresh = false
    private var lastFrameKey: FrameKey?
    private var liveMagnifying = false
    private var wheelZoomUntil: CFTimeInterval = 0
    private var lastActivity: CFTimeInterval = 0
    private var lastMidY: CGFloat?
    private var lastScrollTime: CFTimeInterval = 0
    private var lastMagnification: CGFloat = 1
    private var movingFast = false
    private var scrollDirection = 0
    /// The page the last navigation action went to, until the user scrolls or zooms.
    private var revealedPage: Int?
    private var lastClipBounds = CGRect.null
    /// Pages whose preview waits for a pause in the edits (`schedulePreviewRefresh`).
    private var deferredPreviews: Set<Int> = []
    private var previewRefresh: DispatchWorkItem?
    /// The mounted range whose neighbours were last asked to be decoded ahead.
    private var prefetchedRange: Range<Int>?

    // MARK: Damaged pages

    /// Called the first time a mounted page in the open document has no readable content (spec §8).
    var onDamagedPageSeen: (() -> Void)?
    /// The note over each mounted page whose entry could not be read, by page index.
    private var damagedOverlays: [Int: MacDamagedPageOverlayView] = [:]
    /// One notice per open document, however many damaged pages it has.
    private var announcedDamage = false

    private struct TileSpan: Equatable {
        var column0 = -1
        var column1 = -1
        var row0 = -1
        var row1 = -1
    }

    private struct PageKey: Equatable {
        var revision: Int
        var strict: TileSpan
        var wanted: TileSpan
    }

    private struct FrameKey: Equatable {
        var mounted: Range<Int>
        var scaleKey: Int
        var allowTiles: Bool
        var fast: Bool
        var direction: Int
        var pages: [PageKey]
        var epoch: Int
        var structure: Int
    }

    // MARK: View

    override func loadView() {
        scrollView.documentView = documentView
        view = scrollView
        scrollView.onWheelZoom = { [weak self] in
            guard let self else { return }
            self.wheelZoomUntil = CACurrentMediaTime() + Self.settleDelay
            self.documentView.cancelActiveInput()
            self.ink?.viewportChanged()
            self.selection?.viewportChanged()
            self.textTool?.relayout()
            self.updateRibbons()
            self.setNeedsRefresh()
        }
        documentView.onBackingChange = { [weak self] in
            self?.invalidate()
        }
        ticker.onFrame = { [weak self] timestamp in
            self?.frame(timestamp)
        }
        let clip = scrollView.contentView
        clip.postsBoundsChangedNotifications = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(boundsDidChange), name: NSView.boundsDidChangeNotification, object: clip)
        center.addObserver(self, selector: #selector(magnifyWillStart), name: NSScrollView.willStartLiveMagnifyNotification, object: scrollView)
        center.addObserver(self, selector: #selector(magnifyDidEnd), name: NSScrollView.didEndLiveMagnifyNotification, object: scrollView)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        ticker.invalidate()
        rasterizer.cancelAll()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        ticker.attach(to: view)
        invalidate()
        // After the layout that showing the window (or joining a tab group) brings.
        DispatchQueue.main.async { [weak self] in self?.fitIsProvisional = false }
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        textTool?.commit()
        documentView.cancelActiveInput()
        ink?.cancel()
        selection?.cancel()
        eraserRing?.hide()
        ticker.invalidate()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        scrollView.layoutOverlays()
        updateRibbons()
        if pendingInitialFit {
            applyInitialViewport()
            return
        }
        let size = scrollView.contentView.frame.size
        guard notebook != nil, size != laidOutSize else { return }
        if fitIsProvisional {
            pendingInitialFit = true
            applyInitialViewport()
            return
        }
        // A resize keeps the magnification; only the limits and the mounted range follow.
        documentView.cancelActiveInput()
        ink?.viewportChanged()
        selection?.viewportChanged()
        laidOutSize = size
        updateZoomLimits()
        resetMotion()
        setNeedsRefresh()
    }

    // MARK: Input

    /// Gives the canvas the window's tools: the wet-ink overlay, the eraser's ring, ink and
    /// eraser input and tool keys.
    func attachInput(state: EditorState, clipboard: MacClipboard = .shared) {
        loadViewIfNeeded()
        let wet = MacWetInkView(frame: scrollView.contentView.frame)
        let ring = EraserRingView(frame: scrollView.contentView.frame)
        let chrome = SelectionChromeView(frame: scrollView.contentView.frame)
        let ribbon = PageRibbonOverlayView(frame: scrollView.contentView.frame)
        // One call: `installOverlays` replaces the list, so a second would drop the wet view. The
        // ribbons are bottom-most, so wet ink, the eraser ring and the selection chrome stay above.
        scrollView.installOverlays([ribbon, wet.heldView, wet, ring, chrome])
        ribbonOverlay = ribbon
        let toast = MacBookmarkToast(frame: .zero)
        view.addSubview(toast, positioned: .above, relativeTo: nil)
        bookmarkToast = toast
        let controller = InkController(canvas: self, state: state, wet: wet)
        let eraser = EraserController(canvas: self, state: state, ink: controller, ring: ring)
        let selection = SelectionController(canvas: self, state: state, chrome: chrome, clipboard: clipboard)
        let text = TextToolController(canvas: self, state: state)
        wetView = wet
        ink = controller
        self.eraser = eraser
        textTool = text
        eraserRing = ring
        selectionChrome = chrome
        self.selection = selection
        documentView.ink = controller
        documentView.selection = selection
        documentView.clipboard = clipboard
        documentView.textTool = text
        // The bookmark ribbon is asked first, so a click on it never reaches a tool; the eraser is
        // next, then selection, text, and pen/highlighter last.
        let ribbonInput = PageRibbonInputHandler(canvas: self)
        self.ribbonInput = ribbonInput
        documentView.inputHandlers = [ribbonInput, eraser, selection, text, controller]
        documentView.onPointerMoved = { [weak eraser] point in eraser?.mouseMoved(at: point) }
        documentView.onToolKey = { [weak self, weak controller, weak state] tool in
            guard let self, let state, state.tool != tool else { return }
            self.documentView.cancelActiveInput()
            controller?.cancel()
            state.tool = tool
        }
        // Tool changes are synchronous: leaving Select drops any drag and the selection.
        state.onToolChange { [weak selection] tool in
            guard tool != .select else { return }
            selection?.cancel()
            selection?.clear()
        }
        state.onRestyleSelectionColor = { [weak selection] color in selection?.recolor(color) }
        state.onRestyleSelectionWidth = { [weak selection] width in selection?.restyleWidth(width) }
    }

    /// A damaged or newer-format notebook takes no edits; selecting and copying still work.
    var isReadOnly: Bool { notebook?.isReadOnly == true }

    // MARK: Document

    /// Layout and the first mount. No layer, render or PDF work for pages away from the top.
    func load(_ notebook: NotebookDocument) {
        loadViewIfNeeded()
        let started = CACurrentMediaTime()
        unload()
        self.notebook = notebook
        rebuildLayout()
        // Resolve the window's constraints, so the fit uses the real viewport.
        view.window?.layoutIfNeeded()
        pendingInitialFit = true
        applyInitialViewport()
        openPDF(for: notebook)
        documentView.cancelActiveInput()
        ink?.documentChanged()
        selection?.documentChanged()
        lastLoadSeconds = CACurrentMediaTime() - started
        updateRibbons()
        onPagesChanged?()
    }

    /// Drops every layer and cache of the current notebook.
    func unload() {
        // An open text box is written before the model goes away (card 013).
        textTool?.commit()
        documentView.cancelActiveInput()
        eraserRing?.hide()
        ink?.documentChanged()
        selection?.documentChanged()
        clearDeferredPreviews()
        rasterizer.cancelAll()
        rasterizer.pdfDocument = nil
        rasterizer.backdrops.removeAll()
        rasterizer.images.removeAll()
        previews.removeAll()
        unmountAll()
        removeDamagedOverlays()
        announcedDamage = false
        notebook = nil
        mount = PageMount(placements: [])
        pendingInitialFit = false
        lastFrameKey = nil
        revealedPage = nil
        prefetchedRange = nil
        viewport.currentPage = 0
        viewport.pageCount = 0
        viewport.isWhiteboard = false
        documentView.frame = .zero
        resetMotion()
        thumbnailPages.removeAll()
        updateRibbons()
        onCurrentPageChange?(0)
        onPagesChanged?()
    }

    /// After a page insert, delete, move or resize. Keeps the magnification and the centre point.
    func reloadLayout() {
        guard let notebook else { return }
        // Commit first: the session's page reference guards against a delete or reorder below.
        textTool?.commit()
        documentView.cancelActiveInput()
        ink?.viewportChanged()
        selection?.clear()
        clearDeferredPreviews()
        let visible = visibleRect
        let center = CGPoint(x: visible.midX, y: visible.midY)
        let moved = structure != notebook.model.structureGeneration
        rasterizer.cancelAll()
        if moved { rasterizer.backdrops.removeAll() }
        unmountAll()
        rebuildLayout()
        revealedPage = nil
        guard !pendingInitialFit else { return }
        updateZoomLimits()
        let size = scrollView.contentView.bounds.size
        scroll(to: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
        invalidate()
        refresh()
        frameDamagedOverlays()
        updateRibbons()
    }

    /// After an edit to one page: its visible tiles and preview are rendered at the new revision.
    func pageDidChange(_ index: Int) {
        guard notebook != nil, mount.placements.indices.contains(index) else { return }
        lastFrameKey = nil
        refresh()
    }

    /// After a structure step: a new layout when pages were added, removed, moved or resized,
    /// else only the listed pages are drawn again.
    func structureDidChange(pages: [Int]) {
        guard layoutMatchesModel else {
            reloadLayout()
            onPagesChanged?()
            return
        }
        onPagesChanged?()
        for index in pages { pageDidChange(index) }
        updateRibbons()
    }

    private var layoutMatchesModel: Bool {
        guard let model = notebook?.model else { return true }
        guard structure == model.structureGeneration, mount.placements.count == model.pages.count else { return false }
        return zip(mount.placements, model.pages).allSatisfy { $0.width == $1.width && $0.height == $1.height }
    }

    private func rebuildLayout() {
        guard let notebook else { return }
        let model = notebook.model
        let layout = ZoomMath.layout(pageSizes: model.pages.map { (width: $0.width, height: $0.height) })
        mount = PageMount(placements: layout.pages)
        contentWidth = layout.contentWidth
        structure = model.structureGeneration
        isWhiteboard = model.isWhiteboard
        scrollView.centeringClipView?.centersHorizontally = !isWhiteboard
        documentView.frame = CGRect(x: 0, y: 0, width: layout.contentWidth, height: layout.contentHeight)
        viewport.pageCount = model.pages.count
        viewport.isWhiteboard = isWhiteboard
        lastFrameKey = nil
    }

    /// The notebook's PDF arrived (it is extracted from the file after opening).
    func pdfDidChange() {
        guard let notebook else { return }
        openPDF(for: notebook)
    }

    private func openPDF(for notebook: NotebookDocument) {
        guard let url = PdfBackdropSource.url(for: notebook) else { return }
        PdfBackdropSource.open(url) { [weak self, weak notebook] handle in
            // A missing or unreadable PDF leaves blank pages.
            guard let self, let handle, let notebook, self.notebook === notebook else { return }
            self.rasterizer.cancelAll()
            self.rasterizer.pdfDocument = handle
            // Bumps the epoch, so pages drawn blank so far are rendered again.
            self.rasterizer.backdrops.removeAll()
            self.previews.removeAll()
            self.lastFrameKey = nil
            self.refresh()
            self.onPagesChanged?()
        }
    }

    // MARK: Geometry

    /// The viewport in zoom-1 document points.
    var visibleRect: CGRect { scrollView.contentView.bounds }

    /// Device pixels per view point (the benchmark may override the display's).
    var backingScale: CGFloat {
        backingScaleOverride ?? view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    /// Device pixels per page point.
    var tilePixelScale: Double {
        Double(scrollView.magnification * backingScale)
    }

    /// Zoom-1 points in document-view coordinates, as the page is placed on screen.
    func pageFrame(_ index: Int) -> CGRect {
        guard mount.placements.indices.contains(index) else { return .null }
        let place = mount.placements[index]
        // The origin lands on a device pixel; the size stays in page points.
        let scale = max(placedScale, 0.0001)
        return CGRect(
            x: (place.x * scale).rounded() / scale,
            y: (place.y * scale).rounded() / scale,
            width: place.width,
            height: place.height
        )
    }

    /// The page under a window point and the point in that page's coordinates. Nil off every page.
    func pagePoint(fromWindow point: NSPoint) -> (page: Int, point: CGPoint)? {
        let inDocument = documentView.convert(point, from: nil)
        let near = CGRect(x: inDocument.x, y: inDocument.y - 1, width: 1, height: 2)
        for index in mount.pages(intersecting: near) {
            let frame = pageFrame(index)
            if frame.contains(inDocument) {
                return (index, CGPoint(x: inDocument.x - frame.minX, y: inDocument.y - frame.minY))
            }
        }
        return nil
    }

    /// A window point in one page's coordinates, also outside the page (for a stroke in progress).
    func point(fromWindow point: NSPoint, onPage index: Int) -> CGPoint {
        let inDocument = documentView.convert(point, from: nil)
        let frame = pageFrame(index)
        return CGPoint(x: inDocument.x - frame.minX, y: inDocument.y - frame.minY)
    }

    /// True when every tile of `index` inside the viewport shows the current bitmap.
    /// `includingMargin` asks the same of the tiles just outside it.
    func tilesReady(page index: Int, includingMargin: Bool = false) -> Bool {
        guard let notebook, let layers = mountedPages[index], notebook.model.pages.indices.contains(index) else { return false }
        let revision = notebook.model.pages[index].revision
        let epoch = rasterizer.backdrops.epoch
        let wanted = includingMargin ? layers.specs : layers.specs.filter { !$0.inMargin }
        guard !wanted.isEmpty else { return false }
        return wanted.allSatisfy {
            layers.tiles.matches(scale: $0.scale, backdrop: epoch, revision: revision, at: $0.index)
        }
    }

    /// Pages inside the viewport that show neither a preview nor any tile.
    func blankVisiblePageCount() -> Int {
        mount.pages(intersecting: visibleRect).reduce(0) { count, index in
            count + (mountedPages[index]?.showsContent == true ? 0 : 1)
        }
    }

    // MARK: Edits

    /// The pen-up path: draws `stroke` onto the tiles it crosses. `fromRevision` is the page's
    /// revision before the stroke went into the model.
    func appendStroke(_ stroke: Stroke, page index: Int, layer: Int, fromRevision: Int) -> AppendStrokeResult {
        guard let model = notebook?.model, model.pages.indices.contains(index), let layers = mountedPages[index] else {
            return AppendStrokeResult(committed: false, tileCount: 0, missed: [])
        }
        return layers.tiles.appendStroke(
            stroke,
            page: model.pages[index],
            layerIndex: layer,
            fromRevision: fromRevision,
            counters: counters
        )
    }

    /// Paints these tiles on this thread, so ink above them can go at once.
    /// Returns the ones it could not paint. `snapshot` overrides the page (a drag leaves the
    /// selected elements out of it).
    func renderTilesNow(page index: Int, indexes: [TileIndex], snapshot: PageSnapshot? = nil) -> [TileIndex] {
        guard let model = notebook?.model, model.pages.indices.contains(index), let layers = mountedPages[index] else {
            return indexes
        }
        let snap = snapshot ?? PageSnapshot(page: model.pages[index])
        let cover = indexes.reduce(CGRect.null) { cover, tile in
            layers.tiles.records[tile].map { cover.union($0.region) } ?? cover
        }
        var pending: [TileIndex] = []
        for tile in indexes {
            guard let record = layers.tiles.records[tile],
                  let image = rasterizer.renderTileImage(
                      snapshot: snap,
                      page: index,
                      region: record.region,
                      cover: cover,
                      scale: record.scale,
                      pixelWidth: TilePlanner.tilePixels(record.region.width, scale: record.scale),
                      pixelHeight: TilePlanner.tilePixels(record.region.height, scale: record.scale),
                      counters: counters
                  ) else {
                pending.append(tile)
                continue
            }
            layers.tiles.setImage(
                image,
                scale: record.scale,
                at: tile,
                backdrop: rasterizer.backdrops.epoch,
                revision: snap.revision,
                transaction: false
            )
        }
        return pending
    }

    /// After strokes were added to or removed from a page: the tiles they cross are painted now,
    /// the others are marked current. Up to `limit` tiles are painted on this thread; with more,
    /// they wait for the render queue. Call `pageDidChange` afterwards for anything left.
    func repaint(page index: Int, strokes: [Stroke], fromRevision: Int, limit: Int = .max) {
        guard let model = notebook?.model, model.pages.indices.contains(index),
              let layers = mountedPages[index], !strokes.isEmpty else { return }
        var crossed: [TileIndex] = []
        for record in layers.tiles.records.values where record.scale > 0 {
            if strokes.contains(where: { StrokeCull.intersects($0, region: record.region, scale: record.scale) }) {
                crossed.append(record.index)
            }
        }
        layers.tiles.stampRevision(model.pages[index].revision, from: fromRevision, except: Set(crossed))
        if !crossed.isEmpty, crossed.count <= limit {
            _ = renderTilesNow(page: index, indexes: crossed)
        }
    }

    /// Undo or redo of one stroke: at most four tiles on this thread.
    func refreshTiles(page index: Int, stroke: Stroke, fromRevision: Int) {
        repaint(page: index, strokes: [stroke], fromRevision: fromRevision, limit: 4)
    }

    /// The tiles of a mounted page whose regions the box touches, padded by 8 pt (card 012 J1).
    func tileIndexes(page index: Int, intersecting box: Box) -> [TileIndex] {
        guard let layers = mountedPages[index] else { return [] }
        let padded = expandBox(box, 8)
        return layers.tiles.records.values.compactMap { record in
            guard record.scale > 0 else { return nil }
            let region = record.region
            guard padded.maxX >= region.minX, padded.minX <= region.maxX,
                  padded.maxY >= region.minY, padded.minY <= region.maxY else { return nil }
            return record.index
        }
    }

    /// After a non-stroke edit (text, images, selection): every other tile is stamped current and
    /// the tiles these boxes touch are painted now. Does not call `pageDidChange` itself.
    /// An empty `boxes` repaints every tile of the page (card 012 J1).
    func repaint(page index: Int, boxes: [Box], fromRevision: Int) {
        guard let model = notebook?.model, model.pages.indices.contains(index),
              let layers = mountedPages[index] else { return }
        var hit: Set<TileIndex>
        if boxes.isEmpty {
            hit = Set(layers.tiles.records.values.filter { $0.scale > 0 }.map(\.index))
        } else {
            hit = []
            for box in boxes {
                hit.formUnion(tileIndexes(page: index, intersecting: box))
            }
        }
        layers.tiles.stampRevision(model.pages[index].revision, from: fromRevision, except: hit)
        if !hit.isEmpty {
            _ = renderTilesNow(page: index, indexes: Array(hit))
        }
    }

    /// Tiles of a mounted page that do not show its current revision.
    func pendingTiles(page index: Int) -> Set<TileIndex> {
        guard let model = notebook?.model, model.pages.indices.contains(index), let layers = mountedPages[index] else {
            return []
        }
        let revision = model.pages[index].revision
        return Set(layers.tiles.records.values.compactMap { $0.imageRevision == revision ? nil : $0.index })
    }

    /// A stroke is already in every tile: the next frame need not plan this page again.
    func noteCommittedRevision(page index: Int) {
        guard var key = lastFrameKey, key.mounted.contains(index), tilesReady(page: index, includingMargin: true),
              let revision = notebook?.model.pages[index].revision else { return }
        key.pages[index - key.mounted.lowerBound].revision = revision
        lastFrameKey = key
    }

    /// Renders the page's preview again half a second after the last edit, not after every one.
    func schedulePreviewRefresh(page index: Int) {
        deferredPreviews.insert(index)
        previewRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.deferredPreviews.removeAll()
            self.invalidate()
        }
        previewRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func clearDeferredPreviews() {
        previewRefresh?.cancel()
        previewRefresh = nil
        deferredPreviews.removeAll()
    }

    /// Plans the tiles again on the next frame.
    func refreshSoon() {
        invalidate()
    }

    // MARK: Whiteboard

    /// Keeps at least half a screen of board past the view's right and bottom edges. The page
    /// grows in the open model only: no edit, nothing moves, and no page is mounted again.
    func growBoard() {
        guard isWhiteboard, !penDown, let page = notebook?.model.pages.first, !mount.placements.isEmpty else { return }
        let frame = pageFrame(0)
        let visible = visibleRect
        let view = Box(
            minX: max(0, Double(visible.minX - frame.minX)),
            minY: max(0, Double(visible.minY - frame.minY)),
            maxX: max(0, Double(visible.maxX - frame.minX)),
            maxY: max(0, Double(visible.maxY - frame.minY))
        )
        guard let size = Whiteboard.roomFor(pageWidth: page.width, pageHeight: page.height, view: view) else { return }
        page.growOpenSize(width: size.width, height: size.height)
        let layout = ZoomMath.layout(pageSizes: [(width: page.width, height: page.height)])
        mount = PageMount(placements: layout.pages)
        contentWidth = layout.contentWidth
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        documentView.setFrameSize(NSSize(width: layout.contentWidth, height: layout.contentHeight))
        mountedPages[0]?.setFrame(pageFrame(0))
        CATransaction.commit()
        // The edge tiles that were cut short need painting even when the spans did not change.
        lastFrameKey = nil
    }

    // MARK: Zoom and scroll

    /// The zoom at which the widest page fills the viewport's width.
    private var fitWidthZoom: Double {
        var width = Double(scrollView.frame.width)
        let pageWidth = max(contentWidth, 1)
        // A scroller that takes space (a mouse is connected) shows up once the pages are taller
        // than the view, which may not be so yet.
        let height = Double(documentView.frame.height) * width / pageWidth
        if scrollView.scrollerStyle == .legacy, height > Double(scrollView.frame.height) {
            width -= Double(NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy))
        }
        return width / pageWidth
    }

    private var minimumZoom: Double {
        if isWhiteboard { return Whiteboard.minZoom }
        return ZoomMath.minimumZoom(
            pageWidth: contentWidth,
            viewportWidth: Double(scrollView.contentView.frame.width)
        )
    }

    private func updateZoomLimits() {
        scrollView.maxMagnification = CGFloat(ZoomMath.maxZoom)
        // Never above the current zoom, so a resize does not change it.
        let minimum = CGFloat(minimumZoom)
        scrollView.minMagnification = pendingInitialFit ? minimum : min(minimum, scrollView.magnification)
    }

    private func applyInitialViewport() {
        let size = scrollView.contentView.frame.size
        guard pendingInitialFit, notebook != nil, size.width > 1, size.height > 1 else { return }
        updateZoomLimits()
        pendingInitialFit = false
        fitIsProvisional = view.window?.isVisible != true
        laidOutSize = size
        let zoom = isWhiteboard
            ? 1
            : ZoomMath.clampZoom(min(fitWidthZoom, Self.initialFitCap), minimum: minimumZoom)
        scrollView.magnification = CGFloat(zoom)
        scroll(to: .zero)
        invalidate()
        refresh()
    }

    /// Scrolls the viewport's top-left corner to a document point, within the scroll range.
    func scroll(to origin: CGPoint) {
        let clip = scrollView.contentView
        let bounds = CGRect(origin: origin, size: clip.bounds.size)
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scrollView.reflectScrolledClipView(clip)
    }

    /// Puts the top of a page at the top of the viewport.
    func reveal(page index: Int) {
        guard mount.placements.indices.contains(index) else { return }
        scroll(to: CGPoint(x: visibleRect.minX, y: pageFrame(index).minY))
        revealedPage = index
        // A jump is not a fast scroll: render its tiles now.
        resetMotion()
        refresh()
    }

    private func setZoom(_ zoom: CGFloat) {
        guard notebook != nil, !pendingInitialFit else { return }
        let lower = min(CGFloat(minimumZoom), scrollView.magnification)
        let target = min(CGFloat(ZoomMath.maxZoom), max(lower, zoom))
        scrollView.minMagnification = min(CGFloat(minimumZoom), target)
        let visible = visibleRect
        scrollView.setMagnification(target, centeredAt: NSPoint(x: visible.midX, y: visible.midY))
        resetMotion()
        refresh()
    }

    @objc private func boundsDidChange(_ notification: Notification) {
        let bounds = scrollView.contentView.bounds
        if bounds != lastClipBounds {
            lastClipBounds = bounds
            documentView.cancelActiveInput()
            ink?.viewportChanged()
            selection?.viewportChanged()
            textTool?.relayout()
        }
        revealedPage = nil
        updateZoomPercent()
        updateRibbons()
        setNeedsRefresh()
    }

    @objc private func magnifyWillStart(_ notification: Notification) {
        // The layers scale with the view; tiles are planned again when the pinch ends.
        documentView.cancelActiveInput()
        ink?.viewportChanged()
        selection?.viewportChanged()
        liveMagnifying = true
        updateRibbons()
    }

    @objc private func magnifyDidEnd(_ notification: Notification) {
        liveMagnifying = false
        scrollView.minMagnification = min(CGFloat(minimumZoom), scrollView.magnification)
        selection?.viewportChanged()
        textTool?.relayout()
        resetMotion()
        invalidate()
        updateRibbons()
    }

    private func updateZoomPercent() {
        let percent = Int((scrollView.magnification * 100).rounded())
        if viewport.zoomPercent != percent { viewport.zoomPercent = percent }
    }

    // MARK: Frame loop

    private func setNeedsRefresh() {
        needsRefresh = true
        lastActivity = CACurrentMediaTime()
        ticker.start()
    }

    private func invalidate() {
        lastFrameKey = nil
        setNeedsRefresh()
    }

    private func resetMotion() {
        lastMidY = nil
        movingFast = false
        scrollDirection = 0
    }

    private func frame(_ timestamp: CFTimeInterval) {
        onFrameStart?(timestamp)
        let started = CACurrentMediaTime()
        if movingFast, started - lastScrollTime >= Self.settleDelay {
            movingFast = false
            needsRefresh = true
        }
        if wheelZoomUntil > 0, started >= wheelZoomUntil {
            wheelZoomUntil = 0
            needsRefresh = true
        }
        if needsRefresh {
            refresh()
        }
        onFrameEnd?(timestamp, CACurrentMediaTime() - started)
        if !needsRefresh, !movingFast, wheelZoomUntil == 0, onFrameStart == nil,
           started - lastActivity > Self.idleStop {
            ticker.stop()
        }
    }

    /// Scroll speed and direction, sampled once per refresh.
    private func noteMotion(_ visible: CGRect, now: CFTimeInterval) {
        let magnification = scrollView.magnification
        if abs(magnification - lastMagnification) > 0.0001 {
            lastMagnification = magnification
            resetMotion()
        }
        guard let last = lastMidY else {
            lastMidY = visible.midY
            lastScrollTime = now
            return
        }
        let delta = visible.midY - last
        guard abs(delta) > 0.01 else { return }
        let elapsed = now - lastScrollTime
        lastMidY = visible.midY
        lastScrollTime = now
        scrollDirection = delta > 0 ? 1 : -1
        // One step after a pause is a jump, not a fling.
        if elapsed >= Self.settleDelay {
            movingFast = false
        } else {
            let speed = abs(delta) / CGFloat(max(elapsed, 1.0 / 240))
            movingFast = speed > Self.fastViewportsPerSecond * visible.height
        }
    }

    /// Mounts, places and plans the pages near the viewport.
    private func refresh() {
        // Nothing moves or is evicted under a stroke; `penDown` ending refreshes.
        guard !penDown else {
            needsRefresh = true
            return
        }
        needsRefresh = false
        guard let notebook, !pendingInitialFit else { return }
        let visible = visibleRect
        guard visible.width > 1, visible.height > 1, !mount.placements.isEmpty else { return }
        let model = notebook.model
        let now = CACurrentMediaTime()
        noteMotion(visible, now: now)
        updateZoomPercent()
        let allowTiles = !liveMagnifying && now >= wheelZoomUntil
        if allowTiles { growBoard() }
        // A whiteboard has no preview, so its tiles never wait.
        let fast = movingFast && !isWhiteboard
        if allowTiles { placedScale = tilePixelScale }
        let scale = placedScale
        let center = mount.pageNearestCenter(visible)
        if viewport.currentPage != center {
            viewport.currentPage = center
            onCurrentPageChange?(center)
        }
        var range = mount.mounted(visible: visible)
        if range.isEmpty { range = center..<(center + 1) }
        range = range.clamped(to: 0..<model.pages.count)

        let wantsTiles = allowTiles && !fast
        let key = FrameKey(
            mounted: range,
            scaleKey: PageRasterizer.TileKey.scaleKey(for: scale),
            allowTiles: allowTiles,
            fast: fast,
            direction: scrollDirection,
            pages: range.map { pageKey($0, model: model, visible: visible, scale: scale, tiles: wantsTiles) },
            epoch: rasterizer.backdrops.epoch,
            structure: model.structureGeneration
        )
        if key == lastFrameKey { return }
        lastFrameKey = key
        // Ribbons follow their pages here too, so a page mounted without a scroll step gets one.
        updateRibbons()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        for (index, layers) in mountedPages where !range.contains(index) {
            unmount(index, layers)
        }
        // Farthest first: the queue runs the newest job of a priority first.
        let order = range.sorted { abs($0 - center) > abs($1 - center) }
        for index in order {
            mountedLayers(index).setFrame(pageFrame(index))
        }
        refreshDamagedOverlays(mounted: range)

        prefetchPages(notebook, mounted: range)

        var keep: Set<String> = []
        // Thumbnails the sidebar shows are kept even when their page is not mounted.
        for index in thumbnailPages where model.pages.indices.contains(index) {
            keep.insert(rasterizer.previewID(
                page: index,
                revision: model.pages[index].revision,
                backdrop: rasterizer.backdrops.epoch,
                structure: model.structureGeneration
            ))
        }
        if !isWhiteboard {
            prefetchPreviews(model: model, mounted: range, keep: &keep)
            let onScreen = mount.pages(intersecting: visible)
            for index in order {
                let priority = onScreen.contains(index) ? RasterPriority.preview : RasterPriority.nearbyPreview
                syncPreview(index, model: model, priority: priority, keep: &keep)
            }
        }
        if wantsTiles {
            for index in order {
                guard let layers = mountedPages[index] else { continue }
                let page = model.pages[index]
                let frame = pageFrame(index)
                let specs = TilePlanner.specs(
                    pageWidth: page.width,
                    pageHeight: page.height,
                    visible: visible.offsetBy(dx: -frame.minX, dy: -frame.minY),
                    scale: scale
                )
                layers.specs = specs
                layers.tiles.apply(specs)
                syncTiles(layers, page: page, structure: model.structureGeneration, keep: &keep)
            }
        }
        if allowTiles {
            rasterizer.cancel(idsNotIn: keep)
            evictOverBudget()
        }
        rasterizer.backdrops.setPinnedPages(Set(mount.pages(intersecting: visible)))
    }

    private func pageKey(_ index: Int, model: XoppDocument, visible: CGRect, scale: Double, tiles: Bool) -> PageKey {
        let page = model.pages[index]
        var key = PageKey(revision: page.revision, strict: TileSpan(), wanted: TileSpan())
        guard tiles, scale > 0 else { return key }
        let frame = pageFrame(index)
        let local = visible.offsetBy(dx: -frame.minX, dy: -frame.minY)
        let bounds = CGRect(x: 0, y: 0, width: page.width, height: page.height)
        let side = CGFloat(TileGrid.pageSize(scale: scale))
        key.strict = Self.span(local.intersection(bounds), side: side)
        key.wanted = Self.span(local.insetBy(dx: -side, dy: -side).intersection(bounds), side: side)
        return key
    }

    private static func span(_ rect: CGRect, side: CGFloat) -> TileSpan {
        guard !rect.isNull, rect.width > 0, rect.height > 0 else { return TileSpan() }
        return TileSpan(
            column0: Int(floor(rect.minX / side)),
            column1: Int(floor((rect.maxX - 1e-9) / side)),
            row0: Int(floor(rect.minY / side)),
            row1: Int(floor((rect.maxY - 1e-9) / side))
        )
    }

    private func mountedLayers(_ index: Int) -> MacPageLayers {
        if let layers = mountedPages[index] { return layers }
        let layers = MacPageLayers(index: index)
        mountedPages[index] = layers
        documentView.layer?.addSublayer(layers.root)
        return layers
    }

    private func unmount(_ index: Int, _ layers: MacPageLayers) {
        rasterizer.cancelPage(index)
        layers.release()
        mountedPages[index] = nil
        removeDamagedOverlay(index)
    }

    private func unmountAll() {
        for (index, layers) in mountedPages {
            unmount(index, layers)
        }
        removeDamagedOverlays()
    }

    // MARK: Lazy pages

    /// Decodes a `.kallio`'s pages around the mounted ones ahead of time. Not waited for.
    private func prefetchPages(_ notebook: NotebookDocument, mounted: Range<Int>) {
        guard mounted != prefetchedRange, let session = notebook.kallioNotebook else { return }
        prefetchedRange = mounted
        session.prefetch(pageIndexes: Array((mounted.lowerBound - 8)..<(mounted.upperBound + 8)))
    }

    // MARK: Previews

    /// Previews for the pages just beyond the mounted range, further ahead the way we scroll.
    private func prefetchPreviews(model: XoppDocument, mounted: Range<Int>, keep: inout Set<String>) {
        let below = scrollDirection > 0 ? 6 : (scrollDirection < 0 ? 1 : 3)
        let above = scrollDirection < 0 ? 6 : (scrollDirection > 0 ? 1 : 3)
        for distance in stride(from: max(below, above), through: 1, by: -1) {
            if distance <= below {
                syncPreview(mounted.upperBound + distance - 1, model: model, priority: RasterPriority.nearbyPreview, keep: &keep)
            }
            if distance <= above {
                syncPreview(mounted.lowerBound - distance, model: model, priority: RasterPriority.nearbyPreview, keep: &keep)
            }
        }
    }

    /// Shows the stored preview on a mounted page, or queues the render.
    private func syncPreview(_ index: Int, model: XoppDocument, priority: Int, keep: inout Set<String>) {
        guard model.pages.indices.contains(index) else { return }
        let page = model.pages[index]
        let revision = page.revision
        let epoch = rasterizer.backdrops.epoch
        let layers = mountedPages[index]
        if layers?.hasPreview(revision: revision, epoch: epoch) == true { return }
        if deferredPreviews.contains(index) { return }
        let structure = model.structureGeneration
        if let image = previews.image(page: index, revision: revision, structure: structure) {
            layers?.setPreview(image, revision: revision, epoch: epoch)
            return
        }
        let id = rasterizer.previewID(page: index, revision: revision, backdrop: epoch, structure: structure)
        keep.insert(id)
        if rasterizer.hasCurrentJob(id: id) { return }
        let snapshot = PageSnapshot(page: page)
        let pixelWidth = PagePreviewStore.pixelWidth
        let pixelHeight = max(1, Int((Double(pixelWidth) * snapshot.height / max(snapshot.width, 1)).rounded()))
        rasterizer.renderPreview(
            page: index,
            snapshot: snapshot,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            priority: priority,
            handle: rasterizer.pdfDocument,
            epoch: epoch,
            structure: structure,
            counters: counters
        ) { [weak self, weak model] index, revision, image in
            guard let self, let model, self.notebook?.model === model else { return }
            guard model.structureGeneration == structure, self.rasterizer.backdrops.epoch == epoch else { return }
            guard index < model.pages.count, model.pages[index].revision == revision else { return }
            self.previews.store(page: index, revision: revision, structure: structure, image: image)
            self.mountedPages[index]?.setPreview(image, revision: revision, epoch: epoch)
            self.onPreviewStored?(index, image)
        }
    }

    /// The Pages sidebar's copy of the preview path (card 007 I1): the cached image when it is
    /// current, else a queued render at sidebar priority and nil for now. Uses the same job ids as
    /// the canvas' previews, so a mounted page's render serves both.
    func requestThumbnail(page index: Int) -> CGImage? {
        guard let notebook, notebook.model.pages.indices.contains(index) else { return nil }
        let model = notebook.model
        let page = model.pages[index]
        let revision = page.revision
        let epoch = rasterizer.backdrops.epoch
        let structure = model.structureGeneration
        if let image = previews.image(page: index, revision: revision, structure: structure) {
            return image
        }
        let id = rasterizer.previewID(page: index, revision: revision, backdrop: epoch, structure: structure)
        if rasterizer.hasCurrentJob(id: id) { return nil }
        let snapshot = PageSnapshot(page: page)
        let pixelWidth = PagePreviewStore.pixelWidth
        let pixelHeight = max(1, Int((Double(pixelWidth) * snapshot.height / max(snapshot.width, 1)).rounded()))
        rasterizer.renderPreview(
            page: index,
            snapshot: snapshot,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            priority: RasterPriority.sidebarThumbnail,
            handle: rasterizer.pdfDocument,
            epoch: epoch,
            structure: structure,
            counters: counters
        ) { [weak self, weak model] page, revision, image in
            guard let self, let model, self.notebook?.model === model else { return }
            guard model.structureGeneration == structure, self.rasterizer.backdrops.epoch == epoch else { return }
            guard page < model.pages.count, model.pages[page].revision == revision else { return }
            self.previews.store(page: page, revision: revision, structure: structure, image: image)
            self.mountedPages[page]?.setPreview(image, revision: revision, epoch: epoch)
            self.onPreviewStored?(page, image)
        }
        return nil
    }

    /// The sidebar's visible pages: their render jobs are not cancelled by a refresh.
    func setVisibleThumbnails(_ pages: Set<Int>) {
        guard pages != thumbnailPages else { return }
        thumbnailPages = pages
        setNeedsRefresh()
    }

    // MARK: Tiles

    private func syncTiles(_ layers: MacPageLayers, page: Page, structure: Int, keep: inout Set<String>) {
        guard !layers.specs.isEmpty else { return }
        let snapshot = PageSnapshot(page: page)
        let backdrop = rasterizer.backdrops.epoch
        let handle = rasterizer.pdfDocument
        let cover = layers.specs.reduce(CGRect.null) { $0.union($1.region) }
        // Reversed, so the top-left tile is the newest job and renders first.
        for spec in layers.specs.reversed() {
            let key = PageRasterizer.TileKey(
                page: layers.index,
                column: spec.index.column,
                row: spec.index.row,
                scaleKey: PageRasterizer.TileKey.scaleKey(for: spec.scale),
                revision: snapshot.revision,
                backdrop: backdrop,
                structure: structure
            )
            let id = key.id
            keep.insert(id)
            if layers.tiles.matches(scale: spec.scale, backdrop: backdrop, revision: snapshot.revision, at: spec.index) {
                continue
            }
            if rasterizer.hasCurrentJob(id: id) { continue }
            rasterizer.renderTile(
                key: key,
                snapshot: snapshot,
                region: spec.region,
                cover: cover,
                scale: spec.scale,
                pixelWidth: spec.pixelWidth,
                pixelHeight: spec.pixelHeight,
                priority: spec.inMargin ? RasterPriority.marginTile : RasterPriority.visibleTile,
                handle: handle,
                epoch: backdrop,
                counters: counters
            ) { [weak self, weak model = notebook?.model] key, image in
                guard let model else { return }
                self?.install(key, image: image, model: model)
            }
        }
    }

    private func install(_ key: PageRasterizer.TileKey, image: CGImage, model: XoppDocument) {
        guard notebook?.model === model, key.backdrop == rasterizer.backdrops.epoch else { return }
        guard key.structure == model.structureGeneration, key.page < model.pages.count else { return }
        if model.pages[key.page].revision != key.revision {
            // The page changed while this bitmap was in flight: ask again.
            invalidate()
            return
        }
        let index = TileIndex(column: key.column, row: key.row)
        guard let layers = mountedPages[key.page], let record = layers.tiles.records[index] else { return }
        guard PageRasterizer.TileKey.scaleKey(for: record.scale) == key.scaleKey else { return }
        if image.width != TilePlanner.tilePixels(record.region.width, scale: record.scale)
            || image.height != TilePlanner.tilePixels(record.region.height, scale: record.scale) {
            // A whiteboard edge tile grew while this was rendering.
            invalidate()
            return
        }
        layers.tiles.setImage(image, scale: record.scale, at: index, backdrop: key.backdrop, revision: key.revision)
        if !penDown { evictOverBudget() }
        onTileInstalled?(key.page, index)
        onTilesLanded?()
    }

    /// Over budget: margin and stale tiles go, farthest pages first.
    private func evictOverBudget() {
        var total = mountedPages.values.reduce(0) { $0 + $1.tiles.bytes }
        guard total > PageRasterizer.tileBudgetBytes else { return }
        let visible = visibleRect
        let anchorPage = mount.pageNearestCenter(visible)
        let farthestFirst = mountedPages.values.sorted { abs($0.index - anchorPage) > abs($1.index - anchorPage) }
        for layers in farthestFirst {
            let frame = pageFrame(layers.index)
            let onPage = visible.intersection(frame)
            let local = onPage.isNull || onPage.isEmpty ? CGRect.null : onPage.offsetBy(dx: -frame.minX, dy: -frame.minY)
            let anchor = local.isNull ? CGPoint.zero : CGPoint(x: local.midX, y: local.midY)
            for record in layers.tiles.recordsToEvict(outside: local, anchor: anchor) {
                total -= record.bytes
                layers.tiles.remove(record)
                if total <= PageRasterizer.tileBudgetBytes { return }
            }
        }
    }

    // MARK: Bookmarks & Ribbons

    /// Page bookmarks, keyed by the page object (PDF-10), so they follow moves, reorders, undo.
    let bookmarks = MacBookmarkStore()
    /// The page-corner ribbons: screen space, never part of a page.
    private(set) var ribbonOverlay: PageRibbonOverlayView?
    private var ribbonInput: PageRibbonInputHandler?
    private var bookmarkToast: MacBookmarkToast?
    /// The bookmarks changed: the sidebar's badges, list and the menu titles follow.
    var onBookmarksChanged: (() -> Void)?

    /// Opens the bookmark store for the loaded notebook. `defaultsKey` is the import-only copy in
    /// UserDefaults; a `.kallio` manifest is written back through `persist`.
    func loadBookmarks(defaultsKey: String?) {
        guard let notebook else {
            bookmarks.unload()
            bookmarksDidChange()
            return
        }
        bookmarks.load(
            pages: notebook.model.pages,
            labelsByPageId: notebook.manifestBookmarks,
            defaultsKey: defaultsKey
        ) { [weak notebook] labels in
            notebook?.updateBookmarks(labels)
        }
        notebook.seedManifestBookmarks(bookmarks.labelsByPageId(pages: notebook.model.pages))
        bookmarksDidChange()
    }

    /// The store changed, from a ribbon, the menu, a thumbnail or the sidebar.
    func bookmarksDidChange() {
        updateRibbons()
        onBookmarksChanged?()
    }

    /// Bookmark or un-bookmark one page. False where the page cannot be bookmarked at all
    /// (a whiteboard, a read-only notebook, an index off the end).
    @discardableResult
    func toggleBookmark(_ index: Int, announce: Bool = false) -> Bool {
        guard let notebook, !notebook.isReadOnly, !notebook.model.isWhiteboard,
              notebook.model.pages.indices.contains(index) else { return false }
        let page = notebook.model.pages[index]
        bookmarks.toggle(page, pages: notebook.model.pages)
        bookmarksDidChange()
        if announce {
            showBookmarkToast(bookmarks.has(page) ? "Page \(index + 1) bookmarked" : "Bookmark removed")
        }
        return true
    }

    /// A short message at the bottom of the canvas, there for 1.5 s.
    func showBookmarkToast(_ message: String) {
        bookmarkToast?.show(message, in: view)
    }

    /// Places one 44 pt target per visible page in the viewport overlay (card 015 M5). Called on
    /// every scroll and zoom step, so it must stay proportional to the pages on screen.
    func updateRibbons() {
        guard let overlay = ribbonOverlay else { return }
        guard let notebook else {
            overlay.update(targets: [:], marked: [])
            return
        }
        var targets: [Int: Box] = [:]
        var marked: Set<Int> = []
        let pages = notebook.model.pages
        if !notebook.model.isWhiteboard, !pages.isEmpty, mount.placements.count == pages.count {
            let margin = PageRibbon.targetSize
            let wanted = visibleRect.insetBy(dx: -margin, dy: -margin)
            for index in mount.pages(intersecting: wanted) where pages.indices.contains(index) {
                let screen = overlay.convert(pageFrame(index), from: documentView)
                guard let target = PageRibbon.target(page: Box(
                    minX: Double(screen.minX),
                    minY: Double(screen.minY),
                    maxX: Double(screen.maxX),
                    maxY: Double(screen.maxY)
                )) else { continue }
                targets[index] = target
                if bookmarks.has(pages[index]) { marked.insert(index) }
            }
        }
        overlay.update(targets: targets, marked: marked)
    }

    // MARK: Menu actions

    @objc func zoomIn(_ sender: Any?) {
        setZoom(scrollView.magnification * Self.zoomStep)
    }

    @objc func zoomOut(_ sender: Any?) {
        setZoom(scrollView.magnification / Self.zoomStep)
    }

    @objc func zoomActualSize(_ sender: Any?) {
        setZoom(1)
    }

    @objc func zoomFitWidth(_ sender: Any?) {
        setZoom(CGFloat(fitWidthZoom))
    }

    /// Where page navigation starts from.
    private var navigationPage: Int {
        revealedPage ?? mount.pageNearestCenter(visibleRect)
    }

    @objc func nextPage(_ sender: Any?) {
        reveal(page: navigationPage + 1)
    }

    @objc func previousPage(_ sender: Any?) {
        reveal(page: navigationPage - 1)
    }

    @objc func firstPage(_ sender: Any?) {
        reveal(page: 0)
    }

    @objc func lastPage(_ sender: Any?) {
        reveal(page: mount.placements.count - 1)
    }

    @objc func goToPage(_ sender: Any?) {
        let count = mount.placements.count
        guard count > 0, let window = view.window else { return }
        let alert = NSAlert()
        alert.messageText = "Go to Page"
        alert.informativeText = "Page 1 to \(count)"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        field.integerValue = navigationPage + 1
        alert.accessoryView = field
        alert.addButton(withTitle: "Go")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn,
                  let number = Int(field.stringValue.trimmingCharacters(in: .whitespaces)) else { return }
            self?.reveal(page: min(count, max(1, number)) - 1)
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard notebook != nil, let action = menuItem.action else { return false }
        let count = mount.placements.count
        switch action {
        case #selector(nextPage(_:)), #selector(lastPage(_:)):
            return !isWhiteboard && navigationPage < count - 1
        case #selector(previousPage(_:)), #selector(firstPage(_:)):
            return !isWhiteboard && navigationPage > 0
        case #selector(goToPage(_:)):
            return !isWhiteboard && count > 0
        default:
            return true
        }
    }
}

// MARK: Damaged pages

extension CanvasViewController {
    /// Shows, moves and removes the note over every mounted page whose entry could not be read.
    /// Pages load here when the tiles or previews have not loaded them yet; a damaged page draws
    /// its paper (and its PDF page) under the note and never takes an edit.
    private func refreshDamagedOverlays(mounted range: Range<Int>) {
        guard let notebook else {
            removeDamagedOverlays()
            return
        }
        let model = notebook.model
        for (index, overlay) in damagedOverlays
        where !range.contains(index) || !model.pages.indices.contains(index) {
            overlay.removeFromSuperview()
            damagedOverlays.removeValue(forKey: index)
        }
        var sawDamage = false
        for index in range where model.pages.indices.contains(index) {
            let page = model.pages[index]
            if !page.isLoaded { page.load() }
            guard page.damage != nil else {
                removeDamagedOverlay(index)
                continue
            }
            sawDamage = true
            let overlay = damagedOverlays[index] ?? newDamagedOverlay(index)
            overlay.frame = pageFrame(index)
        }
        if sawDamage, !announcedDamage {
            announcedDamage = true
            onDamagedPageSeen?()
        }
    }

    /// The note is a subview of the page stack, so it scrolls and zooms with its page.
    private func newDamagedOverlay(_ index: Int) -> MacDamagedPageOverlayView {
        let overlay = MacDamagedPageOverlayView(pageIndex: index)
        documentView.addSubview(overlay)
        damagedOverlays[index] = overlay
        return overlay
    }

    /// Keeps an existing note where its page is after a layout change.
    private func frameDamagedOverlays() {
        for (index, overlay) in damagedOverlays {
            overlay.frame = pageFrame(index)
        }
    }

    private func removeDamagedOverlay(_ index: Int) {
        damagedOverlays.removeValue(forKey: index)?.removeFromSuperview()
    }

    private func removeDamagedOverlays() {
        for overlay in damagedOverlays.values {
            overlay.removeFromSuperview()
        }
        damagedOverlays.removeAll()
    }
}
