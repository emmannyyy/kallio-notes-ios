import AppKit

/// Centres a document narrower than the viewport, and keeps it top-aligned.
final class CenteringClipView: NSClipView {
    /// Off for a whiteboard, which stays at the left edge so growing it moves nothing.
    var centersHorizontally = true

    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let documentView, centersHorizontally else { return rect }
        let documentWidth = documentView.frame.width
        if rect.width > documentWidth {
            let x = (documentWidth - rect.width) / 2
            // A whole device pixel, so tiles are not resampled.
            let pixels = (frame.width / max(rect.width, 0.0001)) * (window?.backingScaleFactor ?? 1)
            rect.origin.x = pixels > 0 ? (x * pixels).rounded() / pixels : x
        }
        return rect
    }
}

/// Trackpad scroll and pinch are AppKit's. This adds ⌘ + scroll wheel zoom around the pointer.
final class CanvasScrollView: NSScrollView {
    /// Fired for every ⌘-wheel zoom step. No live-magnify notification is posted for these.
    var onWheelZoom: (() -> Void)?
    /// Viewport-sized views above the clip view and below the scrollers (the wet ink).
    private var overlays: [NSView] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        contentView = CenteringClipView()
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        allowsMagnification = true
        usesPredominantAxisScrolling = false
        automaticallyAdjustsContentInsets = false
        drawsBackground = true
        backgroundColor = Palette.canvasDesk
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    var centeringClipView: CenteringClipView? { contentView as? CenteringClipView }

    /// Adds the overlays bottom to top, the first just above the clip view.
    func installOverlays(_ views: [NSView]) {
        var below: NSView = contentView
        for view in views {
            addSubview(view, positioned: .above, relativeTo: below)
            below = view
        }
        // A view placed by its own content (held ink) is not stretched.
        overlays = views.filter { !($0 is HeldInkView) }
        layoutOverlays()
    }

    func layoutOverlays() {
        for view in overlays where view.frame != contentView.frame {
            view.frame = contentView.frame
        }
    }

    override func tile() {
        super.tile()
        layoutOverlays()
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.command), let documentView else {
            super.scrollWheel(with: event)
            return
        }
        // A flick's momentum would keep zooming after the fingers have lifted.
        guard event.momentumPhase.isEmpty else { return }
        let delta = event.scrollingDeltaY
        guard delta != 0 else { return }
        let factor = event.hasPreciseScrollingDeltas ? exp(delta * 0.005) : exp(min(3, max(-3, delta)) * 0.1)
        let target = min(maxMagnification, max(minMagnification, magnification * factor))
        guard abs(target - magnification) > 0.0001 else { return }
        onWheelZoom?()
        setMagnification(target, centeredAt: documentView.convert(event.locationInWindow, from: nil))
    }
}
