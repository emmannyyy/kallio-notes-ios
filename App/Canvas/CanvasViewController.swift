import UIKit
import UniformTypeIdentifiers
import XoppCore
import XoppRender

/// The editor canvas. Builds page snapshots on the main thread and hands only those to the raster queue.
final class CanvasViewController: UIViewController, UIDocumentPickerDelegate {
    private var document = milestoneLinedDocument()
    private let scrollView = DocumentScrollView()
    private let rasterizer = PageRasterizer()
    private let previews = PagePreviewStore()
    private let counters = PerfCounters()
    private let debug = DebugBridge()
    private let indicator = UILabel()
    private let newPdfButton = UIButton(type: .system)
    private let pickPdfButton = UIButton(type: .system)
    private let exportButton = UIButton(type: .system)
    private let printButton = UIButton(type: .system)
    private let debugDrawButton = UIButton(type: .system)
    private let missingLabel = UILabel()
    private let openingOverlay = UIView()
    private let openingLabel = UILabel()
    private var fittedWidth: CGFloat = -1
    private var fittedScale: CGFloat = 0
    private var tileLimit = 0
    private var missingPdfName: String?
    private var bannerText: String?
    private var pickingForExisting = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(white: 0.93, alpha: 1)
        scrollView.frame = view.bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(scrollView)
        scrollView.load(document)
        scrollView.onEvent = { [weak self] event in
            self?.sync(event)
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
        view.addSubview(debug.view)
        configureChrome()
        let args = ProcessInfo.processInfo.arguments
        let uiTest = args.contains("-xwUITest")
        let openLast = args.contains("-xwOpenLast")
        if NotebookStore.hasNotebook, openLast || !uiTest {
            restoreSavedNotebook()
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(memoryWarning),
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil
        )
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scrollView.frame = view.bounds
        let scale = scrollView.screenScale
        let widthChanged = abs(scrollView.bounds.width - fittedWidth) > 0.5
        let scaleChanged = abs(scale - fittedScale) > 0.1
        if boundsAreReady, widthChanged || scaleChanged {
            let first = fittedWidth < 0
            let page = first ? 0 : scrollView.pageNearestCenter
            if widthChanged {
                fittedWidth = scrollView.bounds.width
                scrollView.fitWidth()
                if !first { scrollView.reveal(page: page) }
            }
            fittedScale = scale
            sync(.settled)
        }
        placeChrome()
    }

    private var boundsAreReady: Bool {
        scrollView.bounds.width > 1 && scrollView.bounds.height > 1
    }

    private func sync(_ event: ViewportEvent) {
        let mounted = scrollView.mountedPageIndexes()
        var keep: Set<String> = []
        var wanted = 0
        let allowTiles = event != .zooming
        let flinging = event == .scroll && scrollView.isMovingFast
        for pageView in scrollView.pageViews {
            guard mounted.contains(pageView.index) else {
                pageView.releaseTiles()
                continue
            }
            keep.formUnion(syncPreview(pageView))
            guard allowTiles else { continue }
            if flinging, isPDF(pageView.page) { continue }
            let specs = tileSpecs(for: pageView)
            wanted += specs.count
            pageView.tiles.apply(specs)
            keep.formUnion(syncTiles(pageView, specs: specs))
        }
        if allowTiles {
            tileLimit = wanted
            rasterizer.cancel(idsNotIn: keep)
            evictOverBudget()
        }
        let visible = Set(mounted.filter { scrollView.pageIntersectsViewport($0) })
        rasterizer.backdrops.setPinnedPages(visible)
        indicator.text = "\(scrollView.pageNearestCenter + 1) / \(document.pages.count)"
        publishDebug()
    }

    private func isPDF(_ page: Page) -> Bool {
        if case .pdf = page.background { return true }
        return false
    }

    private func syncPreview(_ pageView: PageView) -> Set<String> {
        let revision = pageView.page.revision
        if let image = previews.image(page: pageView.index, revision: revision) {
            pageView.setPreview(image)
            return []
        }
        let epoch = rasterizer.backdrops.epoch
        let handle = rasterizer.pdfDocument
        let id = rasterizer.previewID(page: pageView.index, revision: revision, backdrop: epoch)
        if rasterizer.hasCurrentJob(id: id) { return [id] }
        let snapshot = PageSnapshot(page: pageView.page)
        let pixelWidth = PagePreviewStore.pixelWidth
        let pixelHeight = max(1, Int((Double(pixelWidth) * snapshot.height / max(snapshot.width, 1)).rounded()))
        let onScreen = scrollView.pageIntersectsViewport(pageView.index)
        rasterizer.renderPreview(
            page: pageView.index,
            snapshot: snapshot,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            priority: onScreen ? 40 : 15,
            handle: handle,
            epoch: epoch,
            counters: counters
        ) { [weak self] page, revision, image in
            guard let self else { return }
            guard page < self.document.pages.count, self.document.pages[page].revision == revision else { return }
            self.previews.store(page: page, revision: revision, image: image)
            self.scrollView.pageViews[page].setPreview(image)
        }
        return [id]
    }

