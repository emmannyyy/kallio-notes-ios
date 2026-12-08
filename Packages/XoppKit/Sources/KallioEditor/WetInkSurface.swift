import CoreGraphics

/// What the input pipeline asks the overlay to do. The platform's wet-ink view implements it.
public protocol WetInkSurface: AnyObject {
    var canvasWidth: Int { get }
    var canvasHeight: Int { get }
    /// One dirty rectangle, in overlay pixels. The pipeline calls this once per input delivery.
    func invalidatePixels(_ rect: CGRect)
    func setHighlighterCompositing(_ on: Bool)
    /// True when a dirty rectangle is still waiting to be cleared or is on screen.
    var hasInk: Bool { get }
    /// Drop the overlay's ink box. The backing store stays. Tiles already show the stroke.
    func clearInk()
    /// Paint the current ink into a sibling layer so a new stroke can use a clean overlay.
    func handOff(render: (CGContext, CGRect) -> Void)
}
