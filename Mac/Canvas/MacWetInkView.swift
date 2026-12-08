import AppKit
import CoreImage
import KallioEditor
import QuartzCore

/// The ink still being drawn: a viewport-sized overlay above the clip view, never inside the
/// magnified content. The pipeline maps page points with the geometry captured at pen-down, so
/// wet pixels land on the same device pixels as the tiles. Drawing is AppKit's partial redraw
/// (`setNeedsDisplay(rect)` + `draw(_:)`): the backing store lives as long as the view's size does,
/// and one input event repaints only the new piece of the stroke.
final class MacWetInkView: NSView, WetInkSurface {
    /// Draws the live stroke into `rect` (y-down device pixels). The view keeps no points.
    var render: ((CGContext, CGRect) -> Void)?
    /// Device pixels per view point. The canvas's backing scale, set at every pen-down.
    var scale: CGFloat = 2
    /// A finished stroke whose tiles are still rendering, below this view.
    let heldView = HeldInkView()

    /// Union of every dirty rectangle since the overlay was last clear, in view points.
    private var inkBounds: CGRect?
    private var highlighting = false
    /// Counted for the benchmark and the tests.
    private(set) var drawCount = 0
    /// Pixels asked to be redrawn, summed over `drawCount` draws.
    private(set) var drawnPixels: Double = 0

    /// Core Image blends in linear light, so this is higher than the iPad's 0.47: measured on white
    /// paper, the wet highlight then matches the committed one (alpha 0x7f).
    private static let highlightAlpha: CGFloat = 0.76

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerUsesCoreImageFilters = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        clipsToBounds = true
        layer?.actions = NoAnimation.actions
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    // MARK: WetInkSurface

    var canvasWidth: Int { max(0, Int((bounds.width * scale).rounded())) }
    var canvasHeight: Int { max(0, Int((bounds.height * scale).rounded())) }

    var hasInk: Bool {
        guard let inkBounds else { return false }
        return inkBounds.width > 0 && inkBounds.height > 0
    }

    func invalidatePixels(_ rect: CGRect) {
        guard scale > 0, rect.width > 0, rect.height > 0 else { return }
        let points = CGRect(
            x: rect.minX / scale,
            y: rect.minY / scale,
            width: rect.width / scale,
            height: rect.height / scale
        ).insetBy(dx: -1 / scale, dy: -1 / scale)
        inkBounds = inkBounds?.union(points) ?? points
        setNeedsDisplay(points)
    }

    func setHighlighterCompositing(_ on: Bool) {
        guard on != highlighting else { return }
        highlighting = on
        compositingFilter = on ? CIFilter(name: "CIMultiplyBlendMode") : nil
        alphaValue = on ? Self.highlightAlpha : 1
    }

    func clearInk() {
        setHighlighterCompositing(false)
        guard let box = inkBounds else { return }
        inkBounds = nil
        setNeedsDisplay(box)
    }

    func handOff(render: (CGContext, CGRect) -> Void) {
        guard let box = inkBounds, box.width >= 1, box.height >= 1, scale > 0 else { return }
        // `inkBounds` is in points. The renderer works in pixels, so the bitmap is the pixel box.
        let pixels = CGRect(x: box.minX * scale, y: box.minY * scale, width: box.width * scale, height: box.height * scale)
            .integral
        let width = max(1, Int(pixels.width))
        let height = max(1, Int(pixels.height))
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: -pixels.minX, y: -pixels.minY)
        render(context, pixels)
        guard let image = context.makeImage() else { return }
        let points = CGRect(
            x: pixels.minX / scale,
            y: pixels.minY / scale,
            width: pixels.width / scale,
            height: pixels.height / scale
        )
        heldView.show(
            image,
            frame: superview.map { convert(points, to: $0) } ?? points,
            filter: highlighting ? CIFilter(name: "CIMultiplyBlendMode") : nil,
            alpha: highlighting ? Self.highlightAlpha : 1
        )
    }

    func clearHeld() {
        heldView.clear()
    }

    // MARK: Draw

    override func draw(_ dirtyRect: NSRect) {
        guard scale > 0, let context = NSGraphicsContext.current?.cgContext else { return }
        let pixels = CGRect(
            x: dirtyRect.minX * scale,
            y: dirtyRect.minY * scale,
            width: dirtyRect.width * scale,
            height: dirtyRect.height * scale
        )
        drawCount += 1
        drawnPixels += Double(pixels.width * pixels.height)
        context.saveGState()
        // AppKit's context is in (flipped) points; the planner's rectangles are device pixels.
        context.scaleBy(x: 1 / scale, y: 1 / scale)
        render?(context, pixels)
        context.restoreGState()
    }
}

/// One bitmap of held ink, placed in the scroll view. Empty and hidden most of the time.
final class HeldInkView: NSView {
    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerUsesCoreImageFilters = true
        layer?.actions = NoAnimation.actions
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {}
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var hasImage: Bool { !isHidden }

    func show(_ image: CGImage, frame: CGRect, filter: CIFilter?, alpha: CGFloat) {
        self.frame = frame
        compositingFilter = filter
        alphaValue = alpha
        layer?.contentsGravity = .resize
        layer?.contents = image
        isHidden = false
    }

    func clear() {
        guard !isHidden else { return }
        isHidden = true
        layer?.contents = nil
        compositingFilter = nil
        alphaValue = 1
    }
}
