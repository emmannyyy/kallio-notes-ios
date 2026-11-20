import UIKit
import XoppCore

enum ViewportEvent {
    /// The user scrolled. Tiles for the new visible rect may be requested.
    case scroll
    /// A pinch is in progress, or the 140 ms settle has not fired. Do not re-tile.
    case zooming
    /// Zoom finished settling, or the view was laid out. Re-tile at the current scale.
    case settled
}

/// `UIScrollView` of one content view sized in page points at zoom 1.
/// `zoomScale` is the document zoom. The system pans, flicks and pinches.
final class DocumentScrollView: UIScrollView, UIScrollViewDelegate {
    let contentView = UIView()
    private(set) var pageViews: [PageView] = []
    private(set) var placements: [PagePlacement] = []
    private(set) var isSettled = true
    var onEvent: ((ViewportEvent) -> Void)?

    private var holdingZoom = false
    private var applyingFit = false
    private var settleItem: DispatchWorkItem?

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "document-scroll"
        delegate = self
        backgroundColor = .clear
        contentInsetAdjustmentBehavior = .never
        alwaysBounceVertical = true
        bouncesZoom = true
        showsVerticalScrollIndicator = true
        showsHorizontalScrollIndicator = true
        delaysContentTouches = false
        contentView.backgroundColor = .clear
        contentView.isOpaque = false
        addSubview(contentView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func load(_ document: XoppDocument) {
        // A second document is often installed while the scroll view is still at the
        // fit zoom. Setting the content frame in that state shrinks the bounds by the
        // zoom, so the next fit is too large and the old offset sticks. Back to zoom 1 first.
        applyingFit = true
        minimumZoomScale = min(minimumZoomScale, 1)
        maximumZoomScale = max(maximumZoomScale, 1)
        setZoomScale(1, animated: false)
        contentInset.left = 0
        contentInset.right = 0
        contentOffset = .zero
        applyingFit = false
        for view in pageViews { view.removeFromSuperview() }
        let sizes = document.pages.map { (width: $0.width, height: $0.height) }
        let layout = ZoomMath.layout(pageSizes: sizes)
        placements = layout.pages
        contentView.frame = CGRect(x: 0, y: 0, width: layout.contentWidth, height: layout.contentHeight)
        pageViews = document.pages.enumerated().map { index, page in
            let place = layout.pages[index]
            let view = PageView(index: index, page: page)
            view.frame = CGRect(x: place.x, y: place.y, width: place.width, height: place.height)
            contentView.addSubview(view)
            return view
        }
        contentSize = contentView.bounds.size
    }

    /// Opening zoom, and the zoom after a rotation: the page is as wide as the viewport.
    func fitWidth() {
        guard bounds.width > 1, contentView.bounds.width > 1 else { return }
        let pageWidth = Double(contentView.bounds.width)
        let viewport = Double(bounds.width)
        let minimum = ZoomMath.minimumZoom(pageWidth: pageWidth, viewportWidth: viewport)
        minimumZoomScale = CGFloat(minimum)
        maximumZoomScale = CGFloat(ZoomMath.maxZoom)
        let fit = ZoomMath.clampZoom(viewport / pageWidth, minimum: minimum)
        applyingFit = true
        setZoomScale(CGFloat(fit), animated: false)
        contentSize = contentView.frame.size
        updateCentering()
        applyingFit = false
        holdingZoom = false
        isSettled = true
        settleItem?.cancel()
    }

    /// Put `index` near the top after a rotation, without animating.
    func reveal(page index: Int) {
        guard placements.indices.contains(index) else { return }
        let y = placements[index].y * Double(zoomScale) - ZoomMath.pageGap
        let offset = CGPoint(x: min(contentOffset.x, maxContentOffsetX), y: max(0, CGFloat(y)))
        setContentOffset(offset, animated: false)
    }

    var pageNearestCenter: Int {
        let scale = max(zoomScale, 0.0001)
        let mid = Double((contentOffset.y + bounds.height / 2) / scale)
        return ZoomMath.pageNearestCenter(placements, contentMidY: mid)
    }

    /// Zoom-1 content rect currently inside the viewport.
    func visibleContentRect() -> CGRect {
        let scale = max(zoomScale, 0.0001)
        return CGRect(
            x: contentOffset.x / scale,
            y: contentOffset.y / scale,
            width: bounds.width / scale,
            height: bounds.height / scale
        )
    }

    /// Pages that intersect the viewport, plus one page on either side.
    func mountedPageIndexes() -> Set<Int> {
        let visible = visibleContentRect()
        var mounted = Set<Int>()
        for (index, place) in placements.enumerated() {
            let expanded = CGRect(
                x: place.x,
                y: place.y - place.height,
                width: place.width,
                height: place.height * 3
            )
            if expanded.intersects(visible) { mounted.insert(index) }
        }
        if mounted.isEmpty { mounted.insert(pageNearestCenter) }
        return mounted
    }

    func pageIntersectsViewport(_ index: Int) -> Bool {
        guard placements.indices.contains(index) else { return false }
        let place = placements[index]
        let frame = CGRect(x: place.x, y: place.y, width: place.width, height: place.height)
        return frame.intersects(visibleContentRect())
    }

    var screenScale: CGFloat {
        let scale = window?.windowScene?.screen.scale ?? traitCollection.displayScale
        return scale > 0 ? scale : 1
    }

    /// Device pixels per page point for tiles: zoom times the screen scale.
    var tilePixelScale: Double {
        Double(zoomScale * screenScale)
    }

    /// Faster than about one viewport per second. Tile work waits; previews do not.
    var isMovingFast: Bool {
        guard isDragging || isDecelerating else { return false }
        let velocity = panGestureRecognizer.velocity(in: self)
        let speed = hypot(velocity.x, velocity.y)
        let viewport = max(bounds.height, bounds.width, 1)
        return speed > viewport
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        contentView
    }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        holdingZoom = true
        isSettled = false
        settleItem?.cancel()
        onEvent?(.zooming)
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        contentSize = contentView.frame.size
        updateCentering()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate, !holdingZoom {
            isSettled = true
            onEvent?(.settled)
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard !holdingZoom else { return }
        isSettled = true
        onEvent?(.settled)
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        contentSize = contentView.frame.size
        updateCentering()
        settleItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.holdingZoom = false
            self.isSettled = true
            self.onEvent?(.settled)
        }
        settleItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: item)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !applyingFit else { return }
        onEvent?(isZooming || holdingZoom ? .zooming : .scroll)
    }

    private var maxContentOffsetX: CGFloat {
        max(-contentInset.left, contentSize.width - bounds.width + contentInset.right)
    }

    private func updateCentering() {
        let scaledWidth = contentView.bounds.width * zoomScale
        let extra = max(0, bounds.width - scaledWidth)
        let inset = extra / 2
        if abs(contentInset.left - inset) > 0.5 {
            contentInset.left = inset
            contentInset.right = inset
        }
    }
}
