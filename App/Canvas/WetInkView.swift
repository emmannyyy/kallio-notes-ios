import QuartzCore
import UIKit
import os
import XoppCore
import XoppRender

/// What the input pipeline asks the overlay to do. The view is the only implementor.
protocol WetInkSurface: AnyObject {
    var canvasWidth: Int { get }
    var canvasHeight: Int { get }
    /// One dirty rectangle, in overlay pixels. The pipeline calls this once per touch delivery.
    func invalidatePixels(_ rect: CGRect)
    func setHighlighterCompositing(_ on: Bool)
    /// True when a dirty rectangle is still waiting to be cleared or is on screen.
    var hasInk: Bool { get }
    /// Drop the overlay's ink box. The backing store stays. Tiles already show the stroke.
    func clearInk()
    /// Paint the current ink into a sibling layer so a new stroke can use a clean overlay.
    func handOff(render: (CGContext, CGRect) -> Void)
}

/// `display()` covers the backing-store copy as well as `draw(_:)`.
final class WetInkLayer: CALayer {
    var onDisplay: ((Double) -> Void)?
    private let signpostLog = OSLog(subsystem: "com.studyszn.xournal", category: "WetInk")

    override func display() {
        let started = CACurrentMediaTime()
        let signpost = OSSignpostID(log: signpostLog)
        os_signpost(.begin, log: signpostLog, name: "WetDraw", signpostID: signpost)
        super.display()
        let ms = (CACurrentMediaTime() - started) * 1000
        onDisplay?(ms)
        os_signpost(.end, log: signpostLog, name: "WetDraw", signpostID: signpost, "ms %.3f", ms)
    }
}

/// Viewport-sized overlay above the scroll view, at the screen scale.
/// It is never inside the zoomed content view: page points are mapped with the
/// geometry captured at pen-down so wet pixels land on the same device pixels as the tiles.
/// The backing store lives for the life of the view. A commit clears only the ink's box.
final class WetInkView: UIView, WetInkSurface {
    override class var layerClass: AnyClass { WetInkLayer.self }

    /// Called from `draw(_:)` only. The closure reads the live draft; this view does not keep the points.
    var render: ((CGContext, CGRect) -> Void)?
    let meter = WetDrawMeter()
    /// Union of every dirty rectangle since the overlay last became clear, in points.
    private var inkBounds: CGRect?
    /// Stroke kept on screen while its tiles are still rendering and a new stroke has started.
    let heldLayer = CALayer()
    #if DEBUG
    private static var loggedBits = false
    #endif

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        clearsContextBeforeDrawing = false
        contentMode = .redraw
        layer.actions = NoAnimation.actions
        layer.isOpaque = false
        layer.contentsGravity = .resize
        layer.contentsFormat = .RGBA8Uint
        (layer as? WetInkLayer)?.onDisplay = { [weak self] ms in
            self?.meter.add(ms)
        }
        heldLayer.actions = NoAnimation.actions
        heldLayer.contentsFormat = .RGBA8Uint
        heldLayer.isOpaque = false
        heldLayer.contentsGravity = .resize
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        let scale = window?.windowScene?.screen.scale ?? traitCollection.displayScale
        if scale > 0 {
            contentScaleFactor = scale
            heldLayer.contentsScale = scale
        }
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        guard heldLayer.superlayer == nil, let host = superview?.layer else { return }
        host.insertSublayer(heldLayer, below: layer)
    }

    var hasInk: Bool {
        guard let inkBounds, inkBounds.width > 0, inkBounds.height > 0 else { return false }
        return true
    }

    var canvasWidth: Int {
        max(0, Int((bounds.width * contentScaleFactor).rounded()))
    }

    var canvasHeight: Int {
        max(0, Int((bounds.height * contentScaleFactor).rounded()))
    }

    func invalidatePixels(_ rect: CGRect) {
        let scale = contentScaleFactor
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
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if on {
            layer.compositingFilter = "multiplyBlendMode"
            layer.opacity = 0.47
        } else {
            layer.compositingFilter = nil
            layer.opacity = 1
        }
        CATransaction.commit()
    }

    func clearInk() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.compositingFilter = nil
        layer.opacity = 1
        CATransaction.commit()
        guard let box = inkBounds, box.width > 0, box.height > 0 else {
            inkBounds = nil
            return
        }
        inkBounds = nil
        setNeedsDisplay(box)
    }

    /// Copy the current ink into `heldLayer` and leave the overlay's backing store in place.
    /// The next `clearInk` wipes only that box. The copy is the stroke whose tiles are still in flight.
    func handOff(render: (CGContext, CGRect) -> Void) {
        guard let box = inkBounds, box.width >= 1, box.height >= 1 else { return }
        // `inkBounds` is in points. The renderer works in pixels, so the bitmap is the pixel box.
        let scale = max(contentScaleFactor, 1)
        let pixels = CGRect(x: box.minX * scale, y: box.minY * scale, width: box.width * scale, height: box.height * scale)
        let pixelWidth = max(1, Int(ceil(pixels.width)))
        let pixelHeight = max(1, Int(ceil(pixels.height)))
        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: pixelWidth * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        context.translateBy(x: 0, y: CGFloat(pixelHeight))
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: -pixels.minX, y: -pixels.minY)
        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)
        render(context, pixels)
        let origin = superview.map { convert(box, to: $0) } ?? box
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        heldLayer.contentsScale = scale
        heldLayer.frame = origin
        heldLayer.contentsFormat = .RGBA8Uint
        heldLayer.compositingFilter = layer.compositingFilter
        heldLayer.opacity = layer.opacity
        heldLayer.contents = context.makeImage()
        CATransaction.commit()
    }

    func clearHeld() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        heldLayer.contents = nil
        heldLayer.compositingFilter = nil
        heldLayer.opacity = 1
        CATransaction.commit()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        #if DEBUG
        if !Self.loggedBits {
            Self.loggedBits = true
            NSLog("WETBITS bitsPerComponent=%d", context.bitsPerComponent)
        }
        #endif
        let scale = contentScaleFactor
        guard scale > 0 else { return }
        context.saveGState()
        // UIKit's context is in points. The planner's rectangles are device pixels.
        context.scaleBy(x: 1 / scale, y: 1 / scale)
        let pixels = CGRect(
            x: rect.minX * scale,
            y: rect.minY * scale,
            width: rect.width * scale,
            height: rect.height * scale
        )
        render?(context, pixels)
        context.restoreGState()
    }
}

/// CPU time of `WetInkView.draw(_:)`, for the simulator note in `docs/LATENCY.md`.
final class WetDrawMeter {
    private(set) var samples: [Double] = []

    init() {
        samples.reserveCapacity(5000)
    }

    func reset() {
        samples.removeAll(keepingCapacity: true)
        last = 0
    }

    private(set) var last: Double = 0

    func add(_ ms: Double) {
        guard ms.isFinite else { return }
        last = ms
        guard samples.count < 5000 else { return }
        samples.append(ms)
    }

    var count: Int { samples.count }
    var peak: Double { samples.max() ?? 0 }
    var mean: Double {
        guard !samples.isEmpty else { return 0 }
        return samples.reduce(0, +) / Double(samples.count)
    }

    func percentile(_ p: Double) -> Double {
        guard !samples.isEmpty else { return 0 }
        let sorted = samples.sorted()
        let rank = min(sorted.count - 1, Swift.max(0, Int((Double(sorted.count - 1) * p).rounded(.down))))
        return sorted[rank]
    }
}
