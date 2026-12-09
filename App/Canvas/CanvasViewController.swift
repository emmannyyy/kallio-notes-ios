import KallioEditor
import UIKit
import UniformTypeIdentifiers
import XoppCore
import XoppFind
import XoppRender
import XoppSync

/// The editor canvas. Builds page snapshots on the main thread and hands only those to the raster queue.
final class CanvasViewController: UIViewController, UIDocumentPickerDelegate, UIGestureRecognizerDelegate {
    var session: DocumentSession?
    var document: XoppDocument
    let scrollView = DocumentScrollView()
    let rasterizer = PageRasterizer()
    let previews = PagePreviewStore()
    let counters = PerfCounters()
    let debug = DebugBridge()
    let wetView = WetInkView()
    let laserView = LaserOverlayView()
    let toolbar = EditorToolbar()
    let showToolbarButton = UIButton(type: .system)
    let strokeGesture = StrokeGestureRecognizer()
    var pipeline: InkInputPipeline!
    var coordinator: CommitCoordinator!
    var laserController: LaserController!
    var penDown = false
    var fingerDraws = false
    var publishHashes = false
    var tileEpoch = 0
    #if DEBUG
    var replayDone = false
    var replayError: String?
    var replayStrokes: [ReplayStroke] = []
    var replayScript: String?
    var replayActionQueue: [String] = []
    var replayStep = 0
    #endif
    var wetHold: (page: Int, tiles: Set<TileIndex>)?
    /// The previous stroke, parked on `heldLayer`, because a new stroke started while its tiles were in flight.
    var heldHold: (page: Int, tiles: Set<TileIndex>)?
    /// Tiles were invalidated while the pen was down, so the next pen-up must sync even if the stroke appended.
    var tilesStale = false
    var anchor: StrokeAnchor?
    var lastStrokeXML = ""
    var lastStrokeMinWidth = 0.0
    var lastStrokePage = -1
    var lastStrokeX = 0.0
    var lastStrokeY = 0.0
    var drawingTool: DrawingTool = .pen
    var editorTool: CanvasTool = .pen
    /// ZOM-06: Space is held on a hardware keyboard, so a drag (finger, Pencil or mouse) pans.
    private(set) var spacePanHeld = false
    var previousEditorTool: CanvasTool = .pen
    var squiggleEnabled = true
    var eraser: EraserController!
    var pencil: PencilInteractionController!
    var penType = defaultPenType
    var stabilizerLevel: StabilizerLevel = .light
    var penSeen = false
    var fingerDrawsChosen = false
    /// The first Pencil stroke turns Finger draws off when the user has not chosen it.
    var pendingFingerOff = false
    var showLatency = false
    var penColor = Rgba(r: 0x33, g: 0x33, b: 0xcc)
    var penWidth = 0.85
    var penStyle: LineStyle = .solid
    var highlighterColor = Rgba(r: 255, g: 255, b: 0)
    var highlighterWidth = 8.5
    var highlighterStyle: LineStyle = .solid
    var formulaColor = Rgba(r: 0, g: 0, b: 0)
    var inkColor: Rgba {
        get { editorTool == .highlighter ? highlighterColor : penColor }
        set {
            if editorTool == .highlighter { highlighterColor = newValue } else { penColor = newValue }
        }
    }
    var inkWidth: Double {
        get { editorTool == .highlighter ? highlighterWidth : penWidth }
        set {
            if editorTool == .highlighter { highlighterWidth = newValue } else { penWidth = newValue }
        }
    }
    var inkStyle: LineStyle {
        get { editorTool == .highlighter ? highlighterStyle : penStyle }
        set {
            if editorTool == .highlighter { highlighterStyle = newValue } else { penStyle = newValue }
        }
    }
    var holdSnap: HoldToSnapController!
    var shapeTool: ShapeToolController!
    var rulerController: RulerController!
    let rulerGesture = RulerGestureRecognizer()
    var selection: SelectionController!
    var touchCommands: MultiTouchCommandRecognizer!
    var images: ImageInsertController!
    var textTool: TextToolController!
    var latex: LatexController!
    var threeHold: (zoom: CGFloat, offset: CGPoint)?
    let layerPanel = LayerPanel()
    let pageSidebar = PageSidebar()
    let findBar = FindBar()
    let findResults = FindResultsPanel()
    let bookmarks = BookmarkStore()
    let ribbons = PageRibbonController()
    let bookmarkToast = BookmarkToast()
    let pdfReader = PdfTextReader()
    var pdfText = PdfTextState()
    let pdfCopyButton = UIButton(type: .system)
    var pickingForAppend = false
    /// Strips in an old notebook's "Tape" layer: the peeked ones (runtime only) and the peek tap.
    var tapeRevealed = Set<ObjectIdentifier>()
    let tapeTap = UITapGestureRecognizer()
    /// SHP-17: a one-finger tap on a shape while drawing opens its handles (the tool stays).
    let shapeTap = UITapGestureRecognizer()
    var shapeTapBeganAt: TimeInterval = 0
    /// UI tests: the saved file's page-1 strokes, read back after `debug-save-read`.
    var savedShapeFacts: [[String: Any]] = []
    var savedShapeReads = 0
    var lastAppendMessage = ""
    let findIndex = FindIndex()
    /// The open notebook's handwriting index (`FND-07`), and the search over it.
    var findInk: FindInkSession?
    /// The reading of the PDF's scanned pages (`FND-09`), and how long the last search took.
    var findScan: FindScanSession?
    var findLastSearchMilliseconds: Double?
    /// The part of the scroll view's top inset that is room for the find bar (`findScrollRoom`).
    private(set) var appliedFindRoom: CGFloat = 0
    var findTickets = FindTickets()
    let findThrottle = FindThrottle()
    var findState = FindState()
    var structureWired = false
    /// Page under the last pen or selection, and the indicator page at that moment.
    var focusPage: Int?
    var focusIndicator: Int?
    var lastStructureCenter = -1
    /// The note over each damaged page (spec §8), by page index.
    var damagedOverlays: [Int: DamagedPageOverlayView] = [:]
    /// The places input was refused and already explained, so the toast shows once each.
    private var announcedBlocks = Set<String>()
    #if DEBUG
    /// Page points the UI test samples after a move/undo. Empty unless a replay sets them.
    var inkProbes: [(x: Double, y: Double)] = []
    var scriptZoom = -1.0
    #endif
    var previewRenders = 0
    var onPreviewStored: ((Int, CGImage) -> Void)?
    var holdShape = true
    var inkGesture: CanvasInkGesture = .draw
    var edgeSide: Int?
    var edgeStart: CGPoint?
    let palm = PalmGuardController()
    let hover = HoverController()
    let hud = LatencyHUD()
    #if DEBUG
    var replayPan: Double?
    var replayPanAgeMs = 100.0
    let runReplayButton = UIButton(type: .system)
    #endif
    let fingerButton = UIButton(type: .system)
    let forceRerenderButton = UIButton(type: .system)
    let ghostButton = UIButton(type: .system)
    private let dismissToolbarFocusTap = UITapGestureRecognizer()
    private var holdWork: DispatchWorkItem?
    private var previewWork: DispatchWorkItem?
    private let indicator = UILabel()
    let splineBar = SplineFinishBar()
    /// Double-tap finishes a tap-built spline. Enabled only while one is in progress.
    let splineDoubleTap = UITapGestureRecognizer()
    private let newPdfButton = UIButton(type: .system)
    private let pickPdfButton = UIButton(type: .system)
    private let dismissMissingButton = UIButton(type: .system)
    private let exportButton = UIButton(type: .system)
    private let printButton = UIButton(type: .system)
    private let debugDrawButton = UIButton(type: .system)
    #if DEBUG || XW_TEST_HOOKS
    private let saveReadButton = UIButton(type: .system)
    #endif
    private let shareButton = UIButton(type: .system)
    private let missingLabel = UILabel()
    /// Own strip under the toolbar for the missing-PDF reminder. The canvas is inset below it.
    private let missingStrip = MissingPdfStrip()
    private let missingOverlay = MissingPdfOverlayView()
    /// The missing-PDF or page-count dialog is up: the canvas, toolbar and shortcuts ignore input.
    private(set) var editorModal = false
    private var modalSavedRecognizers: [ObjectIdentifier: Bool] = [:]
    private let openingOverlay = UIView()
    private let openingLabel = UILabel()
    private var missingBannerDismissed = false
    private var missingDialogDeferred = false
    private var missingDialogError: String?
    private var pendingWrongPages = false
    private var fittedWidth: CGFloat = -1
    private var fittedHeight: CGFloat = -1
    private var fittedScale: CGFloat = 0
    private var tileLimit = 0
    private var lastFrameKey: FrameKey?
    var cachedStrokeCounts: [Int]?
    private var prefetchedCenter: Int?
    private var adjustingLayout = false
    private var missingPdfName: String?
    private var bannerText: String?
    private var pickingForExisting = false
    private var autosaveSession: DocumentSession?
    private var lastShareName = ""
    private var lastShareEntries: [String] = []
    private var shareBusy = false
    private let shareBanner = ShareStatusBanner()
    private let shareScrim = UIControl()
    private var sampledPdfURL: URL?
    private var sampledPdfColor = false
    private var memoryTrims = 0
    private var memoryTrimDroppedTiles = 0
    private let memoryButton = UIButton(type: .system)
    private var initialPdf: PdfDocumentHandle?
    private var initialBanner: String?
    private var initialViewport: TabViewport?
    /// Set when `-xwPdfPages` built a notebook. Opened in `viewDidLoad`.
    private static var launchedPdfURL: URL?

    init(
        session: DocumentSession? = nil,
        initialPdf: PdfDocumentHandle? = nil,
        initialBanner: String? = nil,
        initialViewport: TabViewport? = nil
    ) {
        self.session = session
        self.initialPdf = initialPdf
        self.initialBanner = initialBanner
        self.initialViewport = initialViewport
        self.document = session?.document ?? CanvasViewController.openingDocument()
        super.init(nibName: nil, bundle: nil)
        Self.liveCount += 1
    }

    /// Canvases alive in memory (one per loaded tab). The tab UI test checks evicted tabs free theirs.
    nonisolated(unsafe) private(set) static var liveCount = 0

    deinit {
        Self.liveCount -= 1
    }

    required init?(coder: NSCoder) {
        document = CanvasViewController.openingDocument()
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // In-app Appearance or system switch: CGColor-backed chrome and the debug bridge follow.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (canvas: CanvasViewController, _: UITraitCollection) in
            canvas.publishDebug()
        }
        if LaunchArgs.current.contains("-xwDark") {
            overrideUserInterfaceStyle = .dark
        }
        view.backgroundColor = BarChrome.desk
        scrollView.frame = view.bounds
        view.addSubview(scrollView)
        view.insertSubview(wetView, aboveSubview: scrollView)
        view.insertSubview(laserView, aboveSubview: wetView)
        // Just above the pages: under the wet ink, the ruler and all chrome.
        ribbons.attach(self, above: scrollView)
        if let handle = initialPdf {
            rasterizer.pdfDocument = handle
            initialPdf = nil
        } else if session != nil, let handle = AppModel.shared.takePDF() {
            rasterizer.pdfDocument = handle
        } else if let url = Self.launchedPdfURL {
            rasterizer.pdfDocument = try? PdfDocumentHandle(url: url)
        }
        scrollView.load(document)
        rasterizer.onBecameIdle = { [weak self] in
            self?.noteLoadedPages()
            self?.publishDebug()
        }
        scrollView.onEvent = { [weak self] event in
            guard let self else { return }
            if event == .scroll || event == .zooming {
                if EditorKeyCommands.typing(self.toolbar) {
                    self.toolbar.endEditing(true)
                }
                if self.wetHold != nil || self.heldHold != nil {
                    self.dropHeldInk()
                }
            }
            self.selection?.viewportChanged()
            self.laserController?.viewportChanged()
            self.sync(event)
        }

