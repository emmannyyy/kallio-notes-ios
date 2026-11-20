import CoreGraphics
import UIKit
import XoppCore
import XoppRender

/// Page-point sample. `time` is milliseconds of uptime, the same clock as `sampleTime`.
struct InkSample {
    var x: Double
    var y: Double
    var time: Double
}

/// Frozen at pen-down: `pageView.frame`, `zoomScale`, `contentOffset`, screen scale.
struct StrokeAnchor {
    var pageIndex: Int
    var pageFrame: CGRect
    var zoom: CGFloat
    var contentOffset: CGPoint
    var screenScale: CGFloat
    var pageWidth: Double
    var pageHeight: Double
}

enum InkGeometry {
    /// Overlay pixels of a page point. `sx` is zoom × screen scale, the tile pixel scale.
    static func inkView(anchor: StrokeAnchor) -> InkView {
        let zoom = max(Double(anchor.zoom), 0.0001)
        let screen = max(Double(anchor.screenScale), 1)
        return InkView(
            x: Double(anchor.contentOffset.x) / zoom - Double(anchor.pageFrame.minX),
            y: Double(anchor.contentOffset.y) / zoom - Double(anchor.pageFrame.minY),
            sx: zoom * screen,
            sy: zoom * screen
        )
    }

    /// Page rectangle in overlay pixels. Wet ink is clipped to it so a wide stroke
    /// does not hang past the edge and then shrink when the tiles clip it.
    static func pageClip(anchor: StrokeAnchor) -> CGRect {
        let zoom = max(anchor.zoom, 0.0001)
        let screen = max(anchor.screenScale, 1)
        let x = (anchor.pageFrame.minX * zoom - anchor.contentOffset.x) * screen
        let y = (anchor.pageFrame.minY * zoom - anchor.contentOffset.y) * screen
        let width = anchor.pageFrame.width * zoom * screen
        let height = anchor.pageFrame.height * zoom * screen
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Viewport point (wet-view space, origin at the top left of the screen) → page point.
    static func pagePoint(screen: CGPoint, anchor: StrokeAnchor) -> CGPoint {
        let zoom = max(anchor.zoom, 0.0001)
        let x = Double((screen.x + anchor.contentOffset.x) / zoom) - Double(anchor.pageFrame.minX)
        let y = Double((screen.y + anchor.contentOffset.y) / zoom) - Double(anchor.pageFrame.minY)
        return CGPoint(
            x: min(max(0, x), anchor.pageWidth),
            y: min(max(0, y), anchor.pageHeight)
        )
    }
}

/// Touch samples → `StrokeBuilder` → wet overlay. Predicted samples never enter the draft.
/// Constant width: pressure and the stabiliser are M1e. `draw` is the only place that reads `draft.points`.
final class InkInputPipeline {
    private weak var surface: WetInkSurface?
    private let counters: PerfCounters
    private var planner: WetInkPlanner?
    private var predicted: [Sample] = []
    private var previousTime = 0.0
    private var pageClip: CGRect?
    private(set) var pageIndex = 0
    private(set) var isDrawing = false

    init(surface: WetInkSurface, counters: PerfCounters) {
        self.surface = surface
        self.counters = counters
    }

