import UIKit
import XoppCore
import XoppRender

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
    private(set) var isWhiteboard = false
    var onEvent: ((ViewportEvent) -> Void)?
    /// Every zoom change, a live pinch included. `onEvent` is not enough: the ruler's ticks follow each step.
    var onZoomChange: (() -> Void)?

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
        isWhiteboard = document.isWhiteboard
        // The board is never centred and has no edge to bounce off on the right.
        alwaysBounceHorizontal = isWhiteboard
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
        // A layer rename can turn a whiteboard into an ordinary notebook, or undo it back.
        isWhiteboard = document.isWhiteboard
        alwaysBounceHorizontal = isWhiteboard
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
            let minimum = currentMinimumZoom()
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

    func currentMinimumZoom() -> Double {
        if isWhiteboard { return Whiteboard.minZoom }
        guard bounds.width > 1, contentView.bounds.width > 1 else { return 0.2 }
        return ZoomMath.minimumZoom(
            pageWidth: Double(contentView.bounds.width),
            viewportWidth: Double(bounds.width)
        )
    }

    func nudgeZoom(_ factor: Double) {
        guard bounds.width > 1, contentView.bounds.width > 1 else { return }
        let minimum = currentMinimumZoom()
        minimumZoomScale = CGFloat(minimum)
        let next = ZoomMath.clampZoom(Double(zoomScale) * factor, minimum: minimum)
        setZoomScale(CGFloat(next), animated: false)
    }

    // MARK: Whiteboard (issue #14, web #30)

    /// The part of the board inside the viewport, in page points.
    func boardViewRect() -> Box? {
        guard isWhiteboard, let place = placements.first, bounds.width > 1, bounds.height > 1 else { return nil }
        let visible = visibleContentRect()
        return Box(
            minX: max(0, Double(visible.minX) - place.x),
            minY: max(0, Double(visible.minY) - place.y),
            maxX: max(0, Double(visible.maxX) - place.x),
            maxY: max(0, Double(visible.maxY) - place.y)
        )
    }

    /// Keeps at least half a screen of board past the view's right and bottom edges
    /// (`Whiteboard.roomFor`). Not while a pinch is live: writing the content size then moves the
    /// focal point; the zoom settling tries again. The page grows in the model only, the top-left
    /// corner never moves, and no tile is repainted except the edge tiles that were cut short.
    /// Returns true when the page grew.
    @discardableResult
    func growBoardIfNeeded() -> Bool {
        guard isWhiteboard, !isZooming, !holdingZoom,
              let pageView = pageViews.first, let view = boardViewRect() else { return false }
        let page = pageView.page
        guard let size = Whiteboard.roomFor(pageWidth: page.width, pageHeight: page.height, view: view) else {
            return false
        }
        page.growOpenSize(width: size.width, height: size.height)
        let layout = ZoomMath.layout(pageSizes: [(width: page.width, height: page.height)])
        placements = layout.pages
        let place = layout.pages[0]
        let zoom = max(zoomScale, 0.0001)
        let outer = applyingFit
        applyingFit = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // contentView carries the zoom transform, so set bounds and centre, not frame.
        contentView.bounds = CGRect(x: 0, y: 0, width: layout.contentWidth, height: layout.contentHeight)
        contentView.center = CGPoint(
            x: CGFloat(layout.contentWidth) * zoom / 2,
            y: CGFloat(layout.contentHeight) * zoom / 2
        )
        pageView.frame = CGRect(x: place.x, y: place.y, width: place.width, height: place.height)
        CATransaction.commit()
        // The top-left corner is fixed and the board is never centred, so the offset is
        // unchanged; it is not written again, which would cut a fling short.
        contentSize = contentView.frame.size
        snapPageOrigins()
        applyingFit = outer
        return true
    }

    /// A whiteboard opens at 100 % from its top-left corner (as on the web), never fitted.
    func openBoardAtStart() {
        guard bounds.width > 1 else { return }
        minimumZoomScale = CGFloat(Whiteboard.minZoom)
        maximumZoomScale = CGFloat(ZoomMath.maxZoom)
        let outer = applyingFit
        applyingFit = true
        setZoomScale(1, animated: false)
        contentSize = contentView.frame.size
        updateCentering()
        pinToTop()
        snapPageOrigins()
        applyingFit = outer
        holdingZoom = false
        isSettled = true
        settleItem?.cancel()
        attachPinchTracker()
    }

    /// Fit to content: everything drawn, centred in the view, up to 200 %. An empty board
    /// frames its start area. Port of the web's `fitContent`.
    func fitBoard(_ page: Page) {
        guard isWhiteboard, bounds.width > 1, let place = placements.first else { return }
        let viewH = max(1, bounds.height - contentInset.top - contentInset.bottom)
        let fit = Whiteboard.fitContent(
            page,
            measure: measureTextBox,
            viewWidth: Double(bounds.width),
            viewHeight: Double(viewH)
        )
        minimumZoomScale = CGFloat(Whiteboard.minZoom)
        maximumZoomScale = CGFloat(ZoomMath.maxZoom)
        let outer = applyingFit
        applyingFit = true
        setZoomScale(CGFloat(ZoomMath.clampZoom(fit.zoom, minimum: Whiteboard.minZoom)), animated: false)
        contentSize = contentView.frame.size
        updateCentering()
        applyingFit = outer
        // Grow first at the new zoom, so the centred offset is inside the scroll range.
        isSettled = true
        holdingZoom = false
        settleItem?.cancel()
        let scale = zoomScale
        let target = CGPoint(
            x: CGFloat(place.x + fit.centerX) * scale - bounds.width / 2,
            y: CGFloat(place.y + fit.centerY) * scale - contentInset.top - viewH / 2
        )
        applyingFit = true
        setContentOffset(clampedContentOffset(target), animated: false)
        applyingFit = outer
        for _ in 0..<4 where growBoardIfNeeded() {
            applyingFit = true
            setContentOffset(clampedContentOffset(target), animated: false)
            applyingFit = outer
        }
        snapPageOrigins()
        attachPinchTracker()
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
        onZoomChange?()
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
        guard LaunchArgs.current.contains("-xwUITest") else { return }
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

    func updateCentering() {
        let scaledWidth = contentView.bounds.width * zoomScale
        // A whiteboard sits at the left edge at every zoom, so growing it moves nothing.
        let extra = isWhiteboard ? 0 : max(0, bounds.width - scaledWidth)
        let unit = 1 / screenScale
        let inset = ((extra / 2) / unit).rounded() * unit
        if abs(contentInset.left - inset) > unit * 0.5 {
            contentInset.left = inset
            contentInset.right = inset
        }
    }
}