        indicator.accessibilityIdentifier = "page-indicator"
        indicator.font = .systemFont(ofSize: 15, weight: .medium)
        indicator.textAlignment = .center
        indicator.textColor = .label
        indicator.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.92)
        indicator.layer.cornerRadius = 8
        indicator.clipsToBounds = true
        indicator.text = "1 / \(document.pages.count)"
        view.addSubview(indicator)
        #if DEBUG || XW_TEST_HOOKS
        view.addSubview(debug.view)
        #endif
        hover.attach(to: view)
        #if DEBUG || XW_TEST_HOOKS
        hud.install(in: view)
        #endif
        hud.displayMilliseconds = { [weak self] in self?.wetView.meter.last ?? 0 }
        hud.findText = { [weak self] in self?.findHUDText ?? "" }
        hud.estimateCounts = { [weak self] in
            let values = self?.counters.snapshot
            return (values?.estimatesRemembered ?? 0, values?.estimatesReceived ?? 0, values?.estimatesApplied ?? 0)
        }
        configureChrome()
        installFind()
        installPdfText()
        installTape()
        installShapeTap()
        loadBookmarks()
        ribbons.update()
        if session != nil {
            missingPdfName = session?.missingPdf
            if let banner = initialBanner {
                bannerText = banner
                initialBanner = nil
            } else if let banner = AppModel.shared.takeBanner() {
                bannerText = banner
            }
            updateMissingBanner()
            startAutosaveIfNeeded()
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(memoryWarning),
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsDidChange),
            name: AppSettings.didChangeNotification,
            object: nil
        )
        dismissToolbarFocusTap.addTarget(self, action: #selector(canvasTappedToDismissToolbarFocus))
        dismissToolbarFocusTap.cancelsTouchesInView = false
        dismissToolbarFocusTap.delegate = self
        view.addGestureRecognizer(dismissToolbarFocusTap)
    }

    @objc private func canvasTappedToDismissToolbarFocus() {
        if EditorKeyCommands.typing(toolbar) {
            toolbar.endEditing(true)
            becomeFirstResponder()
        } else if findBar.field.isFirstResponder {
            // The find bar stays open with its matches; the canvas gets the keyboard back.
            findBar.field.resignFirstResponder()
            becomeFirstResponder()
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // PDF-10: a finger on a bookmark ribbon is for the ribbon only.
        if gestureRecognizer === shapeTap || gestureRecognizer === tapeTap,
           ribbons.claims(touch) != nil {
            return false
        }
        if gestureRecognizer === shapeTap {
            shapeTapBeganAt = touch.timestamp
            return true
        }
        guard gestureRecognizer === dismissToolbarFocusTap else { return true }
        if findBar.field.isFirstResponder {
            // A touch on the find bar or its results list keeps the keyboard.
            if !findResults.isHidden, findResults.point(inside: touch.location(in: findResults), with: nil) { return false }
            return !findBar.point(inside: touch.location(in: findBar), with: nil)
        }
        guard EditorKeyCommands.typing(toolbar) else { return false }
        let point = touch.location(in: toolbar)
        return !toolbar.point(inside: point, with: nil)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        // The tape peek tap never takes a tap away from another tool's recogniser.
        gestureRecognizer === dismissToolbarFocusTap || gestureRecognizer === tapeTap
            || gestureRecognizer === shapeTap
    }

    @objc private func settingsDidChange() {
        let settings = AppSettings.load()
        squiggleEnabled = storedSquiggle()
        holdShape = storedHoldShape()
        toolbar.rebuildMenu()
        setPenType(settings.penType, save: false)
        setStabilizer(settings.stabilizer, save: false)
        if settings.fingerDraws != fingerDraws {
            setFingerDraws(settings.fingerDraws, save: false)
        }
        #if DEBUG
        if settings.latencyHUD != showLatency {
            showLatency = settings.latencyHUD
            hud.setShown(showLatency)
            toolbar.setOptions(
                penType: penType,
                stabilizer: stabilizerLevel,
                fingerDraws: fingerDraws,
                showLatency: showLatency
            )
            publishDebug()
        }
        #endif
        let shouldHide = settings.hideToolbar
        if toolbar.isHidden != shouldHide {
            toolbar.isHidden = shouldHide
            showToolbarButton.isHidden = !shouldHide
            view.setNeedsLayout()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let insetChanged = applyToolbarInset()
        let previousBounds = scrollView.bounds
        let previousOffset = scrollView.contentOffset
        scrollView.frame = view.bounds
        wetView.frame = scrollView.frame
        laserView.frame = scrollView.frame
        if penDown, previousBounds.size != scrollView.bounds.size {
            // Rotation or a split-view resize: the anchor's canvas size is stale. Cancelling
            // the recognizer delivers touchesCancelled.
            strokeGesture.isEnabled = false
            strokeGesture.isEnabled = !editorModal
        }
        let scale = scrollView.screenScale
        let widthChanged = abs(scrollView.bounds.width - fittedWidth) > 0.5
        let heightChanged = abs(scrollView.bounds.height - fittedHeight) > 0.5
        let scaleChanged = abs(scale - fittedScale) > 0.1
        if boundsAreReady, !adjustingLayout, !scrollView.isZooming,
           widthChanged || heightChanged || scaleChanged {
            adjustingLayout = true
            let first = fittedWidth < 0
            let center = first ? nil : scrollView.zoom1Point(bounds: previousBounds, offset: previousOffset)
            scrollView.performWithoutEvents {
                if document.isWhiteboard {
                    // A whiteboard opens at 100 % from its top-left corner and keeps the
                    // user's zoom on rotation (web #30).
                    fittedWidth = scrollView.bounds.width
                    // A tab coming back restores its own zoom and offset (tabs, #15).
                    let restored = first ? initialViewport : nil
                    if first {
                        scrollView.openBoardAtStart()
                        if let restored {
                            initialViewport = nil
                            applyRestoredViewport(restored)
                        }
                    } else if let center {
                        scrollView.restoreViewportCenter(to: center)
                    }
                    scrollView.growBoardIfNeeded()
                    if let restored, restored.hasOffset {
                        // The board may only have grown far enough for the saved offset just now.
                        applyRestoredViewport(restored)
                    }
                    if let center, !first {
                        scrollView.restoreViewportCenter(to: center)
                    }
                    scrollView.snapPageOrigins()
                } else {
                    if widthChanged || scaleChanged {
                        fittedWidth = scrollView.bounds.width
                        scrollView.fitWidth()
                    }
                    if first {
                        if let saved = initialViewport {
                            initialViewport = nil
                            applyRestoredViewport(saved)
                        } else {
                            scrollView.pinToTop()
                        }
                    } else if let center {
                        scrollView.restoreViewportCenter(to: center)
                    }
                    scrollView.snapPageOrigins()
                }
            }
            fittedHeight = scrollView.bounds.height
            fittedScale = scale
            adjustingLayout = false
            sync(.settled)
        }
        layoutStructureChrome()
        placeChrome()
        layoutRuler(stripHeight: missingStripHeight)
        #if DEBUG
        RulerDemo.startIfRequested(self)
        #endif
        // After the chrome is placed: the ribbons keep clear of the "show toolbar" button.
        ribbons.update()
        if insetChanged, !adjustingLayout {
            // The strip or toolbar moved the page (#67). When every page is already mounted
            // (landscape, short pages) the frame key is unchanged and `sync` returns early, so the
            // debug bridge is published here as well.
            sync(.settled)
            publishDebug()
        }
    }

    private var boundsAreReady: Bool {
        scrollView.bounds.width > 1 && scrollView.bounds.height > 1
    }

    func captureViewport() -> TabViewport {
        guard isViewLoaded, boundsAreReady else {
            return initialViewport ?? TabViewport()
        }
        return TabViewport(
            page: currentPageIndex,
            zoom: Double(scrollView.zoomScale),
            offsetX: Double(scrollView.contentOffset.x),
            offsetY: Double(scrollView.contentOffset.y),
            hasOffset: true
        )
    }

    private func applyRestoredViewport(_ saved: TabViewport) {
        if saved.zoom > 0 {
            let clamped = min(scrollView.maximumZoomScale, max(scrollView.minimumZoomScale, CGFloat(saved.zoom)))
            scrollView.setZoomScale(clamped, animated: false)
            scrollView.contentSize = scrollView.contentView.frame.size
            scrollView.updateCentering()
        }
        if saved.hasOffset {
            let target = scrollView.clampedContentOffset(CGPoint(x: saved.offsetX, y: saved.offsetY))
            scrollView.setContentOffset(target, animated: false)
        } else if saved.page > 0, document.pages.indices.contains(saved.page) {
            scrollView.revealPage(saved.page)
        } else {
            scrollView.pinToTop()
        }
    }

    /// Called when a cached tab becomes the visible tab again. Re-binds shared delegates and syncs prefs.
    func becomeActiveTab() {
        guard isViewLoaded else { return }
        AppModel.shared.onAttachDroppedPdf = { [weak self] url in
            self?.attachPDF(url)
        }
        FileMenu.onInsertPhotos = { [weak self] in self?.images.presentPhotos() }
        FileMenu.onInsertFiles = { [weak self] in self?.images.presentFiles() }
        FileMenu.onPasteImage = { [weak self] in self?.images.pasteFromSystem() }
        FileMenu.onShortcuts = { [weak self] in self?.keyShortcuts() }
        FileMenu.onFind = { [weak self] in self?.openFind() }
        // FileMenu.isWhiteboard is shared by every tab: point it back at this notebook.
        applyWhiteboardChrome()
        wireStructureChrome()
        applyToolbarHidden()
        let tools = ToolState.load()
        setPenType(tools.penType, save: false)
        setStabilizer(tools.stabilizer, save: false)
        #if DEBUG
        let latency = AppSettings.load().latencyHUD
        if latency != showLatency {
            showLatency = latency
            hud.setShown(latency)
            toolbar.setOptions(penType: penType, stabilizer: stabilizerLevel, fingerDraws: fingerDraws, showLatency: latency)
        }
        #endif
        toolbar.setHistory(canUndo: coordinator?.canUndo ?? false, canRedo: coordinator?.canRedo ?? false)
        updateSaveBanner()
        becomeFirstResponder()
        sync(.settled)
        publishDebug()
    }

    /// Called before this tab is hidden when switching to another tab or to the Library.
    func willDeactivateTab() {
        guard isViewLoaded else { return }
        textTool?.commit()
        finishSpline(keep: true)
        toolbar.closeShareMenu()
        toolbar.closePresetEditors()
        laserController?.clear()
        if rulerGesture.isHolding {
            rulerGesture.isEnabled = false
            rulerGesture.isEnabled = true
        }
        if penDown {
            strokeGesture.isEnabled = false
            strokeGesture.isEnabled = true
        }
    }

    /// Releases heavy tile, preview, backdrop, and decoded-image caches when a tab is evicted.
    func releaseHeavyMemory() {
        guard isViewLoaded else { return }
        willDeactivateTab()
        rulerController?.park(key: session?.notebookId ?? "")
        stopFindIndex()
        rasterizer.cancelAll()
        rasterizer.pdfDocument = nil
        rasterizer.images.removeAll()
        rasterizer.backdrops.removeAll()
        previews.removeAll()
        for pageView in scrollView.pageViews {
            pageView.releaseTiles()
            pageView.setPreview(nil)
        }
    }

    private struct FrameKey: Equatable {
        var mounted: [Int]
        var center: Int
        var scaleKey: Int
        var allowTiles: Bool
        var fast: Bool
        var ranges: [String]
        var revisions: [Int]
        var epoch: Int
        var structure: Int
    }

    func sync(_ event: ViewportEvent, refreshPreviews: Bool = true) {
        // No new tiles while the nib is down. The page cannot move, and a re-tile would blink.
        if penDown { return }
        // Whiteboard: keep board past the view (not mid-pinch; the settle grows it).
        // The tile ranges can stay the same while edge tiles change size, so re-tile.
        // Not before the first layout opened the board at 100 %: a tab that becomes active
        // syncs earlier, and growing at the fit-width zoom would make the board far too big.
        if event != .zooming, fittedWidth >= 0, scrollView.growBoardIfNeeded() {
            markFrameDirty()
        }
        textTool?.relayout()
        ribbons.update()
        if event == .settled {
            scrollView.snapPageOrigins()
        }
        let mounted = scrollView.mountedPageIndexes()
        let allowTiles = event != .zooming
        let fast = event == .scroll && scrollView.isMovingFast
        let center = scrollView.pageNearestCenter
        if center != lastStructureCenter {
            lastStructureCenter = center
            if !layerPanel.isHidden || !pageSidebar.isHidden {
                refreshStructureChrome()
            }
        }
        let label = "\(center + 1) / \(document.pages.count)"
        if indicator.text != label { indicator.text = label }
        toolbar.setPage(page: center + 1, count: document.pages.count)
        toolbar.setZoomPercent(Int((Double(scrollView.zoomScale) * 100).rounded()))
        syncFind()
        findInk?.setVisible(center)
        findInk?.documentChanged()
        refreshFindScan()
        findScan?.setVisible(findVisiblePdfPage)
        syncTapeTap()
        if editorTool == .select {
            syncPdfLinks()
            placePdfCopyButton()
        }
        let key = FrameKey(
            mounted: mounted.sorted(),
            center: center,
            scaleKey: allowTiles ? PageRasterizer.TileKey.scaleKey(for: scrollView.tilePixelScale) : 0,
            allowTiles: allowTiles,
            fast: fast,
            ranges: allowTiles ? tileRangeKeys(mounted: mounted, fast: fast) : [],
            revisions: document.pages.map(\.revision),
            epoch: rasterizer.backdrops.epoch,
            structure: document.structureGeneration
        )
        if key == lastFrameKey { return }
        lastFrameKey = key

        var keep: Set<String> = []
        var wanted = 0
        for pageView in scrollView.pageViews {
            guard mounted.contains(pageView.index) else {
                pageView.releaseTiles()
                pageView.setPreview(nil)
                continue
            }
            if refreshPreviews {
                keep.formUnion(syncPreview(pageView))
            }
            guard allowTiles else { continue }
            if fast, isPDF(pageView.page) { continue }
            let specs = tileSpecs(for: pageView)
            wanted += specs.count
            pageView.tiles.apply(specs)
            keep.formUnion(syncTiles(pageView, specs: specs))
        }
        if refreshPreviews {
            keep.formUnion(prefetchPreviews(around: center, mounted: mounted))
            if !pageSidebar.isHidden {
                for page in pageSidebar.visiblePages {
                    keep.insert(previewIdentifier(page))
                }
            }
            if !findResults.isHidden {
                for page in findResults.pagesToKeep {
                    keep.insert(previewIdentifier(page))
                }
            }
        }
        if allowTiles {
            tileLimit = wanted
            if refreshPreviews {
                rasterizer.cancel(idsNotIn: keep)
            }
            evictOverBudget()
        }
        let visible = Set(mounted.filter { scrollView.pageIntersectsViewport($0) })
        rasterizer.backdrops.setPinnedPages(visible)
        prefetchNearby(center: center, mounted: mounted)
        refreshDamageOverlays(mounted: mounted)
        noteLoadedPages()
        publishDebug()
    }

    /// `.kallio`: decode the pages around the view before they are asked for.
    private func prefetchNearby(center: Int, mounted: Set<Int>) {
        guard let notebook = session?.notebook, center != prefetchedCenter else { return }
        prefetchedCenter = center
        let low = (mounted.min() ?? center) - 2
        let high = (mounted.max() ?? center) + 2
        notebook.prefetch(pageIndexes: Array(low...high))
    }

    /// Drawing a lazy page loads it: Find and the tape tap then take it into account.
    private func noteLoadedPages() {
        guard session?.notebook != nil else { return }
        findInk?.documentChanged()
        syncTapeTap()
    }

    // MARK: - Damaged pages and read-only notebooks

    /// A page whose entry would not read (spec §8) shows its paper and a note, and takes no ink.
    private func refreshDamageOverlays(mounted: Set<Int>) {
        for (index, overlay) in damagedOverlays.map({ ($0.key, $0.value) }) {
            let current = scrollView.pageViews.indices.contains(index) ? scrollView.pageViews[index] : nil
            if !mounted.contains(index) || overlay.superview !== current {
                overlay.removeFromSuperview()
                damagedOverlays[index] = nil
            }
        }
        for index in mounted where scrollView.pageViews.indices.contains(index) {
            let pageView = scrollView.pageViews[index]
            pageView.page.load()
            let damaged = pageView.page.damage != nil
            if damaged {
                if let existing = damagedOverlays[index] {
                    pageView.bringSubviewToFront(existing)
                } else {
                    let overlay = DamagedPageOverlayView(pageIndex: index)
                    overlay.frame = pageView.bounds
                    overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                    pageView.addSubview(overlay)
                    damagedOverlays[index] = overlay
                }
            } else if let overlay = damagedOverlays.removeValue(forKey: index) {
                overlay.removeFromSuperview()
            }
        }
    }

    /// False when the notebook was made by a newer version and is read-only (spec §7).
    func notebookAcceptsEdit() -> Bool {
        guard session?.isReadOnly == true else { return true }
        if announcedBlocks.insert("read-only").inserted {
            showBookmarkToast("Update Kallio Notes to edit this notebook.")
        }
        return false
    }

    /// False when `pageIndex` is missing, damaged (spec §8), or belongs to a read-only notebook.
    func pageIndexAcceptsEdit(_ pageIndex: Int) -> Bool {
        guard document.pages.indices.contains(pageIndex) else { return false }
        return pageAcceptsEdit(document.pages[pageIndex], index: pageIndex)
    }

    /// False when this page must not be edited: it is damaged (spec §8), or the notebook was made
    /// by a newer version and is read-only (spec §7). Says why at the bottom, once per page (once
    /// for a read-only notebook).
    func pageAcceptsInput(_ pageView: PageView) -> Bool {
        pageAcceptsEdit(pageView.page, index: pageView.index)
    }

    private func pageAcceptsEdit(_ page: Page, index: Int) -> Bool {
        page.load()
        if page.damage != nil {
            if announcedBlocks.insert("page-\(index)").inserted {
                showBookmarkToast("This page is damaged and can't be edited.")
            }
            return false
        }
        return notebookAcceptsEdit()
    }

    /// Cheap stand-in for the tile set: row and column span of the expanded viewport.
    private func tileRangeKeys(mounted: Set<Int>, fast: Bool) -> [String] {
        scrollView.pageViews.compactMap { pageView in
            guard mounted.contains(pageView.index) else { return nil }
            if fast, isPDF(pageView.page) { return "\(pageView.index):wait" }
            return tileRangeKey(pageView)
        }
    }

    private func tileRangeKey(_ pageView: PageView) -> String {
        let scale = scrollView.tilePixelScale
        guard scale > 0 else { return "\(pageView.index):0" }
        let local = expandedLocalRect(pageView)
        guard !local.isNull, local.width > 0, local.height > 0 else { return "\(pageView.index):none" }
        let indexes = TileGrid.tiles(
            intersecting: local,
            scale: scale,
            margin: 0,
            pageWidth: pageView.page.width,
            pageHeight: pageView.page.height
        )
        guard !indexes.isEmpty else { return "\(pageView.index):none" }
        let columns = indexes.map(\.column)
        let rows = indexes.map(\.row)
        return "\(pageView.index):\(columns.min()!)-\(columns.max()!),\(rows.min()!)-\(rows.max()!)"
    }

    private func isPDF(_ page: Page) -> Bool {
        if case .pdf = page.background { return true }
        return false
    }

    private func syncPreview(_ pageView: PageView) -> Set<String> {
        let onScreen = scrollView.pageIntersectsViewport(pageView.index)
        return enqueuePreview(
            page: pageView.index,
            priority: onScreen ? RasterPriority.preview : RasterPriority.nearbyPreview,
            attach: true
        )
    }

    /// Pages within three of the viewport, so a fling does not land on a blank page.
    /// Mounted pages already request a preview at a higher priority.
    private func prefetchPreviews(around center: Int, mounted: Set<Int>) -> Set<String> {
        guard !document.pages.isEmpty else { return [] }
        let lower = max(0, center - 3)
        let upper = min(document.pages.count - 1, center + 3)
        guard lower <= upper else { return [] }
        var keep: Set<String> = []
        for index in lower...upper where !mounted.contains(index) {
            keep.formUnion(enqueuePreview(page: index, priority: RasterPriority.nearbyPreview, attach: false))
        }
        return keep
    }

    func previewIdentifier(_ page: Int) -> String {
        guard document.pages.indices.contains(page) else { return "" }
        return rasterizer.previewID(
            page: page,
            revision: document.pages[page].revision,
            backdrop: rasterizer.backdrops.epoch,
            structure: document.structureGeneration
        )
    }

    func enqueuePreview(page: Int, priority: Int, attach: Bool) -> Set<String> {
        guard document.pages.indices.contains(page) else { return [] }
        // A whiteboard has no full-page bitmap: its cost must follow the ink on screen, not the
        // size of the board (web #30). Tiles paint on the white page view.
        if document.isWhiteboard { return [] }
        let revision = document.pages[page].revision
        let structure = document.structureGeneration
        if let image = previews.image(page: page, revision: revision, structure: structure) {
            if attach, scrollView.pageViews.indices.contains(page) {
                scrollView.pageViews[page].setPreview(image)
            }
            return []
        }
        let epoch = rasterizer.backdrops.epoch
        let handle = rasterizer.pdfDocument
        let id = rasterizer.previewID(page: page, revision: revision, backdrop: epoch, structure: structure)
        if rasterizer.hasCurrentJob(id: id) { return [id] }
        let snapshot = PageSnapshot(page: document.pages[page])
        let pixelWidth = PagePreviewStore.pixelWidth
        let pixelHeight = max(1, Int((Double(pixelWidth) * snapshot.height / max(snapshot.width, 1)).rounded()))
        rasterizer.renderPreview(
            page: page,
            snapshot: snapshot,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            priority: priority,
            handle: handle,
            epoch: epoch,
            structure: structure,
            counters: counters
        ) { [weak self] page, revision, image in
            guard let self else { return }
            self.previewRenders += 1
            guard self.document.structureGeneration == structure else { return }
            guard page < self.document.pages.count, self.document.pages[page].revision == revision else { return }
            self.previews.store(page: page, revision: revision, structure: structure, image: image)
            self.onPreviewStored?(page, image)
            guard self.scrollView.mountedPageIndexes().contains(page) else { return }
            guard self.scrollView.pageViews.indices.contains(page) else { return }
            self.scrollView.pageViews[page].setPreview(image)
        }
        return [id]
    }

    private func syncTiles(_ pageView: PageView, specs: [TileLayerController.Spec]) -> Set<String> {
        var keep: Set<String> = []
        let snapshot = PageSnapshot(page: pageView.page, revealedTape: tapeRevealed)
        let backdrop = rasterizer.backdrops.epoch
        let handle = rasterizer.pdfDocument
        let cover = specs.reduce(CGRect.null) { partial, spec in
            partial.isNull ? spec.region : partial.union(spec.region)
        }
        for spec in specs {
            let key = PageRasterizer.TileKey(
                page: pageView.index,
                column: spec.index.column,
                row: spec.index.row,
                scaleKey: PageRasterizer.TileKey.scaleKey(for: spec.scale),
                revision: snapshot.revision,
                backdrop: backdrop,
                structure: document.structureGeneration
            )
            keep.insert(key.id)
            if pageView.tiles.matches(scale: spec.scale, backdrop: backdrop, revision: snapshot.revision, at: spec.index) {
                continue
            }
            if rasterizer.hasCurrentJob(id: key.id) { continue }
            let priority = spec.inMargin ? RasterPriority.marginTile : RasterPriority.visibleTile
            rasterizer.renderTile(
                key: key,
                snapshot: snapshot,
                region: spec.region,
                cover: cover,
                scale: spec.scale,
                pixelWidth: spec.pixelWidth,
                pixelHeight: spec.pixelHeight,
                priority: priority,
                handle: handle,
                epoch: backdrop,
                counters: counters
            ) { [weak self] key, image in
                self?.install(key, image: image)
            }
        }
        return keep
    }

    private func install(_ key: PageRasterizer.TileKey, image: CGImage) {
        guard key.backdrop == rasterizer.backdrops.epoch else { return }
        guard key.structure == document.structureGeneration else { return }
        guard key.page < document.pages.count else { return }
        if document.pages[key.page].revision != key.revision {
            // The page changed while this bitmap was in flight (undo, then a new stroke).
            // Ask again with the current revision instead of leaving the stale pixels.
            if !penDown {
                markFrameDirty()
                sync(.settled, refreshPreviews: false)
            }
            return
        }
        let pageView = scrollView.pageViews[key.page]
        let index = TileIndex(column: key.column, row: key.row)
        guard let record = pageView.tiles.records[index] else { return }
        guard PageRasterizer.TileKey.scaleKey(for: record.scale) == key.scaleKey else { return }
        // Painted before a whiteboard edge tile grew: the bitmap is the old, shorter size.
        if image.width != tilePixels(record.region.width, scale: record.scale)
            || image.height != tilePixels(record.region.height, scale: record.scale) {
            markFrameDirty()
            sync(.settled, refreshPreviews: false)
            return
        }
        pageView.tiles.setImage(image, scale: record.scale, at: index, backdrop: key.backdrop, revision: key.revision)
        tileEpoch += 1
        noteHoldTile(page: key.page, index: index)
        evictOverBudget()
        publishDebug()
    }

    private func noteHoldTile(page: Int, index: TileIndex) {
        if var hold = heldHold, hold.page == page {
            hold.tiles.remove(index)
            if hold.tiles.isEmpty {
                heldHold = nil
                wetView.clearHeld()
            } else {
                heldHold = hold
            }
        }
        if var hold = wetHold, hold.page == page {
            hold.tiles.remove(index)
            if hold.tiles.isEmpty {
                wetHold = nil
                if !penDown {
                    pipeline?.releaseOverlay(drawFinal: false)
                }
            } else {
                wetHold = hold
            }
        }
        if wetHold == nil && heldHold == nil {
            holdWork?.cancel()
        }
    }

    /// Scroll, zoom, or the 1 s timeout: the held ink is no longer over the page it was drawn on.
    func dropHeldInk() {
        let pages = [wetHold?.page, heldHold?.page].compactMap { $0 }
        wetHold = nil
        heldHold = nil
        holdWork?.cancel()
        wetView.clearHeld()
        if !penDown {
            pipeline?.releaseOverlay(drawFinal: false)
        } else {
            tilesStale = true
        }
        for page in Set(pages) {
            invalidatePageTiles(page)
        }
    }

    func armHoldTimeout() {
        holdWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.wetHold != nil || self.heldHold != nil else { return }
            self.dropHeldInk()
            if !self.penDown {
                self.sync(.settled, refreshPreviews: false)
            }
        }
        holdWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    /// The committed stroke is already in the tiles. Keep the old preview and refresh it
    /// a second after the last pen-up, instead of rendering the whole page on every lift.
    func schedulePreviewRefresh() {
        previewWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.refreshPreviewsNow()
        }
        previewWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func refreshPreviewsNow() {
        let mounted = scrollView.mountedPageIndexes()
        for pageView in scrollView.pageViews where mounted.contains(pageView.index) {
            _ = enqueuePreview(page: pageView.index, priority: RasterPriority.preview, attach: true)
        }
    }

    /// So the next scroll does not treat this page as changed and rebuild every tile layer.
    func noteCommittedRevision(_ page: Int) {
        guard var key = lastFrameKey, document.pages.indices.contains(page) else { return }
        guard page < key.revisions.count else { return }
        key.revisions[page] = document.pages[page].revision
        lastFrameKey = key
    }

    /// Viewport grown by one tile, in this page's coordinates. The extra tile crosses the
    /// page gap, so the next page is already sharp when it scrolls in.
    private func expandedLocalRect(_ pageView: PageView) -> CGRect {
        let scale = scrollView.tilePixelScale
        guard scale > 0 else { return .null }
        let pageFrame = pageView.frame
        let tileSide = CGFloat(TileGrid.pageSize(scale: scale))
        let expanded = scrollView.visibleContentRect()
            .insetBy(dx: -tileSide, dy: -tileSide)
            .intersection(pageFrame)
        guard !expanded.isNull, expanded.width > 0, expanded.height > 0 else { return .null }
        return expanded.offsetBy(dx: -pageFrame.minX, dy: -pageFrame.minY)
    }

    private func tileSpecs(for pageView: PageView) -> [TileLayerController.Spec] {
        let pageFrame = pageView.frame
        return TilePlanner.specs(
            pageWidth: pageView.page.width,
            pageHeight: pageView.page.height,
            visible: scrollView.visibleContentRect().offsetBy(dx: -pageFrame.minX, dy: -pageFrame.minY),
            scale: scrollView.tilePixelScale
        )
    }

    /// Edge tiles round up so the bitmap covers the fractional last pixel.
    func tilePixels(_ points: CGFloat, scale: Double) -> Int {
        TilePlanner.tilePixels(points, scale: scale)
    }

    private func evictOverBudget() {
        var total = scrollView.pageViews.reduce(0) { $0 + $1.tiles.bytes }
        guard total > PageRasterizer.tileBudgetBytes else { return }
        let anchorPage = scrollView.pageNearestCenter
        for pageView in scrollView.pageViews.sorted(by: { abs($0.index - anchorPage) > abs($1.index - anchorPage) }) {
            let pageFrame = pageView.frame
            let visible = scrollView.visibleContentRect().intersection(pageFrame)
            let local: CGRect
            if visible.isNull || visible.width <= 0 || visible.height <= 0 {
                local = .null
            } else {
                local = visible.offsetBy(dx: -pageFrame.minX, dy: -pageFrame.minY)
            }
            let anchor = CGPoint(x: local.midX, y: local.midY)
            for record in pageView.tiles.recordsToEvict(outside: local, anchor: anchor) {
                total -= record.bytes
                pageView.tiles.remove(record)
                if total <= PageRasterizer.tileBudgetBytes { return }
            }
        }
    }

    @objc private func memoryWarning() {
        guard view.window != nil else { return }
        applyMemoryWarning()
    }

    /// Drops tile, preview, backdrop, and image caches for pages that are not on screen.
    /// The debug button and `UIApplication.didReceiveMemoryWarningNotification` both call this.
    func applyMemoryWarning() {
        var onScreen = Set<Int>()
        for pageView in scrollView.pageViews where scrollView.pageIntersectsViewport(pageView.index) {
            onScreen.insert(pageView.index)
        }
        var dropped = 0
        for pageView in scrollView.pageViews where !onScreen.contains(pageView.index) {
            dropped += pageView.tiles.count
            pageView.releaseTiles()
            rasterizer.backdrops.release(page: pageView.index)
        }
        memoryTrimDroppedTiles = dropped
        memoryTrims += 1
        rasterizer.backdrops.setPinnedPages(onScreen)
        previews.drop(except: onScreen)
        var keepBoxes = Set<ObjectIdentifier>()
        var keepFiles = Set<String>()
        for index in onScreen where document.pages.indices.contains(index) {
            let page = document.pages[index]
            if case .pixmap(let filename, _) = page.background, let filename {
                keepFiles.insert(filename)
            }
            for layer in page.layers {
                for element in layer.elements {
                    if case .image(let box) = element {
                        keepBoxes.insert(ObjectIdentifier(box))
                    }
                }
            }
        }
        rasterizer.images.drop(keepingBoxes: keepBoxes, keepingFiles: keepFiles)
        rasterizer.cancelAll()
        lastFrameKey = nil
        sync(.settled)
    }

    private func placeChrome() {
        let width = view.bounds.width
        let top = view.safeAreaInsets.top
        let bottom = view.safeAreaInsets.bottom
        indicator.frame = CGRect(x: (width - 88) / 2, y: view.bounds.height - bottom - 48, width: 88, height: 32)
        // One page number (#70): the toolbar's page chip. The floating pill stands in only while
        // the toolbar is hidden; a whiteboard has neither.
        indicator.isHidden = document.isWhiteboard || !toolbar.isHidden
        toolbar.frame = CGRect(x: 0, y: top, width: width, height: EditorToolbar.barHeight)
        shareScrim.frame = view.bounds
        let splineSize = splineBar.sizeThatFits(view.bounds.size)
        let splineTop = top + (toolbar.isHidden ? 12 : EditorToolbar.barHeight + 12) + missingStripHeight
        splineBar.frame = CGRect(
            x: (width - splineSize.width) / 2,
            y: splineTop,
            width: splineSize.width,
            height: splineSize.height
        )
        let stripTop = top + (toolbar.isHidden ? 0 : EditorToolbar.barHeight)
        let stripHeight = missingStripHeight
        missingStrip.frame = CGRect(x: 0, y: stripTop, width: width, height: stripHeight)
        layoutMissingStrip()
        layoutFindBar(top: stripTop + stripHeight)
        placePdfCopyButton()
        let bannerSize = shareBanner.sizeThatFits(view.bounds.size)
        let bannerY = stripTop + stripHeight + (toolbar.isHidden ? 10 : 8)
        shareBanner.frame = CGRect(
            x: max(12, (width - bannerSize.width) / 2),
            y: bannerY,
            width: bannerSize.width,
            height: bannerSize.height
        )
        showToolbarButton.frame = CGRect(x: width - 60, y: top + 8, width: 44, height: 44)
        debug.view.frame = CGRect(x: 0, y: 0, width: 4, height: 4)
        // Clear the options card, which hangs below the bar over this row.
        let chromeY = top + (toolbar.isHidden ? 8 : EditorToolbar.barHeight + 180)
        newPdfButton.frame = CGRect(x: 12, y: chromeY, width: 132, height: 32)
        debugDrawButton.frame = CGRect(x: 152, y: chromeY, width: 64, height: 32)
        fingerButton.frame = CGRect(x: 224, y: chromeY, width: 118, height: 32)
        #if DEBUG
        runReplayButton.frame = CGRect(x: 350, y: chromeY, width: 88, height: 32)
        #endif
        forceRerenderButton.frame = CGRect(x: 446, y: chromeY, width: 108, height: 32)
        ghostButton.frame = CGRect(x: 560, y: chromeY, width: 72, height: 32)
        memoryButton.frame = CGRect(x: 640, y: chromeY, width: 88, height: 32)
        #if DEBUG || XW_TEST_HOOKS
        saveReadButton.frame = CGRect(x: 736, y: chromeY, width: 96, height: 32)
        #endif
        hud.label.frame = CGRect(x: 12, y: chromeY + 40, width: min(460, width - 24), height: 90)
        let rightChromeY = width < 980 ? chromeY + 40 : chromeY
        exportButton.frame = CGRect(x: width - 250, y: rightChromeY, width: 112, height: 32)
        printButton.frame = CGRect(x: width - 130, y: rightChromeY, width: 72, height: 32)
        shareButton.frame = CGRect(x: 12, y: view.bounds.height - bottom - 48, width: 88, height: 32)
        missingOverlay.frame = view.bounds
        openingOverlay.frame = view.bounds
        openingLabel.frame = CGRect(x: 24, y: view.bounds.midY - 24, width: width - 48, height: 48)
        keepModalOnTop()
    }

    /// Height the reminder strip takes from the canvas. Zero when it is hidden.
    private var missingStripHeight: CGFloat {
        missingStrip.isHidden ? 0 : MissingPdfStrip.height(forWidth: view.bounds.width)
    }

    /// Label on the left, `Choose PDF` and `Dismiss` on the right. With the toolbar hidden the
    /// right edge leaves room for the Show toolbar button.
    private func layoutMissingStrip() {
        let bounds = missingStrip.bounds
        guard !missingStrip.isHidden, bounds.height > 0 else { return }
        let trailing: CGFloat = toolbar.isHidden ? 68 : 12
        let narrow = bounds.width < MissingPdfStrip.narrowBelow
        let buttonY = narrow ? bounds.height - 40 : (bounds.height - 32) / 2
        var right = bounds.width - trailing
        if !dismissMissingButton.isHidden {
            dismissMissingButton.frame = CGRect(x: right - 88, y: buttonY, width: 88, height: 32)
            right -= 88 + 8
        }
        if !pickPdfButton.isHidden {
            pickPdfButton.frame = CGRect(x: right - 124, y: buttonY, width: 124, height: 32)
            right -= 124 + 12
        }
        let labelX: CGFloat = 16
        missingLabel.numberOfLines = narrow ? 3 : 2
        if narrow {
            // Text on top across the strip; with no button showing it has the whole height.
            let buttons = !dismissMissingButton.isHidden || !pickPdfButton.isHidden
            let height = buttons ? buttonY - 4 : bounds.height - 8
            missingLabel.frame = CGRect(x: labelX, y: 4, width: max(0, bounds.width - trailing - labelX), height: height)
        } else {
            missingLabel.frame = CGRect(x: labelX, y: 4, width: max(0, right - labelX), height: bounds.height - 8)
        }
    }

    /// What the debug state may read: it must not load a lazy page.
    private var loadedPages: [Page] { document.pages.filter(\.isLoaded) }

    private func strokeCounts() -> [Int] {
        if let cachedStrokeCounts { return cachedStrokeCounts }
        let strokes = document.pages.map { page in
            (page.isLoaded ? page.layers : []).reduce(0) { count, layer in
                count + layer.elements.reduce(0) { $0 + ($1.stroke == nil ? 0 : 1) }
            }
        }
        // Counted again while pages are still to be loaded.
        if document.pages.allSatisfy(\.isLoaded) { cachedStrokeCounts = strokes }
        return strokes
    }

    private func elementCount() -> Int {
        loadedPages.reduce(0) { pages, page in
            pages + page.layers.reduce(0) { $0 + $1.elements.count }
        }
    }

    private func textFacts() -> (count: Int, x: Double, y: Double, body: String, font: String, size: Double, color: String) {
        var count = 0
        var x = -1.0
        var y = -1.0
        var body = ""
        var font = ""
        var size = 0.0
        var color = ""
        for page in loadedPages {
            for layer in page.layers {
                for element in layer.elements {
                    guard case .text(let box) = element, box.kind == .text else { continue }
                    if count == 0 {
                        x = box.matrix.x
                        y = box.matrix.y
                        body = box.text
                        font = box.font
                        size = box.size
                        color = colorToHex(box.color)
                    }
                    count += 1
                }
            }
        }
        return (count, x, y, body, font, size, color)
    }

    /// TXT-05 (UI tests): the first text box's saved `wrap` (`-1` for none) and its widest line in points.
    private func firstTextWrapFacts() -> (wrap: Double, widest: Double) {
        for page in loadedPages {
            for layer in page.layers {
                for element in layer.elements {
                    guard case .text(let box) = element, box.kind == .text else { continue }
                    let widest = box.text.split(separator: "\n", omittingEmptySubsequences: false)
                        .map { measureTextLine(font: box.font, size: box.size, text: String($0)) }
                        .max() ?? 0
                    return (box.wrap ?? -1, widest)
                }
            }
        }
        return (-1, -1)
    }

    private func texFacts() -> (count: Int, text: String, left: Double, top: Double, rgb: [Int]) {
        var count = 0
        var text = ""
        var left = -1.0
        var top = -1.0
        var rgb: [Int] = []
        for page in loadedPages {
            for layer in page.layers {
                for element in layer.elements {
                    guard case .image(let box) = element, box.kind == .teximage else { continue }
                    if count == 0 {
                        text = box.latex ?? ""
                        left = box.legacy?.left ?? box.matrix?.x ?? -1
                        top = box.legacy?.top ?? box.matrix?.y ?? -1
                        rgb = dominantInkRGB(fromPng: box.payload.decodedData())
                    }
                    count += 1
                }
            }
        }
        return (count, text, left, top, rgb)
    }

    private func dominantInkRGB(fromPng data: Data?) -> [Int] {
        guard let data, let image = UIImage(data: data), let cg = image.cgImage else { return [] }
        let width = cg.width
        let height = cg.height
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return [] }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let ctx = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return [] }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        var rSum = 0, gSum = 0, bSum = 0, n = 0
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let a = Int(bytes[i + 3])
            guard a > 128 else { continue }
            let r = min(255, Int(bytes[i]) * 255 / a)
            let g = min(255, Int(bytes[i + 1]) * 255 / a)
            let b = min(255, Int(bytes[i + 2]) * 255 / a)
            if r < 245 || g < 245 || b < 245 {
                rSum += r
                gSum += g
                bSum += b
                n += 1
            }
        }
        guard n > 0 else { return [] }
        return [rSum / n, gSum / n, bSum / n]
    }

    private func debugResolvedColors() -> [String: String] {
        func hex(_ color: UIColor?) -> String {
            guard let color else { return "" }
            let resolved = color.resolvedColor(with: traitCollection)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
            return String(format: "#%02x%02x%02x", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
        }
        var out: [String: String] = [
            "bar": hex(BarChrome.bar),
            "ink": hex(BarChrome.ink),
            "muted": hex(BarChrome.muted),
            "chip": hex(BarChrome.chip),
            "pop": hex(BarChrome.pop),
            "line": hex(BarChrome.line),
            "accent": hex(BarChrome.accent),
            "onAccent": hex(BarChrome.onAccent),
            "desk": hex(view.backgroundColor),
            "globalAccent": hex(UIColor(named: "AccentColor")),
        ]
        #if DEBUG
        let lib = LibraryPalette.debugHexColors(dark: traitCollection.userInterfaceStyle == .dark)
        for (k, v) in lib { out[k] = v }
        #endif
        return out
    }

    private func debugCloudPreviewFacts() -> (version: Int, conflictCopies: Int) {
        guard PreviewLibrary.isOn else { return (-1, 0) }
        let id = session?.notebookId ?? ""
        let store = MainActor.assumeIsolated { CloudSession.shared.previewStore }
        return SyncEngine.shared.queue.sync {
            let version = id.isEmpty ? -1 : (store.notebooks[id]?.version ?? -1)
            let conflicts = store.notebooks.values.filter {
                $0.id != id && ($0.title.contains("(copy") || $0.title.localizedCaseInsensitiveContains("conflict"))
            }.count
            return (version, conflicts)
        }
    }

    private func imageCount() -> Int {
        loadedPages.reduce(0) { pages, page in
            pages + page.layers.reduce(0) { count, layer in
                count + layer.elements.reduce(0) { $0 + ($1.kind == "image" ? 1 : 0) }
            }
        }
    }

    private func firstStrokePoint() -> (x: Double, y: Double)? {
        for page in loadedPages {
            for layer in page.layers {
                for element in layer.elements {
                    if let stroke = element.stroke, let point = stroke.points.first {
                        return (point.x, point.y)
                    }
                }
            }
        }
        return nil
    }

    /// UI tests: painted whiteboard tiles that show ink (a stroke's box meets the tile).
    private func boardInkTiles() -> Int {
        guard document.isWhiteboard, let pageView = scrollView.pageViews.first else { return -1 }
        let boxes = pageView.page.layers.flatMap(\.elements).compactMap { element -> CGRect? in
            guard case .stroke(let stroke) = element, let b = strokeBox(stroke) else { return nil }
            return CGRect(x: b.minX, y: b.minY, width: b.maxX - b.minX, height: b.maxY - b.minY)
        }
        return pageView.tiles.records.values.filter { record in
            record.image != nil && boxes.contains { $0.intersects(record.region) }
        }.count
    }

    /// Page 1, once it is loaded.
    private var loadedFirstPage: Page? { document.pages.first.flatMap { $0.isLoaded ? $0 : nil } }

    /// UI tests: the size a whiteboard would be saved at now.
    private func boardSavedSize() -> (width: Double, height: Double)? {
        guard document.isWhiteboard, let page = document.pages.first else { return nil }
        return Whiteboard.savedSize(page, measure: measureTextBox)
    }

    /// A no-op in Release: the state JSON is not even compiled.
    func publishDebug() {
        #if DEBUG || XW_TEST_HOOKS
        guard debug.uiTest else { return }
        let values = counters.snapshot
        let tileCount = scrollView.pageViews.reduce(0) { $0 + $1.tiles.count }
        let scales = scrollView.pageViews.flatMap { $0.tiles.readyImageScales }
        let meter = wetView.meter
        let visible = visibleStrokeRect()
        let text = textFacts()
        let tex = texFacts()
        var payload: [String: Any] = [
            "strokes": strokeCounts(),
            "undoDepth": coordinator?.undoCount ?? 0,
            "redoDepth": coordinator?.redoCount ?? 0,
            "canUndo": coordinator?.canUndo ?? false,
            "canRedo": coordinator?.canRedo ?? false,
            "tool": editorTool.rawValue,
            "shapeFill": shapeTool?.fill ?? -1,
            "haptics": Haptics.report,
            "splineActive": shapeTool?.hasActiveSpline ?? false,
            "splineBarVisible": !splineBar.isHidden,
            "eraserMode": eraser?.mode.rawValue ?? EraserMode.stroke.rawValue,
            "eraserHighlighterOnly": eraser?.highlighterOnly ?? false,
            "selectKeepWidth": selection?.keepWidth ?? false,
            "spacePan": spacePanHeld,
            "eraserWidth": eraser?.width ?? 8.5,
            "penColor": colorToHex(penColor),
            "penWidth": penWidth,
            "penStyle": penStyle.rawValue,
            "highlighterColor": colorToHex(highlighterColor),
            "highlighterWidth": highlighterWidth,
            "highlighterStyle": highlighterStyle.rawValue,
            "strokeFacts": strokeFacts(),
            "shapeEdit": selection?.shapeEditFacts() ?? [:],
            "shapeHints": shapeHints(),
            "savedShapes": savedShapeFacts,
            "savedReads": savedShapeReads,
            "insetTop": Double(scrollView.contentInset.top),
            "editorModal": editorModal,
            "missingStripHeight": Double(missingStripHeight),
            "missingStripTop": Double(missingStrip.frame.minY),
            "toolbarBottom": Double(toolbar.isHidden ? view.safeAreaInsets.top : toolbar.frame.maxY),
            // The editor's top in window points (below the tab bar). The keys above are in the editor's own space.
            "editorWindowY": Double(view.window.map { view.convert(CGPoint.zero, to: $0).y } ?? 0),
            "squiggle": squiggleEnabled,
            "fingerDraws": fingerDraws,
            "penType": penType.rawValue,
            "stabilizer": stabilizerLevel.rawValue,
            "penSeen": penSeen,
            "zoom": Double(scrollView.zoomScale),
            "offsetX": Double(scrollView.contentOffset.x),
            "offsetY": Double(scrollView.contentOffset.y),
            "isWhiteboard": document.isWhiteboard,
            "pageWidth": document.pages.first?.width ?? 0,
            "pageHeight": document.pages.first?.height ?? 0,
            "tileBytes": scrollView.pageViews.reduce(0) { $0 + $1.tiles.bytes },
            "boardFileWidth": Double(loadedFirstPage?.node.value(forAttribute: "width") ?? "") ?? -1,
            "boardFileHeight": Double(loadedFirstPage?.node.value(forAttribute: "height") ?? "") ?? -1,
            "boardSavedWidth": boardSavedSize()?.width ?? -1,
            "boardSavedHeight": boardSavedSize()?.height ?? -1,
            "boardInkTiles": boardInkTiles(),
            "pageScreenX": scrollView.pageViews.first.map { Double($0.convert($0.bounds, to: nil).minX) } ?? 0,
            "pageScreenY": scrollView.pageViews.first.map { Double($0.convert($0.bounds, to: nil).minY) } ?? 0,
            "screenScale": Double(scrollView.screenScale),
            "tileScale": scrollView.tilePixelScale,
            "tileCount": tileCount,
            "tileLimit": tileLimit,
            "imageScaleMin": scales.min() ?? 0,
            "imageScaleMax": scales.max() ?? 0,
            "tilesReady": scales.count,
            "tileEpoch": tileEpoch,
            "lastCommitTiles": counters.lastCommitTiles,
            "fullRepaints": values.fullRepaints,
            "incrementalCommits": values.incrementalCommits,
            "wetFullRedraws": values.wetFullRedraws,
            "wetTailDraws": values.wetTailDraws,
            "tileRenders": values.tileRenders,
            "backdropRenders": values.backdropRenders,
            "imageDecodes": values.imageDecodes,
            "settled": scrollView.isSettled,
            "page": scrollView.pageNearestCenter + 1,
            "pageCount": document.pages.count,
            "visibleStrokes": visibleStrokeCounts(),
            "layerDump": layerDump(scrollView.pageNearestCenter),
            "pageBackgrounds": pageBackgrounds(),
            "pageMarks": pageMarks(),
            "writtenMarks": writtenMarks(),
            "previewRenders": previewRenders,
            "rulingPixels": LaunchArgs.current.contains("-xwSampleRuling") ? rulingPixelCount() : -1,
            "dirty": session?.dirty ?? false,
            "fileMatchesModel": session?.fileMatchesModel ?? false,
            "saveError": session?.lastError ?? "",
            "shareName": lastShareName,
            "shareEntries": lastShareEntries.joined(separator: "|"),
            "pageNotWhite": pageHasColor(),
            "pdfAttached": rasterizer.pdfDocument != nil,
            "generation": document.generation,
            "savedGeneration": session?.savedGeneration ?? -1,
            "notebookId": session?.notebookId ?? "",
            "notebookTitle": session?.title ?? "",
            "rasterIdle": rasterizer.isIdle,
            "pinchTrackerApplies": scrollView.pinchTrackerApplies,
            "lastStrokePage": lastStrokePage,
            "lastStrokeX": lastStrokeX,
            "lastStrokeY": lastStrokeY,
            "lastStrokeXML": lastStrokeXML.count > 4000 ? String(lastStrokeXML.prefix(180)) : lastStrokeXML,
            "lastStrokeMinWidth": lastStrokeMinWidth,
            "visibleMinX": visible.minX,
            "visibleMinY": visible.minY,
            "visibleMaxX": visible.maxX,
            "visibleMaxY": visible.maxY,
            "wetDrawCount": meter.count,
            "wetDrawMean": meter.mean,
            "wetDrawP50": meter.percentile(0.50),
            "wetDrawP95": meter.percentile(0.95),
            "wetDrawMax": meter.peak,
            "estimatesRemembered": values.estimatesRemembered,
            "estimatesReceived": values.estimatesReceived,
            "estimatesApplied": values.estimatesApplied,
            "wetTailReversals": values.wetTailReversals,
            "latencyHUD": hud.shown,
            "selectionPasses": selection?.passes ?? 0,
            "tileRendersDuringDrag": selection?.rendersDuringDrag ?? 0,
            "moveSamples": selection?.moveSamples ?? 0,
            "lassoMs": selection?.lassoMilliseconds ?? 0,
            "memoryTrims": memoryTrims,
            "memoryTrimDroppedTiles": memoryTrimDroppedTiles,
            "previewCount": previews.count,
            "backdropCount": rasterizer.backdrops.count,
            "imageCacheBytes": rasterizer.images.usedBytes,
            "offscreenTiles": offscreenTileCount(),
            "selected": selection?.selection?.indexes.count ?? 0,
            "elementCount": elementCount(),
            "imageCount": imageCount(),
            "textCount": text.count,
            "textX": text.x,
            "textY": text.y,
            "textBody": text.body,
            "textFont": text.font,
            "textSize": text.size,
            "textColor": text.color,
            "textEditor": textTool?.editorText ?? "",
            "textEditing": textTool?.isEditing ?? false,
            "textWrap": textTool?.editorWrap ?? -1,
            "textBoxWidth": textTool?.editorBox.width ?? -1,
            "textBoxHeight": textTool?.editorBox.height ?? -1,
            "textSavedWrap": firstTextWrapFacts().wrap,
            "textWidestLine": firstTextWrapFacts().widest,
            "texCount": tex.count,
            "texText": tex.text,
            "texLeft": tex.left,
            "texTop": tex.top,
            "texRGB": tex.rgb,
            "latexOpen": latex?.isOpen ?? false,
            "latexSource": latex?.dialogSource ?? "",
            "strokeX": firstStrokePoint()?.x ?? -1,
            "strokeY": firstStrokePoint()?.y ?? -1,
            "allowsIndirectPointer": strokeGesture.allowedTouchTypes.contains(NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)),
            "eraserPillVisible": !toolbar.pill.isHidden,
            "toolPopoverVisible": !toolbar.popover.isHidden,
            "morePopoverVisible": !toolbar.morePopover.isHidden,
            "toolbarFold": toolbar.foldLevel,
            "sharePopoverVisible": !toolbar.sharePopover.isHidden,
            "presetsInlineVisible": !toolbar.presets.isHidden && toolbar.presets.superview === toolbar,
            "interfaceStyle": traitCollection.userInterfaceStyle == .dark ? "dark" : "light",
            "uiColors": debugResolvedColors(),
            "cloudPreviewVersion": debugCloudPreviewFacts().version,
            "cloudPreviewConflicts": debugCloudPreviewFacts().conflictCopies,
            "cloudStale": MainActor.assumeIsolated { CloudSession.shared.staleNotice?.version ?? -1 },
            "cloudReloads": MainActor.assumeIsolated { CloudSession.shared.reloadsInPlace },
            "imageX": images?.lastImageX ?? -1,
            "imageY": images?.lastImageY ?? -1,
            "viewX": images?.lastViewX ?? -1,
            "viewY": images?.lastViewY ?? -1,
            "imagePixelW": images?.lastPixelW ?? 0,
            "imagePixelH": images?.lastPixelH ?? 0,
            "imageBytes": images?.lastByteCount ?? 0,
            "selectGate": selection?.selectGate ?? "",
            "layerPage": layerPanel.isHidden ? -1 : layerPanel.pageIndex + 1,
            "laserActive": laserController?.isActive ?? false,
            "laserAnimating": laserController?.isAnimating ?? false,
            "laserTrails": laserController?.trailCount ?? 0,
            "laserPoints": laserController?.totalPoints ?? 0,
            "laserFrames": laserController?.framesPainted ?? 0,
            "laserLastFadeMs": laserController?.lastFadeMs ?? -1,
            "laserAlpha": laserController?.alpha ?? 0,
            "laserPhase": laserController?.phase ?? "idle",
            "laserSessions": laserController?.sessionCount ?? 0,
            "laserContinueAlpha": laserController?.lastContinueAlpha ?? -1,
            "laserGraceMs": laserController?.lastGraceMs ?? -1,
            "laserFadeFrames": laserController?.fadeFrames ?? 0,
            "laserFrameTrails": laserController?.lastFrameTrails ?? 0,
            "laserFrameAlpha": laserController?.lastFrameAlpha ?? -1,
            "tabCount": AppModel.shared.tabs.count,
            "activeTabId": AppModel.shared.activeTabId ?? "",
            "tabIds": AppModel.shared.tabs.map(\.id),
            "loadedTabCount": AppModel.shared.loadedTabCount,
            "residentTabCount": AppModel.shared.residentTabCount,
            "liveCanvases": CanvasViewController.liveCount,
            "loadedTabIds": AppModel.shared.loadedTabIds,
            "evictedTabIds": AppModel.shared.tabs.filter { !$0.loaded }.map(\.id),
        ]
        payload.merge(rulerFacts()) { _, ruler in ruler }
        if document.pages.count <= 5 && document.pages.allSatisfy(\.isLoaded) && elementCount() < 100 {
            payload["documentXMLHash"] = PixelHash.hex(document.saver.xml(document))
        }
        #if DEBUG
        payload["replayDone"] = replayDone
        payload["replayScript"] = replayScript ?? ""
        payload["replayStep"] = replayStep
        payload["inkBits"] = inkProbeBits()
        payload["scriptZoom"] = scriptZoom
        if let replayError {
            payload["replayError"] = replayError
        }
        #endif
        if publishHashes {
            payload["tileHashes"] = tileHashes()
        }
        payload.merge(findDebugFacts) { _, new in new }
        payload.merge(pdfTextDebugFacts) { _, new in new }
        payload.merge(tapeDebugFacts) { _, new in new }
        payload["pdfPageCount"] = rasterizer.pdfDocument?.pageCount ?? 0
        payload["appendMessage"] = lastAppendMessage
        payload["pdfPageIndexes"] = document.pages.map { page -> Int in
            if case .pdf(let index, _, _) = page.background { return index }
            return -1
        }
        payload["bookmarks"] = bookmarks.indexes(in: document.pages)
        payload["bookmarkLabels"] = bookmarks.indexes(in: document.pages).map { bookmarks.label(document.pages[$0]) ?? "" }
        payload["sidebarTab"] = pageSidebar.isHidden ? "" : pageSidebar.tab.rawValue
        payload["outlineRows"] = pageSidebar.outlinePanel.rows.map(\.title)
        payload["outlineCurrent"] = pageSidebar.outlinePanel.currentTitle
        payload["ribbons"] = ribbons.targets.keys.sorted()
        payload["bookmarkToast"] = bookmarkToast.text
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else { return }
        debug.publish(json)
        #endif
    }

    /// The visible part of the page that received the last stroke, in that page's points.
    private func visibleStrokeRect() -> (minX: Double, minY: Double, maxX: Double, maxY: Double) {
        guard lastStrokePage >= 0, scrollView.pageViews.indices.contains(lastStrokePage) else {
            return (0, 0, 0, 0)
        }
        let frame = scrollView.pageViews[lastStrokePage].frame
        let visible = scrollView.visibleContentRect().intersection(frame)
        guard !visible.isNull, visible.width > 0, visible.height > 0 else {
            return (0, 0, 0, 0)
        }
        return (
            Double(visible.minX - frame.minX),
            Double(visible.minY - frame.minY),
            Double(visible.maxX - frame.minX),
            Double(visible.maxY - frame.minY)
        )
    }

    private func configureChrome() {
        style(newPdfButton, title: "New from PDF", identifier: "new-from-pdf", action: #selector(newFromPdf))
        style(pickPdfButton, title: "Choose PDF", identifier: "pick-pdf", action: #selector(pickPdf))
        style(dismissMissingButton, title: "Dismiss", identifier: "dismiss-missing-pdf", action: #selector(dismissMissingBanner))
        style(exportButton, title: "Export PDF", identifier: "export-pdf", action: #selector(exportPDF))
        style(printButton, title: "Print", identifier: "print-pdf", action: #selector(printPDF))
        style(shareButton, title: "Share", identifier: "share-xopp", action: #selector(shareNotebook))
        style(debugDrawButton, title: "Draw", identifier: "debug-draw", action: #selector(debugDraw))
        debugDrawButton.isHidden = !debug.uiTest
        #if DEBUG || XW_TEST_HOOKS
        style(saveReadButton, title: "Save+read", identifier: "debug-save-read", action: #selector(debugSaveRead))
        saveReadButton.isHidden = !debug.uiTest || LaunchArgs.current.contains("-xwHideDebugChrome")
        view.addSubview(saveReadButton)
        #endif
        missingLabel.accessibilityIdentifier = "missing-pdf"
        missingLabel.font = .systemFont(ofSize: 13)
        missingLabel.textColor = .label
        missingLabel.numberOfLines = 2
        missingLabel.adjustsFontSizeToFitWidth = true
        missingLabel.minimumScaleFactor = 0.85
        missingLabel.isHidden = true
        missingStrip.isHidden = true
        pickPdfButton.isHidden = true
        dismissMissingButton.isHidden = true
        missingOverlay.onChoosePdf = { [weak self] in self?.pickPdf() }
        missingOverlay.onContinueBlank = { [weak self] in self?.continueOnBlankPages() }
        missingOverlay.onChooseAnother = { [weak self] in self?.chooseAnotherPdfAfterMismatch() }
        missingOverlay.onUseAnyway = { [weak self] in self?.useMismatchedPdfAnyway() }
        missingOverlay.onDropPdf = { [weak self] url in self?.attachPDF(url) }
        openingOverlay.isHidden = true
        openingOverlay.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.92)
        openingOverlay.isUserInteractionEnabled = true
        openingLabel.accessibilityIdentifier = "opening-progress"
        openingLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        openingLabel.textAlignment = .center
        openingLabel.numberOfLines = 2
        openingLabel.textColor = .label
        openingOverlay.addSubview(openingLabel)
        view.addSubview(newPdfButton)
        #if DEBUG || XW_TEST_HOOKS
        view.addSubview(debugDrawButton)
        #endif
        view.addSubview(exportButton)
        view.addSubview(printButton)
        view.addSubview(shareButton)
        missingStrip.addSubview(missingLabel)
        missingStrip.addSubview(pickPdfButton)
        missingStrip.addSubview(dismissMissingButton)
        view.addSubview(missingStrip)
        view.addSubview(missingOverlay)
        missingOverlay.onVisibilityChanged = { [weak self] visible in
            self?.setEditorModal(visible)
        }
        view.addSubview(openingOverlay)
        style(fingerButton, title: "Finger draws", identifier: "finger-draws", action: #selector(toggleFingerDraws))
        #if DEBUG
        style(runReplayButton, title: "Replay", identifier: "run-replay", action: #selector(runReplay))
        #endif
        style(forceRerenderButton, title: "Rerender", identifier: "force-rerender", action: #selector(forceRerender))
        style(ghostButton, title: "Ghost", identifier: "ghost-check", action: #selector(runGhostCheck))
        style(memoryButton, title: "Memory", identifier: "debug-memory-warning", action: #selector(debugMemoryWarning))
        memoryButton.isHidden = !debug.uiTest
        let hideDebugChrome = LaunchArgs.current.contains("-xwHideDebugChrome")
        fingerButton.isHidden = hideDebugChrome || !debug.uiTest
        #if DEBUG
        runReplayButton.isHidden = true
        #endif
        forceRerenderButton.isHidden = hideDebugChrome || !debug.uiTest
        ghostButton.isHidden = hideDebugChrome || !debug.uiTest
        memoryButton.isHidden = hideDebugChrome || !debug.uiTest
        // The old floating New from PDF / Export PDF / Print / Share buttons are test-only seams now:
        // those actions live in the toolbar File menu and Share popover. Users never see them.
        let legacyChrome = debug.uiTest && !hideDebugChrome
        newPdfButton.isHidden = !legacyChrome
        exportButton.isHidden = !legacyChrome
        printButton.isHidden = !legacyChrome
        shareButton.isHidden = !legacyChrome
        if hideDebugChrome {
            debugDrawButton.isHidden = true
        }
        #if DEBUG || XW_TEST_HOOKS
        view.addSubview(fingerButton)
        #endif
        #if DEBUG
        view.addSubview(runReplayButton)
        #endif
        #if DEBUG || XW_TEST_HOOKS
        view.addSubview(forceRerenderButton)
        view.addSubview(ghostButton)
        view.addSubview(memoryButton)
        #endif
        shareScrim.backgroundColor = .clear
        shareScrim.isHidden = true
        shareScrim.addTarget(self, action: #selector(dismissShareMenu), for: .touchUpInside)
        view.addSubview(shareScrim)
        view.addSubview(shareBanner)
        view.addSubview(splineBar)
        view.addSubview(toolbar)
        showToolbarButton.setImage(ToolbarIcon.show, for: .normal)
        showToolbarButton.tintColor = BarChrome.ink
        showToolbarButton.backgroundColor = BarChrome.bar
        showToolbarButton.layer.cornerRadius = 10
        showToolbarButton.accessibilityLabel = "Show toolbar"
        showToolbarButton.accessibilityIdentifier = "show-toolbar"
        showToolbarButton.addTarget(self, action: #selector(showToolbar), for: .touchUpInside)
        view.addSubview(showToolbarButton)
        setupInk()
        wireToolbarActions()
        applyWhiteboardChrome()
        applyToolbarHidden()
        startFindIndex()
    }

    /// Whiteboard: no page number, page jump, page sidebar or page commands; the desk is the
    /// paper's colour, so growing the board never shows an edge (web #30).
    func applyWhiteboardChrome() {
        let on = document.isWhiteboard
        // Before the toolbar rebuilds its File menu: no Pages section on a whiteboard.
        FileMenu.isWhiteboard = { [weak self] in self?.document.isWhiteboard == true }
        indicator.isHidden = on || !toolbar.isHidden
        toolbar.setWhiteboard(on)
        view.backgroundColor = on ? .white : BarChrome.desk
        if on {
            pageSidebar.isHidden = true
        }
    }

    private func wireToolbarActions() {
        toolbar.onFind = { [weak self] in self?.openFind() }
        toolbar.onExport = { [weak self] in self?.runPdfExport(fromFileMenu: true, source: self?.toolbar.shareAnchor) }
        toolbar.onShare = { [weak self] in self?.runXournalExport(dated: false, source: self?.toolbar.shareAnchor) }
        toolbar.onPrint = { [weak self] in self?.printPDF() }
        toolbar.onShareAction = { [weak self] action in self?.runShareAction(action) }
        toolbar.hasPdfProvider = { [weak self] in
            guard let self else { return false }
            return XournalExport.hasPdfBackground(self.document)
        }
        toolbar.onShareMenuChanged = { [weak self] open in
            guard let self else { return }
            self.shareScrim.isHidden = !open
            if open {
                self.view.bringSubviewToFront(self.shareScrim)
                self.view.bringSubviewToFront(self.toolbar)
            }
        }
        toolbar.onLibrary = { AppModel.shared.closeEditor() }
        toolbar.onHide = { [weak self] in self?.hideToolbar() }
        toolbar.onPage = { [weak self] index in
            self?.scrollView.revealPage(index)
            self?.sync(.settled)
        }
        toolbar.onZoomOut = { [weak self] in self?.zoom(by: 1 / 1.2) }
        toolbar.onZoomIn = { [weak self] in self?.zoom(by: 1.2) }
        toolbar.onFit = { [weak self] in self?.fitFromToolbar() }
        toolbar.onFitContent = { [weak self] in self?.fitWhiteboardToContent() }
        toolbar.onEndEditing = { [weak self] in self?.becomeFirstResponder() }
    }

    func zoom(by factor: Double) {
        scrollView.nudgeZoom(factor)
        sync(.settled)
    }

    func fitWidth() {
        scrollView.fitWidth()
        sync(.settled)
    }

    func fitFromToolbar() {
        if document.isWhiteboard {
            fitWhiteboardToContent()
        } else {
            fitWidth()
        }
    }

    func fitWhiteboardToContent() {
        guard document.isWhiteboard, let page = document.pages.first else {
            fitWidth()
            return
        }
        scrollView.fitBoard(page)
        markFrameDirty()
        sync(.settled)
        publishDebug()
    }

    private func applyToolbarHidden() {
        let args = LaunchArgs.current
        let keep = args.contains("-xwKeepPrefs")
        // A UI-test launch that does not ask to keep prefs must not inherit Hide toolbar
        // from an earlier test in this simulator.
        if args.contains("-xwUITest"), !keep {
            UserDefaults.standard.set("0", forKey: prefToolbarHidden)
        }
        let uiTest = args.contains("-xwUITest")
        let hidden = (!uiTest || keep) && UserDefaults.standard.string(forKey: prefToolbarHidden) == "1"
        toolbar.isHidden = hidden
        showToolbarButton.isHidden = !hidden
    }

    /// Returns true when the inset changed (toolbar shown/hidden, reminder strip in/out).
    @discardableResult
    private func applyToolbarInset() -> Bool {
        let base = view.safeAreaInsets.top + (toolbar.isHidden ? 0 : EditorToolbar.barHeight) + missingStripHeight
        let room = findScrollRoom
        let top = base + room
        guard abs(scrollView.contentInset.top - top) > 0.5 else { return false }
        let previousBase = scrollView.contentInset.top - appliedFindRoom
        scrollView.contentInset.top = top
        scrollView.verticalScrollIndicatorInsets.top = base
        // The toolbar and strip move the page with them. Find's room only adds scroll range above
        // it, so opening Find moves nothing.
        scrollView.contentOffset.y -= base - previousBase
        appliedFindRoom = room
        if scrollView.contentOffset.y < -top {
            scrollView.contentOffset.y = -top
        }
        return true
    }

    @objc private func hideToolbar() {
        toolbar.closePresetEditors()
        UserDefaults.standard.set("1", forKey: prefToolbarHidden)
        toolbar.isHidden = true
        showToolbarButton.isHidden = false
        view.setNeedsLayout()
    }

    @objc private func showToolbar() {
        UserDefaults.standard.set("0", forKey: prefToolbarHidden)
        toolbar.isHidden = false
        showToolbarButton.isHidden = true
        view.setNeedsLayout()
    }

    override var canBecomeFirstResponder: Bool { true }



    // MARK: ZOM-06 Space + drag pans

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.key?.keyCode == .keyboardSpacebar }), !editorModal,
           !EditorKeyCommands.typing(view) {
            setSpacePan(true)
            return
        }
        super.pressesBegan(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.key?.keyCode == .keyboardSpacebar }), spacePanHeld {
            setSpacePan(false)
            return
        }
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if spacePanHeld { setSpacePan(false) }
        super.pressesCancelled(presses, with: event)
    }

    /// Ink and select ignore new contacts and the scroll view's pan takes any touch type, so a
    /// one-finger, Pencil or mouse drag moves the page. Releasing Space puts the tool back.
    func setSpacePan(_ on: Bool) {
        guard on != spacePanHeld, !penDown || !on else { return }
        spacePanHeld = on
        var types = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        if on {
            types.append(NSNumber(value: UITouch.TouchType.pencil.rawValue))
            types.append(NSNumber(value: UITouch.TouchType.indirectPointer.rawValue))
        }
        scrollView.panGestureRecognizer.allowedTouchTypes = types
        publishDebug()
    }

    override var keyCommands: [UIKeyCommand]? {
        if editorModal { return [] }
        if EditorKeyCommands.typing(view) {
            let find = findBar.field.isFirstResponder ? EditorKeyCommands.findCommands() : []
            #if DEBUG
            return [EditorKeyCommands.escapeCommand()] + find + EditorKeyCommands.debugSystemKeyCommands()
            #else
            return [EditorKeyCommands.escapeCommand()] + find
            #endif
        }
        return EditorKeyCommands.commands()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
        AppModel.shared.onAttachDroppedPdf = { [weak self] url in
            self?.attachPDF(url)
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        AppModel.shared.onAttachDroppedPdf = nil
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        laserController?.clear()
    }

    private func style(_ button: UIButton, title: String, identifier: String, action: Selector) {
        button.setTitle(title, for: .normal)
        button.accessibilityIdentifier = identifier
        button.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        button.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.94)
        button.layer.cornerRadius = 8
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    private func showOpening(_ text: String) {
        openingLabel.text = text
        openingOverlay.isHidden = false
        view.bringSubviewToFront(openingOverlay)
    }

    private func hideOpening() {
        openingOverlay.isHidden = true
    }

    func showOpeningOverlay(_ text: String) { showOpening(text) }
    func hideOpeningOverlay() { hideOpening() }

    private func updateMissingBanner() {
        updateMissingBannerContents()
        let stripVisible = !missingLabel.isHidden
        if missingStrip.isHidden == stripVisible {
            missingStrip.isHidden = !stripVisible
            view.setNeedsLayout()
        }
    }

    private func updateMissingBannerContents() {
        if pendingWrongPages {
            // The page-count dialog is showing; keep it up whatever banner is set.
            missingLabel.isHidden = true
            pickPdfButton.isHidden = true
            dismissMissingButton.isHidden = true
            return
        }
        if let bannerText {
            let notice = KallioLibrary.isNotice(bannerText)
            missingOverlay.hide()
            missingLabel.text = bannerText
            missingLabel.isHidden = false
            pickPdfButton.isHidden = notice
            dismissMissingButton.isHidden = !notice
            return
        }
        guard let missingPdfName else {
            missingOverlay.hide()
            missingLabel.isHidden = true
            pickPdfButton.isHidden = true
            dismissMissingButton.isHidden = true
            return
        }
        if !missingDialogDeferred {
            missingOverlay.show(.missing(name: missingPdfName, error: missingDialogError))
            view.bringSubviewToFront(missingOverlay)
            missingLabel.isHidden = true
            pickPdfButton.isHidden = true
            dismissMissingButton.isHidden = true
        } else if !missingBannerDismissed {
            missingOverlay.hide()
            missingLabel.text = "\(missingPdfName) is missing, so these pages are blank."
            missingLabel.isHidden = false
            pickPdfButton.isHidden = false
            dismissMissingButton.isHidden = false
        } else {
            missingOverlay.hide()
            missingLabel.isHidden = true
            pickPdfButton.isHidden = true
            dismissMissingButton.isHidden = true
        }
    }

    /// The missing-PDF dialog is modal for the editor: only its own buttons and drops respond.
    /// Recognizers on the root view would still see touches that land on the dialog, so they are
    /// switched off and restored as they were.
    private func setEditorModal(_ on: Bool) {
        guard on != editorModal else {
            if on { keepModalOnTop() }
            return
        }
        editorModal = on
        if on {
            toolbar.closeShareMenu()
            toolbar.closePresetEditors()
            view.endEditing(true)
            modalSavedRecognizers = [:]
            for recognizer in view.gestureRecognizers ?? [] {
                modalSavedRecognizers[ObjectIdentifier(recognizer)] = recognizer.isEnabled
                recognizer.isEnabled = false
            }
        } else {
            for recognizer in view.gestureRecognizers ?? [] {
                if let was = modalSavedRecognizers[ObjectIdentifier(recognizer)] {
                    recognizer.isEnabled = was
                }
            }
            modalSavedRecognizers = [:]
        }
        for interaction in view.interactions {
            (interaction as? UIPencilInteraction)?.isEnabled = !on
        }
        toolbar.isUserInteractionEnabled = !on
        scrollView.isUserInteractionEnabled = !on
        showToolbarButton.isUserInteractionEnabled = !on
        missingStrip.isUserInteractionEnabled = !on
        toolbar.accessibilityElementsHidden = on
        if on { keepModalOnTop() }
        publishDebug()
    }

    /// The dialog sits above the toolbar and every other piece of editor chrome. Only the
    /// opening card ("Opening the PDF…") may cover it.
    private func keepModalOnTop() {
        guard !missingOverlay.isHidden, let index = view.subviews.firstIndex(of: missingOverlay) else { return }
        let covering = view.subviews[(index + 1)...].contains { item in
            !item.isHidden && item !== openingOverlay && item !== debug.view
        }
        guard covering else { return }
        view.bringSubviewToFront(missingOverlay)
        if !openingOverlay.isHidden {
            view.bringSubviewToFront(openingOverlay)
        }
    }

    private func continueOnBlankPages() {
        missingDialogDeferred = true
        missingDialogError = nil
        pendingWrongPages = false
        updateMissingBanner()
    }

    @objc private func dismissMissingBanner() {
        if let bannerText, KallioLibrary.isNotice(bannerText) {
            self.bannerText = nil
        } else {
            missingBannerDismissed = true
        }
        updateMissingBanner()
    }

    private func chooseAnotherPdfAfterMismatch() {
        pendingWrongPages = false
        if let id = session?.notebookId {
            LocalStore.discardStagedPDF(id)
        }
        updateMissingBanner()
        pickPdf()
    }

    private func useMismatchedPdfAnyway() {
        guard let id = session?.notebookId, pendingWrongPages else { return }
        pendingWrongPages = false
        missingOverlay.hide()
        showOpening("Opening the PDF…")
        commitStagedPdfAndAttach(id: id)
    }

    private func install(_ document: XoppDocument, pdf: PdfDocumentHandle?, missing: String?, banner: String? = nil) {
        self.document = document
        missingPdfName = missing
        bannerText = banner
        missingBannerDismissed = false
        missingDialogDeferred = false
        missingDialogError = nil
        pendingWrongPages = false
        rasterizer.pdfDocument = pdf
        rasterizer.images.removeAll()
        rasterizer.assets = PdfAssetBag()
        rasterizer.backdrops.removeAll()
        rasterizer.cancelAll()
        previews.drop(except: [])
        scrollView.load(document)
        penDown = false
        anchor = nil
        wetHold = nil
        heldHold = nil
        tilesStale = false
        wetView.clearHeld()
        pipeline?.cancel()
        laserController?.clear()
        ClipboardService.shared.clear()
        selection?.clear()
        session?.missingPdf = missing
        coordinator?.reset(document: document)
        loadBookmarks()
        fittedWidth = -1
        fittedHeight = -1
        fittedScale = 0
        lastFrameKey = nil
        cachedStrokeCounts = nil
        indicator.text = "1 / \(document.pages.count)"
        applyWhiteboardChrome()
        updateMissingBanner()
        startFindIndex()
        hideOpening()
        view.setNeedsLayout()
        publishDebug()
    }

    private func startAutosaveIfNeeded() {
        guard let session, autosaveSession !== session else { return }
        autosaveSession = session
        session.onChange = { [weak self] in
            self?.updateSaveBanner()
            self?.publishDebug()
        }
        session.startAutosave { [weak self] in
            self?.penDown ?? false
        }
    }

    /// The legacy canvas (UI tests that open straight onto a page) saves into the library
    /// the first time something asks for a file.
    private func ensureSession() async {
        if session != nil { return }
        let id = LocalLayout.newNotebookId()
        let store = LocalStore.directory.pinned()
        // Small (a single canvas), so it is written here. If it fails, the first save writes `.xopp`.
        let notebook = try? KallioLibrary.create(
            id: id,
            in: store,
            document: document,
            title: "Notebook",
            bookmarks: bookmarks.labelsByPageId(pages: document.pages)
        )
        let created = DocumentSession(
            notebookId: id,
            document: document,
            history: coordinator?.history ?? History(),
            title: "Notebook",
            missingPdf: missingPdfName,
            saved: notebook != nil,
            store: store,
            notebook: notebook
        )
        if notebook != nil { created.refreshListing() }
        session = created
        loadBookmarks()
        AppModel.shared.adopt(created)
        LocalStore.rememberOpen(created.notebookId)
        startAutosaveIfNeeded()
        _ = await created.saveAndWait()
    }

    @objc private func newFromPdf() {
        if session != nil, case .editor = AppModel.shared.route {
            AppModel.shared.newFromPDF()
            return
        }
        #if DEBUG || XW_TEST_HOOKS
        if debug.uiTest, let url = Bundle.main.url(forResource: "three-pages", withExtension: "pdf") {
            openCopiedPDF(from: url, displayName: url.lastPathComponent)
            return
        }
        #endif
        pickingForExisting = false
        presentPdfPicker()
    }

    @objc private func pickPdf() {
        missingDialogError = nil
        #if DEBUG || XW_TEST_HOOKS
        if debug.uiTest, let url = Bundle.main.url(forResource: "three-pages", withExtension: "pdf") {
            attachPDF(url)
            return
        }
        #endif
        pickingForExisting = true
        presentPdfPicker()
    }

    private func presentPdfPicker() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        present(picker, animated: true)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        pickingForExisting = false
        pickingForAppend = false
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        if pickingForAppend {
            pickingForAppend = false
            appendPdf(from: url)
            return
        }
        if pickingForExisting {
            pickingForExisting = false
            attachPDF(url)
        } else {
            openCopiedPDF(from: url, displayName: url.lastPathComponent)
        }
    }

    private func openCopiedPDF(from url: URL, displayName: String) {
        showOpening("Opening the PDF…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let opened = try LocalStore.createFromPDF(source: url, displayName: displayName) { index, count in
                    DispatchQueue.main.async { [weak self] in
                        self?.showOpening("Preparing page \(index) of \(count)…")
                    }
                }
                DispatchQueue.main.async {
                    self?.installOpenedPDF(opened)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.hideOpening()
                    self?.presentPDFError(error)
                }
            }
        }
    }

    private func installOpenedPDF(_ opened: LocalStore.OpenedPDF) {
        Task { @MainActor in
            if let session {
                _ = await session.saveAndWait()
            }
            let created = DocumentSession(
                notebookId: opened.id,
                document: opened.document,
                history: self.coordinator?.history ?? History(),
                title: opened.title,
                saved: true,
                notebook: opened.notebook
            )
            self.session = created
            AppModel.shared.adopt(created)
            self.install(opened.document, pdf: opened.handle, missing: nil, banner: nil)
            self.startAutosaveIfNeeded()
        }
    }

    private func attachPDF(_ url: URL) {
        showOpening("Opening the PDF…")
        Task { @MainActor in
            await self.ensureSession()
            self.attachPDFNow(url)
        }
    }

    private func attachPDFNow(_ url: URL) {
        guard let id = session?.notebookId else {
            hideOpening()
            return
        }
        let expected = PdfLookup.expectedPdfPageCount(document)
        let chosenName = url.lastPathComponent
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let staged = try LocalStore.stagePDF(url, notebook: id)
                LocalStore.deleteImportedCopy(url)
                if expected > 0 && staged.pageCount != expected {
                    DispatchQueue.main.async {
                        guard let self else { return }
                        self.hideOpening()
                        self.pendingWrongPages = true
                        self.missingDialogError = nil
                        self.missingOverlay.show(.wrongPages(expected: expected, actual: staged.pageCount))
                        self.view.bringSubviewToFront(self.missingOverlay)
                        self.updateMissingBanner()
                    }
                    return
                }
                self?.commitStagedPdfAndAttach(id: id)
            } catch {
                LocalStore.discardStagedPDF(id)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.hideOpening()
                    if let name = self.missingPdfName {
                        self.missingDialogDeferred = false
                        self.pendingWrongPages = false
                        self.missingDialogError = "Could not open “\(chosenName)”. Choose another PDF."
                        self.missingOverlay.show(.missing(name: name, error: self.missingDialogError))
                        self.view.bringSubviewToFront(self.missingOverlay)
                    } else {
                        self.presentPDFError(error)
                    }
                }
            }
        }
    }

    private func commitStagedPdfAndAttach(id: String) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let stored = try LocalStore.commitStagedPDF(id)
                if let hash = try? PdfHash.sha256Hex(url: stored) {
                    LocalStore.recordPdfHash(hash, for: id)
                }
                let handle = try PdfDocumentHandle(url: stored) { index, count in
                    DispatchQueue.main.async { [weak self] in
                        self?.showOpening("Preparing page \(index) of \(count)…")
                    }
                }
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.rasterizer.pdfDocument = handle
                    self.refreshFindScan()
                    self.missingPdfName = nil
                    self.bannerText = nil
                    self.missingDialogError = nil
                    self.pendingWrongPages = false
                    self.missingDialogDeferred = false
                    self.missingBannerDismissed = false
                    self.session?.missingPdf = nil
                    self.session?.refreshListing()
                    self.session?.pdfChanged()
                    self.rasterizer.backdrops.removeAll()
                    self.rasterizer.cancelAll()
                    self.previews.drop(except: [])
                    for pageView in self.scrollView.pageViews {
                        pageView.releaseTiles()
                        pageView.setPreview(nil)
                    }
                    self.updateMissingBanner()
                    self.hideOpening()
                    self.sync(.settled)
                    self.publishDebug()
                }
            } catch {
                LocalStore.discardStagedPDF(id)
                DispatchQueue.main.async {
                    self?.hideOpening()
                    self?.updateMissingBanner()
                    self?.presentPDFError(error)
                }
            }
        }
    }

    private func presentPDFError(_ error: Error) {
        let message: String
        if let pdf = error as? PdfOpenError, pdf == .locked {
            message = "This PDF is password protected."
        } else if let notebook = error as? LocalStoreError, notebook == .locked {
            message = "This PDF is password protected."
        } else {
            message = "That PDF could not be opened."
        }
        let alert = UIAlertController(title: "Couldn’t open the PDF", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    @objc private func dismissShareMenu() {
        toolbar.closeShareMenu()
    }

    private func currentNotebookTitle() -> String {
        if let title = session?.title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return title
        }
        return "Notebook"
    }

    private func setShareBusy(_ busy: Bool) {
        shareBusy = busy
        toolbar.setShareBusy(busy)
    }

    private func showShareProgress(_ text: String) {
        shareBanner.showProgress(text)
        view.bringSubviewToFront(shareBanner)
        view.bringSubviewToFront(toolbar)
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    private func showShareError(_ text: String) {
        shareBanner.showError(text)
        view.bringSubviewToFront(shareBanner)
        view.bringSubviewToFront(toolbar)
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    private func runShareAction(_ action: ShareAction) {
        switch action {
        case .pdf:
            runPdfExport(fromFileMenu: false, source: toolbar.shareAnchor)
        case .print:
            printPDF()
        case .copy:
            runKallioCopy(source: toolbar.shareAnchor)
        case .xournal:
            runXournalExport(dated: false, source: toolbar.shareAnchor)
        }
    }

    @objc private func exportPDF() {
        runPdfExport(fromFileMenu: true, source: exportButton.isHidden ? toolbar.shareAnchor : exportButton)
    }

    private func runPdfExport(fromFileMenu: Bool, source: UIView?) {
        guard !shareBusy else { return }
        setShareBusy(true)
        showShareProgress("Making your PDF…")
        let document = self.document
        // The export reads the pages off the main thread; a lazy page may only load on it.
        document.pages.forEach { $0.load() }
        let pdf = rasterizer.pdfDocument
        let cache = rasterizer.images
        let assets = rasterizer.assets
        let baseName = ExportNames.exportBaseName(currentNotebookTitle())
        let fileName = "\(baseName).pdf"
        let anchor = source ?? toolbar.shareAnchor
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let data = PdfExporter.makePDF(
                document: document,
                pdf: pdf,
                cache: cache,
                assets: assets,
                onPage: { page, total in
                    DispatchQueue.main.async {
                        self?.showShareProgress("Making your PDF… page \(page) of \(total)")
                    }
                },
                onFinish: {
                    DispatchQueue.main.async {
                        self?.showShareProgress("Finishing your PDF…")
                    }
                }
            )
            guard !data.isEmpty else {
                DispatchQueue.main.async {
                    self?.setShareBusy(false)
                    self?.showShareError(fromFileMenu ? "Could not export the PDF." : "Could not make the PDF. Please try again.")
                }
                return
            }
            do {
                let folder = try ShareStaging.folder(tmp: FileManager.default.temporaryDirectory)
                let fileURL = folder.appendingPathComponent(fileName)
                try data.write(to: fileURL, options: [.atomic])
                DispatchQueue.main.async {
                    guard let self else {
                        try? FileManager.default.removeItem(at: folder)
                        return
                    }
                    self.setShareBusy(false)
                    self.shareBanner.hide()
                    self.lastShareName = fileName
                    self.lastShareEntries = []
                    self.publishDebug()
                    ShareController.present(urls: [fileURL], from: self, source: anchor, folder: folder)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.setShareBusy(false)
                    let message = fromFileMenu
                        ? (error.localizedDescription.isEmpty ? "Could not export the PDF." : error.localizedDescription)
                        : "Could not make the PDF. Please try again."
                    self?.showShareError(message)
                }
            }
        }
    }

    @objc private func printPDF() {
        guard !shareBusy else { return }
        setShareBusy(true)
        showShareProgress("Getting your pages ready to print…")
        let document = self.document
        document.pages.forEach { $0.load() }
        let pdf = rasterizer.pdfDocument
        let cache = rasterizer.images
        let assets = rasterizer.assets
        let jobName = ExportNames.exportBaseName(currentNotebookTitle())
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let data = PdfExporter.makePDF(document: document, pdf: pdf, cache: cache, assets: assets)
            DispatchQueue.main.async {
                guard let self else { return }
                self.setShareBusy(false)
                self.shareBanner.hide()
                guard !data.isEmpty else {
                    self.showShareError("Could not print.")
                    return
                }
                let controller = UIPrintInteractionController.shared
                let info = UIPrintInfo.printInfo()
                info.outputType = .general
                info.jobName = jobName
                controller.printInfo = info
                controller.printingItem = data
                controller.present(animated: true) { [weak self] _, _, error in
                    UIPrintInteractionController.shared.printingItem = nil
                    if let error {
                        let message = error.localizedDescription.isEmpty ? "Could not print." : error.localizedDescription
                        self?.showShareError(message)
                    }
                }
            }
        }
    }

    #if DEBUG || XW_TEST_HOOKS
    /// UI tests (SHP-13..16): save now, read the file back from disk, and publish its page-1
    /// strokes (points and `kshape`) as `savedShapes`.
    @objc private func debugSaveRead() {
        Task { @MainActor in
            await self.ensureSession()
            self.session?.noteEdit()
            _ = await self.session?.saveAndWait()
            self.session?.readSaved { opened in
                var rows: [[String: Any]] = []
                for layer in opened?.pages.first?.layers ?? [] {
                    for element in layer.elements {
                        guard case .stroke(let stroke) = element else { continue }
                        rows.append([
                            "kshape": stroke.kshape ?? "",
                            "points": stroke.points.flatMap { [$0.x, $0.y] },
                        ])
                    }
                }
                self.savedShapeFacts = rows
                self.savedShapeReads += 1
                self.publishDebug()
            }
        }
    }
    #endif

    @objc private func debugDraw() {
        let pageIndex = min(1, document.pages.count - 1)
        let stroke = Stroke(
            tool: "pen",
            color: Rgba(r: 220, g: 30, b: 30),
            width: 2.2,
            points: [
                StrokePoint(x: 36, y: 48, z: -1),
                StrokePoint(x: 160, y: 48, z: -1),
            ]
        )
        guard (try? insertStroke(document, pageIndex: pageIndex, stroke: stroke)) != nil else { return }
        cachedStrokeCounts = nil
        Task { @MainActor in
            await self.ensureSession()
            self.session?.noteEdit()
            _ = await self.session?.saveAndWait()
            self.publishDebug()
            self.sync(.settled)
        }
    }

    @objc private func shareNotebook() {
        runXournalExport(dated: false, source: shareButton.isHidden ? toolbar.shareAnchor : shareButton)
    }

    /// "Save a copy": one `.kallio` file holding every live entry (spec §5.4), after the session has
    /// saved, so the copy is what is on screen. The library's own file is only read.
    private func runKallioCopy(source: UIView?) {
        guard !shareBusy else { return }
        setShareBusy(true)
        showShareProgress("Saving a copy…")
        let anchor = source ?? toolbar.shareAnchor
        let title = currentNotebookTitle()
        guard let session else {
            setShareBusy(false)
            shareBanner.hide()
            showShareError("Could not save a copy. Please try again.")
            return
        }
        let id = session.notebookId
        let store = LocalStore.directory.pinned()
        Task { @MainActor in
            guard await session.saveAndWait() else {
                self.setShareBusy(false)
                self.shareBanner.hide()
                self.showShareError("Could not save a copy. Please try again.")
                return
            }
            // The store's writer queue holds off a save landing half way through the copy.
            store.writer.async {
                var folder: URL?
                do {
                    let staged = try ShareStaging.folder(tmp: FileManager.default.temporaryDirectory)
                    folder = staged
                    let fileURL = try KallioShare.copy(id: id, title: title, in: store, folder: staged, newId: true)
                    DispatchQueue.main.async {
                        self.setShareBusy(false)
                        self.shareBanner.hide()
                        self.lastShareName = fileURL.lastPathComponent
                        self.lastShareEntries = []
                        self.publishDebug()
                        ShareController.present(urls: [fileURL], from: self, source: anchor, folder: staged)
                    }
                } catch {
                    if let folder { try? FileManager.default.removeItem(at: folder) }
                    DispatchQueue.main.async {
                        self.setShareBusy(false)
                        self.showShareError("Could not save a copy. Please try again.")
                    }
                }
            }
        }
    }

    private func runXournalExport(dated: Bool, source: UIView?) {
        guard !shareBusy else { return }
        setShareBusy(true)
        showShareProgress("Packing your notebook…")
        let xmlData = document.saver.xml(document)
        let title = currentNotebookTitle()
        let existingAssets = rasterizer.assets
        let loadedPdfURL = rasterizer.pdfDocument?.url
        let storedPdfFilename = pdfShareName(document)
        let anchor = source ?? toolbar.shareAnchor
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                var bag = existingAssets
                if let loadedPdfURL, let pdfData = try? Data(contentsOf: loadedPdfURL), !pdfData.isEmpty {
                    if let storedPdfFilename, !storedPdfFilename.isEmpty {
                        bag.files[storedPdfFilename] = pdfData
                        bag.files[PdfLookup.basename(storedPdfFilename)] = pdfData
                    } else {
                        bag.files[loadedPdfURL.lastPathComponent] = pdfData
                    }
                }
                let exported = try XournalExport.buildXournalFile(
                    xmlData: xmlData,
                    title: title,
                    assets: bag,
                    dated: dated
                )
                let folder = try ShareStaging.folder(tmp: FileManager.default.temporaryDirectory)
                let fileURL = folder.appendingPathComponent(exported.name)
                try exported.data.write(to: fileURL, options: [.atomic])
                DispatchQueue.main.async {
                    guard let self else {
                        try? FileManager.default.removeItem(at: folder)
                        return
                    }
                    self.setShareBusy(false)
                    self.shareBanner.hide()
                    self.lastShareName = exported.name
                    self.lastShareEntries = exported.entries
                    let present = {
                        self.publishDebug()
                        ShareController.present(urls: [fileURL], from: self, source: anchor, folder: folder)
                    }
                    if self.debug.uiTest, let session = self.session {
                        // Export packs the live model; save first so the disk round-trip check is not stale.
                        Task { @MainActor in
                            _ = await session.saveAndWait()
                            session.verifyRoundTrip { _ in present() }
                        }
                    } else {
                        present()
                    }
                }
            } catch let exportError as XournalExportError {
                let message = exportError.localizedDescription
                DispatchQueue.main.async {
                    self?.setShareBusy(false)
                    self?.showShareError(message)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.setShareBusy(false)
                    self?.showShareError(
                        dated
                            ? "Could not save a copy. Please try again."
                            : "Could not export for Xournal++. Please try again."
                    )
                }
            }
        }
    }

    private func pdfShareName(_ document: XoppDocument) -> String? {
        for page in document.pages {
            if case .pdf(_, let filename, _) = page.background {
                return filename
            }
        }
        return nil
    }

    private func updateSaveBanner() {
        if session?.lastError != nil {
            missingLabel.text = "Not saved – storage is full"
            missingLabel.accessibilityIdentifier = "save-failed"
            missingLabel.isHidden = false
            // The label lives in the reminder strip (#21): show the strip too.
            if missingStrip.isHidden {
                missingStrip.isHidden = false
                view.setNeedsLayout()
            }
            return
        }
        missingLabel.accessibilityIdentifier = "missing-pdf"
        updateMissingBanner()
    }

    private func pageHasColor() -> Bool {
        for pageView in scrollView.pageViews {
            for record in pageView.tiles.records.values {
                if let image = record.image, imageHasColor(image) {
                    return true
                }
            }
        }
        return attachedPdfHasColor()
    }

    /// The PDF the canvas is actually holding, drawn once at page size. A missing handle stays false.
    private func attachedPdfHasColor() -> Bool {
        guard let url = rasterizer.pdfDocument?.url else { return false }
        if url == sampledPdfURL { return sampledPdfColor }
        guard let document = CGPDFDocument(url as CFURL),
              let page = document.page(at: 1) else { return false }
        let box = page.getBoxRect(.cropBox)
        let width = max(1, Int(ceil(box.width)))
        let height = max(1, Int(ceil(box.height)))
        guard width <= 800, height <= 800,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            sampledPdfURL = url
            sampledPdfColor = false
            return false
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.drawPDFPage(page)
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        let step = 2
        var colored = false
        var y = 0
        while y < height && !colored {
            var x = 0
            while x < width {
                let index = (y * width + x) * 4
                if bytes[index] < 250 || bytes[index + 1] < 250 || bytes[index + 2] < 250 {
                    colored = true
                    break
                }
                x += step
            }
            y += step
        }
        sampledPdfURL = url
        sampledPdfColor = colored
        return colored
    }

    private func imageHasColor(_ image: CGImage) -> Bool {
        guard let data = image.dataProvider?.data else { return false }
        let length = CFDataGetLength(data)
        guard let bytes = CFDataGetBytePtr(data), length > 8 else { return false }
        let width = image.width
        let height = image.height
        let rowBytes = image.bytesPerRow
        guard width > 1, height > 1, rowBytes >= width * 4 else { return false }
        let step = 4
        var y = 0
        while y < height {
            var x = 0
            while x < width {
                let index = y * rowBytes + x * 4
                if index + 2 < length {
                    if bytes[index] < 250 || bytes[index + 1] < 250 || bytes[index + 2] < 250 {
                        return true
                    }
                }
                x += step
            }
            y += step
        }
        return false
    }

    func markFrameDirty() {
        lastFrameKey = nil
    }

    /// Page insert, delete, move, and their undo shift every later page to a new index.
    /// Drop every cache that is keyed by that index, then lay the pages out again.
    func flushPageIndexCaches() {
        rasterizer.cancelAll()
        previews.removeAll()
        rasterizer.backdrops.removeAll()
        if scrollView.isWhiteboard, !document.isWhiteboard, let page = document.pages.first {
            // The Whiteboard layer was renamed or deleted: it is an ordinary notebook now
            // (web #30). Its open page may be far larger than the file's; settle on the
            // content size so the model and the file agree and no ink falls off the page.
            let saved = Whiteboard.savedSize(page, measure: measureTextBox)
            page.setSize(width: saved.width, height: saved.height)
        }
        scrollView.relayout(document)
        saveBookmarkIndexes()
        clearPdfSelection()
        removePdfLinks()
        syncPdfLinks()
        applyWhiteboardChrome()
        lastFrameKey = nil
        cachedStrokeCounts = nil
    }

    static func openingDocument() -> XoppDocument {
        #if DEBUG || XW_TEST_HOOKS
        // UI-test fixture documents (#81: never in a Release build).
        let args = LaunchArgs.current
        if args.contains("-xwWhiteboardDemo") {
            return whiteboardDemoDocument()
        }
        if args.contains("-xwWhiteboard") {
            return whiteboardDocument()
        }
        if let index = args.firstIndex(of: "-xwShapeFixture"), args.indices.contains(index + 1) {
            return shapeFixtureDocument(args[index + 1])
        }
        if args.contains("-xwTapeFixture") {
            return tapeFixtureDocument()
        }
        if args.contains("-xwLatexDemo") {
            return LatexDemo.document()
        }
        if let count = launchInt(args, "-xwHandwriting"), let written = HandwritingFixture.document(pages: count) {
            return written
        }
        // A scanned PDF; page 1 keeps real text, so both kinds of search have something to find.
        if let count = launchInt(args, "-xwPdfScan"), count > 0 {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("xournal-scan-\(count).pdf")
            if (try? ScanPdf.write(pageCount: count, textPages: [0], to: url)) != nil {
                launchedPdfURL = url
                let sizes = Array(repeating: (width: a4Width, height: a4Height), count: count)
                return documentFromPdf(filename: url.lastPathComponent, pages: sizes)
            }
        }
        if args.contains("-xwBlank") {
            return blankLinedDocument()
        }
        if args.contains("-xwMarkedPages"), let marked = markedPagesDocument() {
            return marked
        }
        if let count = launchInt(args, "-xwPdfPages"), count > 0 {
            let text = args.contains("-xwPdfText")
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(text ? "xournal-text-\(count).pdf" : "xournal-blank-\(count).pdf")
            let written = text
                ? (try? TextPdf.write(pageCount: count, to: url)) != nil
                : (try? BlankPdf.write(pageCount: count, to: url)) != nil
            if written {
                launchedPdfURL = url
                let sizes = Array(repeating: (width: a4Width, height: a4Height), count: count)
                return documentFromPdf(filename: url.lastPathComponent, pages: sizes)
            }
        }
        if let count = launchInt(args, "-xwPages") {
            return milestoneLinedDocument(pageCount: count)
        }
        #endif
        return milestoneLinedDocument()
    }

    /// UI tests and screenshots (SHP-12..16): editable shapes on a blank lined page.
    /// `legacy-rect` is a Shapes-tool rectangle saved before the `kshape` hint existed (no hint);
    /// `shots` holds a hinted triangle, an ellipse and a curve for the Points-mode screenshots.
    static func shapeFixtureDocument(_ name: String) -> XoppDocument {
        let doc = blankLinedDocument()
        let ink = Rgba(r: 0x33, g: 0x33, b: 0xcc)
        var elements: [Element] = []
        switch name {
        case "legacy-rect":
            elements.append(.stroke(withKShape(shapeStroke(.rect, Pt(x: 160, y: 420), Pt(x: 360, y: 540), ink, 2.26), nil)))
        case "shots":
            // High on the page, so all three fit on screen at fit-width zoom in landscape too.
            let tri = [Pt(x: 60, y: 200), Pt(x: 220, y: 90), Pt(x: 250, y: 260), Pt(x: 60, y: 200)]
            elements.append(.stroke(pathStroke(.pen, tri, ink, 2.26, kind: "triangle")))
            elements.append(.stroke(shapeStroke(.ellipse, Pt(x: 290, y: 100), Pt(x: 500, y: 240), Rgba(r: 0xdc, g: 0x26, b: 0x26), 2.26)))
            let curve = curvePoints(Pt(x: 80, y: 380), Pt(x: 260, y: 300), Pt(x: 470, y: 380))
            elements.append(.stroke(pathStroke(.pen, curve, Rgba(r: 0x16, g: 0xa3, b: 0x4a), 2.26, kind: "curve")))
        default:
            break
        }
        if !elements.isEmpty { _ = try? insertElements(doc, pageIndex: 0, elements: elements) }
        return doc
    }

    #if DEBUG || XW_TEST_HOOKS
    /// UI tests: a notebook as the removed Tape tool left it, then reopened. One ink line under a
    /// strip on the "Tape" layer, and a second strip with nothing under it. No layer chosen.
    static func tapeFixtureDocument() -> XoppDocument {
        let doc = blankLinedDocument()
        let ink = Rgba(r: 0x33, g: 0x33, b: 0xcc)
        let tape = Rgba(r: 0x8f, g: 0xa6, b: 0xd6)
        let line = shapeStroke(.line, Pt(x: 160, y: 200), Pt(x: 360, y: 200), ink, 2.26)
        _ = try? insertElements(doc, pageIndex: 0, elements: [.stroke(line)])
        let layer = namedLayer(doc.pages[0], tapeLayerName)
        let strips = [200.0, 300.0].map { y in
            Element.stroke(shapeStroke(.line, Pt(x: 150, y: y), Pt(x: 370, y: y), tape, 16))
        }
        _ = try? insertElements(doc, pageIndex: 0, elements: strips, preferredLayer: layer)
        doc.pages[0].activeLayer = nil
        return doc
    }
    #endif

    /// UI tests and screenshots: a small mind map near the start and one idea far out.
    static func whiteboardDemoDocument() -> XoppDocument {
        let doc = whiteboardDocument()
        let ink = Rgba(r: 0x33, g: 0x33, b: 0xcc)
        let red = Rgba(r: 0xdc, g: 0x26, b: 0x26)
        let green = Rgba(r: 0x16, g: 0xa3, b: 0x4a)
        let centre = Pt(x: 430, y: 420)
        var elements: [Element] = [
            .stroke(shapeStroke(.ellipse, Pt(x: 300, y: 360), Pt(x: 560, y: 480), ink, 2.26)),
            createText(x: 338, y: 404, text: "Revision plan", font: "Sans", size: 24, color: ink),
            .stroke(highlightStroke(.line, Pt(x: 336, y: 432), Pt(x: 524, y: 432), Rgba(r: 0xff, g: 0xff, b: 0x00, a: 0x80), 8.5)),
        ]
        let nodes: [(Pt, String, Rgba)] = [
            (Pt(x: 120, y: 160), "Kinematics", red),
            (Pt(x: 620, y: 150), "Forces", green),
            (Pt(x: 110, y: 700), "Energy", green),
            (Pt(x: 640, y: 720), "Waves", red),
        ]
        for (at, label, color) in nodes {
            elements.append(.stroke(shapeStroke(.rect, at, Pt(x: at.x + 180, y: at.y + 70), color, 1.41)))
            elements.append(createText(x: at.x + 18, y: at.y + 20, text: label, font: "Sans", size: 20, color: color))
            let end = Pt(x: at.x + 90, y: at.y < centre.y ? at.y + 70 : at.y)
            elements.append(.stroke(shapeStroke(.arrow, centre, end, ink, 1.41)))
        }
        let far = Pt(x: 2300, y: 1700)
        elements.append(.stroke(shapeStroke(.arrow, Pt(x: 560, y: 440), far, ink, 1.41)))
        elements.append(.stroke(shapeStroke(.ellipse, Pt(x: far.x - 20, y: far.y - 10), Pt(x: far.x + 220, y: far.y + 80), red, 2.26)))
        elements.append(createText(x: far.x + 20, y: far.y + 22, text: "Far idea", font: "Sans", size: 24, color: red))
        _ = try? insertElements(doc, pageIndex: 0, elements: elements)
        return doc
    }

    private func offscreenTileCount() -> Int {
        var onScreen = Set<Int>()
        for pageView in scrollView.pageViews where scrollView.pageIntersectsViewport(pageView.index) {
            onScreen.insert(pageView.index)
        }
        return scrollView.pageViews.reduce(0) { total, pageView in
            onScreen.contains(pageView.index) ? total : total + pageView.tiles.count
        }
    }

    @objc private func debugMemoryWarning() {
        AppModel.shared.handleMemoryWarning()
        applyMemoryWarning()
        publishDebug()
    }
}


#if DEBUG
extension CanvasViewController {
    /// Screenshot harness (`-xwShow`): notices that only appear when something has gone wrong.
    func debugShowNotice(_ name: String) {
        let file = "H2 Economics Prelim 2025 Paper 2 (answers).pdf"
        switch name {
        case "missing-strip":
            missingPdfName = file
            missingDialogDeferred = true
            updateMissingBanner()
        case "missing-dialog":
            missingPdfName = file
            updateMissingBanner()
        case "share-error":
            showShareError("Couldn’t make the PDF. Check there is free space on this iPad and try again.")
        default:
            break
        }
        view.setNeedsLayout()
    }
}
#endif
