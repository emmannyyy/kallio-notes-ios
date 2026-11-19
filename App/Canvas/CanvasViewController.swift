import UIKit
import XoppCore
import XoppRender

/// The editor canvas. Builds page snapshots on the main thread and hands only those to the raster queue.
final class CanvasViewController: UIViewController {
    private let document = milestoneLinedDocument()
    private let scrollView = DocumentScrollView()
    private let rasterizer = PageRasterizer()
    private let previews = PagePreviewStore()
    private let counters = PerfCounters()
    private let debug = DebugBridge()
    private let indicator = UILabel()
    private var fittedWidth: CGFloat = -1
    private var fittedScale: CGFloat = 0
    private var tileLimit = 0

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
        for pageView in scrollView.pageViews {
            guard mounted.contains(pageView.index) else {
                pageView.releaseTiles()
                continue
            }
            keep.formUnion(syncPreview(pageView))
            guard allowTiles else { continue }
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
        indicator.text = "\(scrollView.pageNearestCenter + 1) / \(document.pages.count)"
        publishDebug()
    }

    private func syncPreview(_ pageView: PageView) -> Set<String> {
        let revision = pageView.page.revision
        if let image = previews.image(page: pageView.index, revision: revision) {
            pageView.setPreview(image)
            return []
        }
        let id = rasterizer.previewID(page: pageView.index, revision: revision)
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
            priority: onScreen ? 40 : 15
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
        for spec in specs {
            let key = PageRasterizer.TileKey(
                page: pageView.index,
                column: spec.index.column,
                row: spec.index.row,
                scaleKey: PageRasterizer.TileKey.scaleKey(for: spec.scale),
                revision: snapshot.revision
            )
            keep.insert(key.id)
            if pageView.tiles.imageScale(at: spec.index) == spec.scale { continue }
            if rasterizer.hasCurrentJob(id: key.id) { continue }
            let priority = spec.inMargin ? 10 : 35
            rasterizer.renderTile(
                key: key,
                snapshot: snapshot,
                region: spec.region,
                scale: spec.scale,
                pixelWidth: spec.pixelWidth,
                pixelHeight: spec.pixelHeight,
                priority: priority,
                counters: counters
            ) { [weak self] key, image in
                self?.install(key, image: image)
            }
        }
        return keep
    }

    private func install(_ key: PageRasterizer.TileKey, image: CGImage) {
        guard key.page < document.pages.count, document.pages[key.page].revision == key.revision else { return }
        let pageView = scrollView.pageViews[key.page]
        let index = TileIndex(column: key.column, row: key.row)
        guard let record = pageView.tiles.records[index] else { return }
        guard PageRasterizer.TileKey.scaleKey(for: record.scale) == key.scaleKey else { return }
        pageView.tiles.setImage(image, scale: record.scale, at: index)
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
        }
        previews.drop(except: onScreen)
        rasterizer.cancelAll()
        sync(.settled)
    }

    private func placeChrome() {
        let width = view.bounds.width
        let bottom = view.safeAreaInsets.bottom
        indicator.frame = CGRect(x: (width - 88) / 2, y: view.bounds.height - bottom - 48, width: 88, height: 32)
        debug.view.frame = CGRect(x: 0, y: 0, width: 4, height: 4)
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
}