    private func syncTiles(_ pageView: PageView, specs: [TileLayerController.Spec]) -> Set<String> {
        var keep: Set<String> = []
        let snapshot = PageSnapshot(page: pageView.page)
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
                backdrop: backdrop
            )
            keep.insert(key.id)
            if pageView.tiles.matches(scale: spec.scale, backdrop: backdrop, at: spec.index) { continue }
            if rasterizer.hasCurrentJob(id: key.id) { continue }
            let priority = spec.inMargin ? 10 : 35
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
        guard key.page < document.pages.count, document.pages[key.page].revision == key.revision else { return }
        let pageView = scrollView.pageViews[key.page]
        let index = TileIndex(column: key.column, row: key.row)
        guard let record = pageView.tiles.records[index] else { return }
        guard PageRasterizer.TileKey.scaleKey(for: record.scale) == key.scaleKey else { return }
        pageView.tiles.setImage(image, scale: record.scale, at: index, backdrop: key.backdrop)
        evictOverBudget()
        publishDebug()
    }

    private func tileSpecs(for pageView: PageView) -> [TileLayerController.Spec] {
        let scale = scrollView.tilePixelScale
        guard scale > 0 else { return [] }
        let place = scrollView.placements[pageView.index]
        let pageFrame = CGRect(x: place.x, y: place.y, width: place.width, height: place.height)
        let visible = scrollView.visibleContentRect().intersection(pageFrame)
        guard !visible.isNull, visible.width > 0, visible.height > 0 else { return [] }
        let local = visible.offsetBy(dx: -pageFrame.minX, dy: -pageFrame.minY)
        let strict = TileGrid.tiles(
            intersecting: local,
            scale: scale,
            margin: 0,
            pageWidth: pageView.page.width,
            pageHeight: pageView.page.height
        )
        let withMargin = TileGrid.tiles(
            intersecting: local,
            scale: scale,
            margin: 1,
            pageWidth: pageView.page.width,
            pageHeight: pageView.page.height
        )
        let strictSet = Set(strict)
        return withMargin.compactMap { index in
            guard let region = TileGrid.clippedPageRect(
                column: index.column,
                row: index.row,
                scale: scale,
                pageWidth: pageView.page.width,
                pageHeight: pageView.page.height
            ) else { return nil }
            let pixelWidth = min(TileGrid.pixelSize, max(1, Int((region.width * scale).rounded())))
            let pixelHeight = min(TileGrid.pixelSize, max(1, Int((region.height * scale).rounded())))
            return TileLayerController.Spec(
                index: index,
                region: region,
                pixelWidth: pixelWidth,
                pixelHeight: pixelHeight,
                scale: scale,
                inMargin: !strictSet.contains(index)
            )
        }
    }

    private func evictOverBudget() {
        var total = scrollView.pageViews.reduce(0) { $0 + $1.tiles.bytes }
        guard total > PageRasterizer.tileBudgetBytes else { return }
        let anchorPage = scrollView.pageNearestCenter
        for pageView in scrollView.pageViews.sorted(by: { abs($0.index - anchorPage) > abs($1.index - anchorPage) }) {
            let place = scrollView.placements[pageView.index]
            let pageFrame = CGRect(x: place.x, y: place.y, width: place.width, height: place.height)
            let visible = scrollView.visibleContentRect().intersection(pageFrame)
            let local = visible.offsetBy(dx: -pageFrame.minX, dy: -pageFrame.minY)
            let anchor = CGPoint(x: local.midX, y: local.midY)
            for record in pageView.tiles.marginRecords(outside: local, anchor: anchor) {
                total -= record.bytes
                pageView.tiles.remove(record.index)
                if total <= PageRasterizer.tileBudgetBytes { return }
            }
        }
    }

    @objc private func memoryWarning() {
        var onScreen = Set<Int>()
        for pageView in scrollView.pageViews where scrollView.pageIntersectsViewport(pageView.index) {
            onScreen.insert(pageView.index)
        }
        for pageView in scrollView.pageViews where !onScreen.contains(pageView.index) {
            pageView.releaseTiles()
            rasterizer.backdrops.release(page: pageView.index)
        }
        rasterizer.backdrops.setPinnedPages(onScreen)
        previews.drop(except: onScreen)
        rasterizer.images.removeAll()
        rasterizer.cancelAll()
        sync(.settled)
    }

    private func placeChrome() {
        let width = view.bounds.width
        let top = view.safeAreaInsets.top
        let bottom = view.safeAreaInsets.bottom
        indicator.frame = CGRect(x: (width - 88) / 2, y: view.bounds.height - bottom - 48, width: 88, height: 32)
        debug.view.frame = CGRect(x: 0, y: 0, width: 4, height: 4)
        newPdfButton.frame = CGRect(x: 12, y: top + 8, width: 132, height: 32)
        debugDrawButton.frame = CGRect(x: 152, y: top + 8, width: 64, height: 32)
        exportButton.frame = CGRect(x: width - 250, y: top + 8, width: 112, height: 32)
        printButton.frame = CGRect(x: width - 130, y: top + 8, width: 72, height: 32)
        missingLabel.frame = CGRect(x: 12, y: top + 44, width: width - 160, height: 36)
        pickPdfButton.frame = CGRect(x: width - 140, y: top + 46, width: 128, height: 32)
        openingOverlay.frame = view.bounds
        openingLabel.frame = CGRect(x: 24, y: view.bounds.midY - 24, width: width - 48, height: 48)
    }

    private func publishDebug() {
        let values = counters.snapshot
        let tileCount = scrollView.pageViews.reduce(0) { $0 + $1.tiles.count }
        let strokes = document.pages.map { page in
            page.layers.reduce(0) { count, layer in
                count + layer.elements.reduce(0) { $0 + ($1.stroke == nil ? 0 : 1) }
            }
        }
        let payload: [String: Any] = [
            "strokes": strokes,
            "undoDepth": 0,
            "tool": "pen",
            "zoom": Double(scrollView.zoomScale),
            "screenScale": Double(scrollView.screenScale),
            "tileScale": scrollView.tilePixelScale,
            "tileCount": tileCount,
            "tileLimit": tileLimit,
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
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else { return }
        debug.publish(json)
    }

    private func configureChrome() {
        style(newPdfButton, title: "New from PDF", identifier: "new-from-pdf", action: #selector(newFromPdf))
        style(pickPdfButton, title: "Pick its PDF", identifier: "pick-pdf", action: #selector(pickPdf))
        style(exportButton, title: "Export PDF", identifier: "export-pdf", action: #selector(exportPDF))
        style(printButton, title: "Print", identifier: "print-pdf", action: #selector(printPDF))
        style(debugDrawButton, title: "Draw", identifier: "debug-draw", action: #selector(debugDraw))
        debugDrawButton.isHidden = !debug.uiTest
        missingLabel.accessibilityIdentifier = "missing-pdf"
        missingLabel.font = .systemFont(ofSize: 13)
        missingLabel.textColor = .label
        missingLabel.numberOfLines = 2
        missingLabel.isHidden = true
        pickPdfButton.isHidden = true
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
        view.addSubview(debugDrawButton)
        view.addSubview(exportButton)
        view.addSubview(printButton)
        view.addSubview(missingLabel)
        view.addSubview(pickPdfButton)
        view.addSubview(openingOverlay)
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

    private func updateMissingBanner() {
        if let bannerText {
            missingLabel.text = bannerText
            missingLabel.isHidden = false
            pickPdfButton.isHidden = false
        } else if let missingPdfName {
            missingLabel.text = "Background PDF “\(missingPdfName)” was not next to the file."
            missingLabel.isHidden = false
            pickPdfButton.isHidden = false
        } else {
            missingLabel.isHidden = true
            pickPdfButton.isHidden = true
        }
    }

    private func install(_ document: XoppDocument, pdf: PdfDocumentHandle?, missing: String?, banner: String? = nil) {
        self.document = document
        missingPdfName = missing
        bannerText = banner
        rasterizer.pdfDocument = pdf
        rasterizer.images.removeAll()
        rasterizer.assets = PdfAssetBag()
        rasterizer.backdrops.removeAll()
        rasterizer.cancelAll()
        previews.drop(except: [])
        scrollView.load(document)
        fittedWidth = -1
        fittedScale = 0
        indicator.text = "1 / \(document.pages.count)"
        updateMissingBanner()
        hideOpening()
        view.setNeedsLayout()
        publishDebug()
    }

    private func restoreSavedNotebook() {
        showOpening("Opening the notebook…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let loaded = try NotebookStore.load()
                var handle: PdfDocumentHandle?
                var banner: String?
                if let url = loaded.pdfURL {
                    do {
                        handle = try PdfDocumentHandle(url: url)
                    } catch PdfOpenError.locked {
                        banner = "This PDF is password protected."
                    } catch {
                        handle = nil
                    }
                }
                let missing = handle == nil && banner == nil
                    ? PdfLookup.resolve(loaded.document, bag: PdfAssetBag()).missingName
                    : nil
                DispatchQueue.main.async {
                    self.install(loaded.document, pdf: handle, missing: missing, banner: banner)
                }
            } catch {
                DispatchQueue.main.async { self.hideOpening() }
            }
        }
    }

    @objc private func newFromPdf() {
        if debug.uiTest, let url = Bundle.main.url(forResource: "three-pages", withExtension: "pdf") {
            openCopiedPDF(from: url, displayName: url.lastPathComponent)
            return
        }
        pickingForExisting = false
        presentPdfPicker()
    }

    @objc private func pickPdf() {
        if debug.uiTest, let url = Bundle.main.url(forResource: "three-pages", withExtension: "pdf") {
            attachPDF(url)
            return
        }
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
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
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
            guard let self else { return }
            do {
                _ = try NotebookStore.stagePDF(url)
                let stored = try NotebookStore.commitStagedPDF()
                let handle = try PdfDocumentHandle(url: stored) { index, count in
                    DispatchQueue.main.async { [weak self] in
                        self?.showOpening("Preparing page \(index) of \(count)…")
                    }
                }
                let sizes = handle.pageSizes.map { (width: $0.width, height: $0.height) }
                let document = documentFromPdf(filename: displayName, pages: sizes)
                DispatchQueue.main.async {
                    try? NotebookStore.save(document: document, pdfSource: stored)
                    self.install(document, pdf: handle, missing: nil, banner: nil)
                }
            } catch {
                NotebookStore.discardStagedPDF()
                DispatchQueue.main.async {
                    self.hideOpening()
                    self.presentPDFError(error)
                }
            }
        }
    }

    private func attachPDF(_ url: URL) {
        showOpening("Opening the PDF…")
        let needed = pdfPagesNeeded(document)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let staged = try NotebookStore.stagePDF(url)
                if needed > staged.pageCount {
                    NotebookStore.discardStagedPDF()
                    let message = "That PDF has \(staged.pageCount) pages, this notebook needs \(needed)."
                    DispatchQueue.main.async {
                        self.hideOpening()
                        self.bannerText = message
                        self.updateMissingBanner()
                    }
                    return
                }
                let stored = try NotebookStore.commitStagedPDF()
                let handle = try PdfDocumentHandle(url: stored) { index, count in
                    DispatchQueue.main.async { [weak self] in
                        self?.showOpening("Preparing page \(index) of \(count)…")
                    }
                }
                DispatchQueue.main.async {
                    try? NotebookStore.save(document: self.document, pdfSource: stored)
                    self.rasterizer.pdfDocument = handle
                    self.missingPdfName = nil
                    self.bannerText = nil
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
                }
            } catch {
                NotebookStore.discardStagedPDF()
                DispatchQueue.main.async {
                    self.hideOpening()
                    self.presentPDFError(error)
                }
            }
        }
    }

    private func pdfPagesNeeded(_ document: XoppDocument) -> Int {
        var needed = 0
        for page in document.pages {
            if case .pdf(let index, _, _) = page.background {
                needed = max(needed, index + 1)
            }
        }
        return needed
    }

    private func presentPDFError(_ error: Error) {
        let message: String
        if let pdf = error as? PdfOpenError, pdf == .locked {
            message = "This PDF is password protected."
        } else if let notebook = error as? NotebookStoreError, notebook == .locked {
            message = "This PDF is password protected."
        } else {
            message = "That PDF could not be opened."
        }
        let alert = UIAlertController(title: "Couldn’t open the PDF", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    @objc private func exportPDF() {
        preparePDF { [weak self] data in
            self?.presentShare(data)
        }
    }

    @objc private func printPDF() {
        preparePDF { data in
            let controller = UIPrintInteractionController.shared
            let info = UIPrintInfo.printInfo()
            info.outputType = .general
            info.jobName = "Notebook"
            controller.printInfo = info
            controller.printingItem = data
            controller.present(animated: true)
        }
    }

    /// Builds the PDF off the main thread. The bytes stay in memory.
    private func preparePDF(_ deliver: @escaping (Data) -> Void) {
        showOpening("Preparing PDF…")
        let document = self.document
        let pdf = rasterizer.pdfDocument
        let cache = rasterizer.images
        let assets = rasterizer.assets
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let data = PdfExporter.makePDF(document: document, pdf: pdf, cache: cache, assets: assets)
            DispatchQueue.main.async {
                self?.hideOpening()
                deliver(data)
            }
        }
    }

    private func presentShare(_ data: Data) {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.pdf.identifier, visibility: .all) { completion in
            completion(data, nil)
            return nil
        }
        let activity = UIActivityViewController(activityItems: [provider], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = exportButton
            popover.sourceRect = exportButton.bounds
        }
        present(activity, animated: true)
    }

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
        try? NotebookStore.save(document: document, pdfSource: rasterizer.pdfDocument?.url)
        sync(.settled)
    }
}
