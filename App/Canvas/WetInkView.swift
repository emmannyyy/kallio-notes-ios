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
    /// Drop the overlay in the current transaction. Tiles already show the stroke.
    func clearInk()
}

/// Viewport-sized overlay above the scroll view, at the screen scale.
/// It is never inside the zoomed content view: page points are mapped with the
/// geometry captured at pen-down so wet pixels land on the same device pixels as the tiles.
final class WetInkView: UIView, WetInkSurface {
    /// Called from `draw(_:)` only. The closure reads the live draft; this view does not keep the points.
    var render: ((CGContext, CGRect) -> Void)?
    let meter = WetDrawMeter()
    private let signpostLog = OSLog(subsystem: "com.studyszn.xournal", category: "WetInk")
    private static let clearPixel: CGImage? = {
        let space = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.clear(CGRect(x: 0, y: 0, width: 1, height: 1))
        return context.makeImage()
    }()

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
        }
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
        layer.compositingFilter = nil
        layer.opacity = 1
        layer.contentsGravity = .resize
        layer.contents = Self.clearPixel
    }

    override func draw(_ rect: CGRect) {
        let started = CACurrentMediaTime()
        let signpost = OSSignpostID(log: signpostLog)
        os_signpost(.begin, log: signpostLog, name: "WetDraw", signpostID: signpost)
        defer {
            let ms = (CACurrentMediaTime() - started) * 1000
            meter.add(ms)
            os_signpost(.end, log: signpostLog, name: "WetDraw", signpostID: signpost, "ms %.3f", ms)
        }
        guard let context = UIGraphicsGetCurrentContext() else { return }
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

    func reset() {
        samples.removeAll(keepingCapacity: true)
    }

    func add(_ ms: Double) {
        guard ms.isFinite, samples.count < 5000 else { return }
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
