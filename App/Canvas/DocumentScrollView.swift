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
final class DocumentScrollView: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    let contentView = UIView()
    private(set) var pageViews: [PageView] = []
    private(set) var placements: [PagePlacement] = []
    private(set) var isSettled = true
    var onEvent: ((ViewportEvent) -> Void)?

    /// How many times the UI-test pinch tracker wrote `zoomScale`. A device session wants this at 0.
    private(set) var pinchTrackerApplies = 0
    /// Return false to ignore a finger on the scroll pan or pinch (palm, or just after the pen).
    var rejectsTouch: ((UIGestureRecognizer, UITouch) -> Bool)?
    /// Return true when `gesture` must wait for `other` to fail (finger-draws: pan waits for the stroke).
    var requiresFailure: ((UIGestureRecognizer, UIGestureRecognizer) -> Bool)?
    private var tracksPinch = false
    private var pinchStartZoom: CGFloat = 1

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

    /// Rebuild page views after insert, delete, move, or their undo. Keeps the zoom and the centre.
    func relayout(_ document: XoppDocument) {
        let zoom = zoomScale
        let center = zoom1Point(bounds: bounds, offset: contentOffset)
        applyingFit = true
        minimumZoomScale = min(minimumZoomScale, 1)
        maximumZoomScale = max(maximumZoomScale, 1)
        setZoomScale(1, animated: false)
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
        if bounds.width > 1, contentView.bounds.width > 1 {
            let minimum = ZoomMath.minimumZoom(
                pageWidth: Double(contentView.bounds.width),
                viewportWidth: Double(bounds.width)
            )
            minimumZoomScale = CGFloat(minimum)
            maximumZoomScale = CGFloat(ZoomMath.maxZoom)
            let clamped = ZoomMath.clampZoom(Double(zoom), minimum: minimum)
            setZoomScale(CGFloat(clamped), animated: false)
            contentSize = contentView.frame.size
            updateCentering()
            restoreViewportCenter(to: center)
            snapPageOrigins()
        }
        applyingFit = false
    }

    func revealPage(_ index: Int) {
        guard placements.indices.contains(index) else { return }
        let minY = -contentInset.top
        let maxY = max(minY, contentSize.height - bounds.height + contentInset.bottom)
        let y = min(max(CGFloat(placements[index].y) * zoomScale - contentInset.top, minY), maxY)
        setContentOffset(CGPoint(x: -contentInset.left, y: y), animated: false)
    }

    func nudgeZoom(_ factor: Double) {
        guard bounds.width > 1, contentView.bounds.width > 1 else { return }
        let minimum = ZoomMath.minimumZoom(
            pageWidth: Double(contentView.bounds.width),
            viewportWidth: Double(bounds.width)
        )
        let next = ZoomMath.clampZoom(Double(zoomScale) * factor, minimum: minimum)
        setZoomScale(CGFloat(next), animated: false)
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
        let outer = applyingFit
        applyingFit = true
        setZoomScale(CGFloat(fit), animated: false)
        contentSize = contentView.frame.size
        updateCentering()
        snapPageOrigins()
        applyingFit = outer
        holdingZoom = false
        isSettled = true
        settleItem?.cancel()
        attachPinchTracker()
    }

    /// A new document opens at the top. Fit zoom on a short page would otherwise
    /// keep the old centre and land on the last page.
    func pinToTop() {
        setContentOffset(CGPoint(x: -contentInset.left, y: -contentInset.top), animated: false)
    }

    /// Suppress scroll callbacks while a layout pass moves the offset.
    func performWithoutEvents(_ body: () -> Void) {
        let outer = applyingFit
        applyingFit = true
        body()
        applyingFit = outer
    }

    /// Zoom-1 content point under the centre of `bounds`.
    func zoom1Point(bounds: CGRect, offset: CGPoint) -> CGPoint {
        let scale = max(zoomScale, 0.0001)
        return CGPoint(
            x: (offset.x + bounds.width / 2) / scale,
            y: (offset.y + bounds.height / 2) / scale
        )
    }

    /// Put `point` (zoom-1 content) back at the viewport centre, clamped to the scroll range.
    func restoreViewportCenter(to point: CGPoint) {
        let scale = zoomScale
        var x = CGFloat(point.x) * scale - bounds.width / 2
        var y = CGFloat(point.y) * scale - bounds.height / 2
        let minX = -contentInset.left
        let maxX = max(minX, contentSize.width - bounds.width + contentInset.right)
        let minY = -contentInset.top
        let maxY = max(minY, contentSize.height - bounds.height + contentInset.bottom)
        x = min(max(x, minX), maxX)
        y = min(max(y, minY), maxY)
        setContentOffset(CGPoint(x: x, y: y), animated: false)
    }

    /// Page origins land on device pixels at the current tile scale. Sizes stay in page points.
    func snapPageOrigins() {
        let s = tilePixelScale
        guard s > 0, !pageViews.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, pageView) in pageViews.enumerated() {
            guard placements.indices.contains(index) else { continue }
            let place = placements[index]
            let x = (place.x * s).rounded() / s
            let y = (place.y * s).rounded() / s
            if abs(pageView.frame.origin.x - x) > 1e-4 || abs(pageView.frame.origin.y - y) > 1e-4 {
                pageView.frame.origin = CGPoint(x: x, y: y)
            }
        }
        CATransaction.commit()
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
        // Writing contentSize or the centring inset while the pinch is active moves the focal point.
        if isZooming { return }
        contentSize = contentView.frame.size
        updateCentering()
    }

    /// The pinch recognizer's scale moves (XCUITest included) but this scroll view
    /// leaves `zoomScale` where the gesture began. Apply the recognizer scale when
    /// the scroll view didn't. A pinch it already applied is left alone.
    @objc private func trackPinch(_ gesture: UIPinchGestureRecognizer) {
        if gesture.state == .began {
            pinchStartZoom = zoomScale
        }
        guard gesture.state == .changed || gesture.state == .ended else { return }
        guard abs(gesture.scale - 1) > 0.02, pinchStartZoom > 0 else { return }
        let zoom = min(maximumZoomScale, max(minimumZoomScale, pinchStartZoom * gesture.scale))
        guard abs(zoomScale - zoom) > 0.02 else { return }
        pinchTrackerApplies += 1
        setZoomScale(zoom, animated: false)
        contentSize = contentView.frame.size
    }

    /// XCUITest's pinch moves the recognizer scale and then the scroll view puts `zoomScale` back.
    /// On a device the scroll view applies the pinch itself, and this tracker fights the bounce.
    private func attachPinchTracker() {
        guard ProcessInfo.processInfo.arguments.contains("-xwUITest") else { return }
        guard !tracksPinch, let pinch = pinchGestureRecognizer else { return }
        tracksPinch = true
        pinch.addTarget(self, action: #selector(trackPinch(_:)))
    }

    /// Stop a flick or a rubber-band before the pen-down anchor is frozen.
    /// A programmatic offset does not call `scrollViewDidEndDecelerating`, so a page that was
    /// moving is marked settled here. The return is true when that happened.
    @discardableResult
    func stopMotion() -> Bool {
        let moving = isDragging || isDecelerating || isZoomBouncing || !isSettled
        performWithoutEvents {
            setContentOffset(clampedContentOffset(contentOffset), animated: false)
            if isZoomBouncing {
                let zoom = min(maximumZoomScale, max(minimumZoomScale, zoomScale))
                setZoomScale(zoom, animated: false)
            }
        }
        if moving { isSettled = true }
        return moving
    }

    func clampedContentOffset(_ offset: CGPoint) -> CGPoint {
        let minX = -contentInset.left
        let maxX = max(minX, contentSize.width - bounds.width + contentInset.right)
        let minY = -contentInset.top
        let maxY = max(minY, contentSize.height - bounds.height + contentInset.bottom)
        return CGPoint(
            x: min(max(offset.x, minX), maxX),
            y: min(max(offset.y, minY), maxY)
        )
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if rejectsTouch?(gestureRecognizer, touch) == true { return false }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        requiresFailure?(gestureRecognizer, otherGestureRecognizer) == true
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

    private func updateCentering() {
        let scaledWidth = contentView.bounds.width * zoomScale
        let extra = max(0, bounds.width - scaledWidth)
        let unit = 1 / screenScale
        let inset = ((extra / 2) / unit).rounded() * unit
        if abs(contentInset.left - inset) > unit * 0.5 {
            contentInset.left = inset
            contentInset.right = inset
        }
    }
}