    func begin(
        pageIndex: Int,
        pageWidth: Double,
        pageHeight: Double,
        tool: DrawingTool,
        color: Rgba,
        width: Double,
        sample: InkSample,
        view: InkView,
        clip: CGRect? = nil
    ) {
        // A fresh backing store on every pen-down is the first-dot cost. Clear only
        // when the overlay still shows ink (a cancelled stroke, or a hold we did not hand off).
        let dirty = surface?.hasInk == true
        planner = nil
        predicted = []
        isDrawing = false
        pageClip = clip
        if dirty {
            surface?.clearInk()
        }
        guard let surface, surface.canvasWidth > 0, surface.canvasHeight > 0 else { return }
        let draft = beginStroke(
            tool,
            color: color,
            width: width,
            sample: Sample(x: sample.x, y: sample.y, pressure: nil)
        )
        previousTime = sampleTime(timeStamp: sample.time, previous: 0)
        let planner = WetInkPlanner(
            canvasWidth: surface.canvasWidth,
            canvasHeight: surface.canvasHeight,
            pageWidth: pageWidth,
            pageHeight: pageHeight,
            draft: draft,
            view: view
        )
        planner.reset()
        counters.addWetFullRedraw()
        self.planner = planner
        self.pageIndex = pageIndex
        isDrawing = true
        surface.setHighlighterCompositing(tool == .highlighter)
        invalidate()
    }

    func move(coalesced: [InkSample], predicted predictedSamples: [InkSample]) {
        guard let planner else { return }
        for sample in coalesced {
            let time = sampleTime(timeStamp: sample.time, previous: previousTime)
            previousTime = time
            _ = extendStroke(planner.draft, Sample(x: sample.x, y: sample.y, pressure: nil))
        }
        predicted = predictedSamples.map { Sample(x: $0.x, y: $0.y, pressure: nil) }
        invalidate()
    }

    /// Finish the stored stroke. Coalesced samples are stored and not invalidated:
    /// the tiles are about to show them. The planner stays until `releaseOverlay`,
    /// so a hold can draw one last frame without the predicted tail.
    func end(coalesced: [InkSample], sample: InkSample) -> Stroke? {
        guard let planner else { return nil }
        for item in coalesced {
            let time = sampleTime(timeStamp: item.time, previous: previousTime)
            previousTime = time
            _ = extendStroke(planner.draft, Sample(x: item.x, y: item.y, pressure: nil))
        }
        let time = sampleTime(timeStamp: sample.time, previous: previousTime)
        previousTime = time
        predicted = []
        isDrawing = false
        return finishStroke(planner.draft, Sample(x: sample.x, y: sample.y, pressure: nil))
    }

    func end(sample: InkSample) -> Stroke? {
        end(coalesced: [], sample: sample)
    }

    /// `drawFinal` paints one frame with no predicted tail (the hold path).
    /// Otherwise the planner is dropped and only the ink's box is cleared.
    func releaseOverlay(drawFinal: Bool) {
        if drawFinal {
            predicted = []
            invalidate()
            return
        }
        planner = nil
        predicted = []
        isDrawing = false
        surface?.setHighlighterCompositing(false)
        surface?.clearInk()
    }

    /// Copy the overlay into the held layer while this planner can still draw it.
    func handOffHeldInk() {
        surface?.handOff { [weak self] context, rect in
            self?.render(in: context, mustCover: rect)
        }
    }

    func cancel() {
        planner = nil
        predicted = []
        isDrawing = false
        pageClip = nil
        surface?.setHighlighterCompositing(false)
        if surface?.hasInk == true {
            surface?.clearInk()
        }
    }

    /// From `WetInkView.draw(_:)`. `mustCover` is the rectangle UIKit may already have cleared.
    func render(in context: CGContext, mustCover: CGRect) {
        guard let planner else {
            context.clear(mustCover)
            return
        }
        let frame = planner.frame(predicted: predicted, mustCover: mustCover)
        counters.addWetTailDraw()
        let points = planner.draft.points
        context.saveGState()
        if let pageClip {
            context.clip(to: pageClip)
        }
        WetInkRenderer.draw(
            frame,
            confirmed: points,
            tool: planner.draft.tool,
            color: planner.draft.color,
            width: planner.draft.width,
            view: planner.view,
            into: context,
            regionFill: nil,
            opaqueOverlay: true
        )
        context.restoreGState()
    }

    private func invalidate() {
        guard let planner, let surface else { return }
        guard let region = planner.peekRegion(predicted: predicted) else { return }
        surface.invalidatePixels(region)
    }
}
