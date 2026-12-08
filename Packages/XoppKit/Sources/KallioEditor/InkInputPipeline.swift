import CoreGraphics
import Foundation
import XoppCore
import XoppRender

/// Page-point sample. `time` is milliseconds of uptime, the same clock as `sampleTime`.
public struct InkSample {
    public var x: Double
    public var y: Double
    public var time: Double
    /// Raw stylus pressure, 0…1. Nil for a finger. The pipeline applies the fountain curve.
    public var pressure: Double?
    /// `estimationUpdateIndex` when this sample's force is still an estimate. Predicted samples leave it nil.
    public var estimateIndex: Int?

    public init(x: Double, y: Double, time: Double, pressure: Double? = nil, estimateIndex: Int? = nil) {
        self.x = x
        self.y = y
        self.time = time
        self.pressure = pressure
        self.estimateIndex = estimateIndex
    }
}

/// Frozen at pen-down: `pageView.frame`, `zoomScale`, `contentOffset`, screen scale.
public struct StrokeAnchor {
    public var pageIndex: Int
    public var pageFrame: CGRect
    public var zoom: CGFloat
    public var contentOffset: CGPoint
    public var screenScale: CGFloat
    public var pageWidth: Double
    public var pageHeight: Double

    public init(
        pageIndex: Int,
        pageFrame: CGRect,
        zoom: CGFloat,
        contentOffset: CGPoint,
        screenScale: CGFloat,
        pageWidth: Double,
        pageHeight: Double
    ) {
        self.pageIndex = pageIndex
        self.pageFrame = pageFrame
        self.zoom = zoom
        self.contentOffset = contentOffset
        self.screenScale = screenScale
        self.pageWidth = pageWidth
        self.pageHeight = pageHeight
    }
}

public enum InkGeometry {
    /// Overlay pixels of a page point. `sx` is zoom × screen scale, the tile pixel scale.
    public static func inkView(anchor: StrokeAnchor) -> InkView {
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
    public static func pageClip(anchor: StrokeAnchor) -> CGRect {
        let zoom = max(anchor.zoom, 0.0001)
        let screen = max(anchor.screenScale, 1)
        let x = (anchor.pageFrame.minX * zoom - anchor.contentOffset.x) * screen
        let y = (anchor.pageFrame.minY * zoom - anchor.contentOffset.y) * screen
        let width = anchor.pageFrame.width * zoom * screen
        let height = anchor.pageFrame.height * zoom * screen
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Page point → viewport point. The inverse of `pagePoint`.
    public static func screenPoint(page: CGPoint, anchor: StrokeAnchor) -> CGPoint {
        let zoom = max(anchor.zoom, 0.0001)
        return CGPoint(
            x: (page.x + anchor.pageFrame.minX) * zoom - anchor.contentOffset.x,
            y: (page.y + anchor.pageFrame.minY) * zoom - anchor.contentOffset.y
        )
    }

    /// Viewport point (wet-view space, origin at the top left of the screen) → page point.
    public static func pagePoint(screen: CGPoint, anchor: StrokeAnchor) -> CGPoint {
        let zoom = max(anchor.zoom, 0.0001)
        let x = Double((screen.x + anchor.contentOffset.x) / zoom) - Double(anchor.pageFrame.minX)
        let y = Double((screen.y + anchor.contentOffset.y) / zoom) - Double(anchor.pageFrame.minY)
        return CGPoint(
            x: min(max(0, x), anchor.pageWidth),
            y: min(max(0, y), anchor.pageHeight)
        )
    }
}

/// What a finished pen stroke should do. A squiggle deletes the strokes it crosses and is not kept.
public enum InkFinish {
    case stroke(Stroke)
    case squiggle(Stroke, indexes: [Int])
}

/// The layer under the pen, so a scribble can be checked before it is inserted.
public struct SquiggleCheck {
    public var enabled: Bool
    public var elements: [Element]
    public var measure: TextMeasure

    public init(enabled: Bool, elements: [Element], measure: @escaping TextMeasure) {
        self.enabled = enabled
        self.elements = elements
        self.measure = measure
    }
}

/// Touch samples → `StrokeBuilder` → wet overlay. Predicted samples never enter the draft.
/// Constant width: pressure and the stabiliser are M1e. `draw` is the only place that reads `draft.points`.
public final class InkInputPipeline {
    private weak var surface: WetInkSurface?
    private let counters: PerfCounters
    private struct EstimateSlot {
        var index = 0
        var first = 0
        var count = 0
        var used = false
    }

    private var planner: WetInkPlanner?
    private var predicted: [Sample] = []
    private var previousTime = 0.0
    private var pageClip: CGRect?
    private var stab: Stabilizer?
    private var usePressure = false
    private var estimateSlots = [EstimateSlot](repeating: EstimateSlot(), count: 64)
    /// Next slot to overwrite once all 64 are in use. Corrections normally free a slot first.
    private var nextSlot = 0
    /// Last non-zero fountain factor, so a zero-force sample that is still an estimate keeps its place.
    private var lastFactor = 0.0
    private var usedStabilizer = false
    private var rawPath: [SquigglePoint] = []
    private var rawTimes: [Double] = []
    private var pointTimes: [Double] = []
    public private(set) var pageIndex = 0
    public private(set) var isDrawing = false
    public private(set) var shapeLocked = false
    private var previewing = false

    public init(surface: WetInkSurface, counters: PerfCounters) {
        self.surface = surface
        self.counters = counters
    }

    public func begin(
        pageIndex: Int,
        pageWidth: Double,
        pageHeight: Double,
        tool: DrawingTool,
        color: Rgba,
        width: Double,
        dashes: [Double] = [],
        sample: InkSample,
        view: InkView,
        clip: CGRect? = nil,
        penType: PenType = defaultPenType,
        stabilizer: StabilizerLevel = .off,
        pointer: String = "mouse"
    ) {
        // A fresh backing store on every pen-down is the first-dot cost. Clear only
        // when the overlay still shows ink (a cancelled stroke, or a hold we did not hand off).
        let dirty = surface?.hasInk == true
        planner = nil
        predicted = []
        stab = nil
        isDrawing = false
        shapeLocked = false
        previewing = false
        clearEstimates()
        lastFactor = 0
        rawPath = []
        rawTimes = []
        pointTimes = []
        usedStabilizer = false
        pageClip = clip
        // Read once per stroke. Fountain uses the web curve; ball and highlighter do not.
        usePressure = tool == .pen && penType == .fountain && pointer == "pen"
        if dirty {
            surface?.clearInk()
        }
        guard let surface, surface.canvasWidth > 0, surface.canvasHeight > 0 else { return }
        let curved = factor(for: sample)
        let draft = beginStroke(
            tool,
            color: color,
            width: width,
            sample: Sample(x: sample.x, y: sample.y, pressure: curved),
            options: BeginOptions(pressure: usePressure, dashes: dashes)
        )
        previousTime = sampleTime(timeStamp: sample.time, previous: 0)
        pointTimes = [previousTime]
        recordRaw(sample, time: previousTime)
        stab = makeStabilizer(
            stabilizer,
            pointerType: pointer,
            first: Sample(x: sample.x, y: sample.y, pressure: curved),
            firstTime: sample.time
        )
        if let index = sample.estimateIndex {
            rememberEstimate(index, first: 0, count: 1)
        }
        usedStabilizer = stab != nil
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

    public func move(coalesced: [InkSample], predicted predictedSamples: [InkSample]) {
        guard planner != nil, !shapeLocked, !previewing else { return }
        for sample in coalesced {
            store(sample, recordEstimate: true)
        }
        predicted = predictedTail(predictedSamples)
        invalidate()
    }

    /// A corrected Pencil force. `final` is set once the touch is no longer expecting a force update.
    /// The correction is applied even when the point is already baked: `markStale` redraws that range.
    public func updateEstimatedForce(index: Int, pressure: Double, final: Bool) {
        counters.addEstimateReceived()
        guard let planner, usePressure,
              let slotIndex = estimateSlots.firstIndex(where: { $0.used && $0.index == index }) else { return }
        let slot = estimateSlots[slotIndex]
        let curved = fountainPressure(min(1, max(0, pressure)))
        let z = curved * planner.draft.width
        let total = planner.draft.points.count
        if slot.count <= 0 {
            // This sample stored no point. Do not write onto the next sample's point.
            // A lone first point still thickens, the same rule as `extendStroke`.
            if total == 1, planner.draft.points[0].z < z {
                planner.draft.points[0].z = z
                planner.markStale(from: 0)
                counters.addEstimateApplied()
                invalidate()
            }
            if final { estimateSlots[slotIndex].used = false }
            return
        }
        let end = min(total, slot.first + slot.count)
        let n = end - slot.first
        if n > 0, slot.first >= 0, slot.first < total {
            let startZ = slot.first > 0 ? planner.draft.points[slot.first - 1].z : z
            for offset in 0..<n {
                let t = Double(offset + 1) / Double(n)
                planner.draft.points[slot.first + offset].z = startZ + (z - startZ) * t
            }
            planner.markStale(from: slot.first)
            counters.addEstimateApplied()
            invalidate()
        }
        if final { estimateSlots[slotIndex].used = false }
    }

    /// Finish the stored stroke. Coalesced samples are stored and not invalidated:
    /// the tiles are about to show them. The planner stays until `releaseOverlay`,
    /// so a hold can draw one last frame without the predicted tail.
    public func end(coalesced: [InkSample], sample: InkSample, squiggle: SquiggleCheck? = nil) -> InkFinish? {
        guard let planner else { return nil }
        if shapeLocked || previewing {
            predicted = []
            isDrawing = false
            shapeLocked = false
            previewing = false
            let stroke = finishStroke(planner.draft, nil)
            stab = nil
            usedStabilizer = false
            clearEstimates()
            return .stroke(stroke)
        }
        for item in coalesced {
            store(item, recordEstimate: false)
        }
        let curved = factor(for: sample)
        let release = Sample(x: sample.x, y: sample.y, pressure: curved)
        let releaseTime = sampleTime(timeStamp: sample.time, previous: previousTime)
        recordRaw(sample, time: releaseTime)
        if let stab {
            let added = stabilizeEnd(planner.draft, stab, release)
            if added > 0 {
                pointTimes.append(contentsOf: Array(repeating: releaseTime, count: added))
            }
        }
        predicted = []
        isDrawing = false
        let stroke = finishStroke(planner.draft, release)
        let stabilized = usedStabilizer
        let raw = rawPath
        let rawClock = rawTimes
        var clocks = pointTimes
        self.stab = nil
        usedStabilizer = false
        clearEstimates()
        while clocks.count < stroke.points.count {
            clocks.append(releaseTime)
        }
        if let squiggle, squiggle.enabled, planner.draft.tool == .pen, stroke.points.count >= 2 {
            let scribble: [SquigglePoint]
            let times: [Double]
            if stabilized, raw.count >= 2 {
                scribble = raw
                times = rawClock
            } else {
                scribble = stroke.points.map { SquigglePoint(x: $0.x, y: $0.y) }
                times = clocks
            }
            if let hits = squiggleTargets(scribble, squiggle.elements, measure: squiggle.measure, times: times),
               !hits.isEmpty {
                return .squiggle(stroke, indexes: hits)
            }
        }
        return .stroke(stroke)
    }

    public func end(sample: InkSample, squiggle: SquiggleCheck? = nil) -> InkFinish? {
        end(coalesced: [], sample: sample, squiggle: squiggle)
    }

    /// `drawFinal` paints one frame with no predicted tail (the hold path).
    /// Otherwise the planner is dropped and only the ink's box is cleared.
    public func releaseOverlay(drawFinal: Bool) {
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
    public func handOffHeldInk() {
        surface?.handOff { [weak self] context, rect in
            self?.render(in: context, mustCover: rect)
        }
    }

    /// Points the recogniser should see: the stored stroke, plus the real pen when the stabiliser trails it.
    public func recognitionPoints() -> [Pt] {
        guard let planner else { return [] }
        var points = planner.draft.points.map { Pt(x: $0.x, y: $0.y) }
        if let stab {
            let raw = Pt(x: stab.raw.x, y: stab.raw.y)
            if let last = points.last, hypot(raw.x - last.x, raw.y - last.y) > 1e-6 {
                points.append(raw)
            } else if points.isEmpty {
                points.append(raw)
            }
        }
        return points
    }

    /// Replace the wet stroke with a recognised shape. Every point is unpressured, so the save has one width.
    public func lockToPath(_ path: [Pt]) {
        guard let planner, path.count >= 2 else { return }
        shapeLocked = true
        predicted = []
        planner.draft.points = path.map { StrokePoint(x: $0.x, y: $0.y, z: noPressure) }
        planner.reset()
        surface?.clearInk()
        invalidate()
    }

    /// A shape-tool preview. It is not the freehand draft, and pen-up commits the caller's stroke.
    public func showPreview(_ stroke: Stroke, pageWidth: Double, pageHeight: Double, view: InkView, clip: CGRect?) {
        guard let surface, surface.canvasWidth > 0, surface.canvasHeight > 0, stroke.points.count >= 2 else { return }
        let tool: DrawingTool = stroke.tool == "highlighter" ? .highlighter : .pen
        let draft = StrokeDraft(
            tool: tool,
            color: stroke.color,
            width: stroke.width,
            hasPressure: false,
            points: stroke.points,
            dashes: stroke.dashes
        )
        let planner = WetInkPlanner(
            canvasWidth: surface.canvasWidth,
            canvasHeight: surface.canvasHeight,
            pageWidth: pageWidth,
            pageHeight: pageHeight,
            draft: draft,
            view: view
        )
        planner.reset()
        self.planner = planner
        pageClip = clip
        predicted = []
        previewing = true
        shapeLocked = false
        isDrawing = true
        surface.setHighlighterCompositing(tool == .highlighter)
        surface.clearInk()
        invalidate()
    }

    public func cancel() {
        planner = nil
        predicted = []
        stab = nil
        isDrawing = false
        shapeLocked = false
        previewing = false
        usedStabilizer = false
        rawPath = []
        rawTimes = []
        pointTimes = []
        pageClip = nil
        clearEstimates()
        surface?.setHighlighterCompositing(false)
        if surface?.hasInk == true {
            surface?.clearInk()
        }
    }

    /// From the overlay view's draw pass. `mustCover` is the rectangle the system may already have cleared.
    public func render(in context: CGContext, mustCover: CGRect) {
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
            dashes: planner.draft.dashes,
            view: planner.view,
            into: context,
            regionFill: nil,
            opaqueOverlay: true
        )
        context.restoreGState()
    }

    /// Fountain factor, or nil when this stroke ignores pressure.
    /// A real zero stays zero (the pen is lifting). A zero that is still an estimate keeps the
    /// last real factor, or `fountainMin`, so the point is stored and the update can set the width.
    private func factor(for sample: InkSample) -> Double? {
        guard usePressure, let pressure = sample.pressure, pressure.isFinite else { return nil }
        if pressure <= 0 {
            if sample.estimateIndex != nil {
                return lastFactor > 0 ? lastFactor : fountainMin
            }
            return 0
        }
        let curved = fountainPressure(min(1, pressure))
        lastFactor = curved
        return curved
    }

    /// A zero-pressure sample is the pen lifting. It is not part of the scribble the squiggle test sees.
    private func recordRaw(_ sample: InkSample, time: Double) {
        if let pressure = sample.pressure, pressure == 0 { return }
        rawPath.append(SquigglePoint(x: sample.x, y: sample.y))
        rawTimes.append(time)
    }

    private func store(_ sample: InkSample, recordEstimate: Bool) {
        guard let planner else { return }
        let time = sampleTime(timeStamp: sample.time, previous: previousTime)
        previousTime = time
        recordRaw(sample, time: time)
        let curved = factor(for: sample)
        let raw = Sample(x: sample.x, y: sample.y, pressure: curved)
        let smoothed: Sample
        if let stab {
            guard let pushed = stab.push(raw, time: time) else { return }
            smoothed = pushed
        } else {
            smoothed = raw
        }
        let before = planner.draft.points.count
        _ = extendStroke(planner.draft, smoothed)
        let added = planner.draft.points.count - before
        if added > 0 {
            pointTimes.append(contentsOf: Array(repeating: time, count: added))
        }
        if recordEstimate, let index = sample.estimateIndex {
            rememberEstimate(index, first: before, count: added)
        }
    }

    /// Stabilised points are already in the draft. The tail is the real nib, then predicted samples raw.
    /// Smoothing the prediction pulls it back behind the nib (Strong does this by a wide margin).
    private func predictedTail(_ samples: [InkSample]) -> [Sample] {
        let mapped = samples.map { Sample(x: $0.x, y: $0.y, pressure: factor(for: $0)) }
        guard let stab else { return mapped }
        let tail = [stab.raw] + mapped
        noteTailReversals(tail)
        return tail
    }

    /// A predicted point behind the nib, opposite the stroke's direction, is the doubled-back tail.
    private func noteTailReversals(_ tail: [Sample]) {
        guard tail.count >= 2, let points = planner?.draft.points, let last = points.last else { return }
        let nib = tail[0]
        var dx = nib.x - last.x
        var dy = nib.y - last.y
        if dx * dx + dy * dy < 1, points.count >= 2 {
            let previous = points[points.count - 2]
            dx = last.x - previous.x
            dy = last.y - previous.y
        }
        guard dx * dx + dy * dy > 1 else { return }
        for sample in tail.dropFirst() {
            let along = (sample.x - nib.x) * dx + (sample.y - nib.y) * dy
            if along < -1 {
                counters.addWetTailReversal()
            }
        }
    }

    private func rememberEstimate(_ index: Int, first: Int, count: Int) {
        if let slot = estimateSlots.firstIndex(where: { $0.used && $0.index == index }) {
            estimateSlots[slot].first = first
            estimateSlots[slot].count = count
            return
        }
        let slot: Int
        if let free = estimateSlots.firstIndex(where: { !$0.used }) {
            slot = free
        } else {
            slot = nextSlot % estimateSlots.count
            nextSlot = slot + 1
        }
        estimateSlots[slot] = EstimateSlot(index: index, first: first, count: count, used: true)
        counters.addEstimateRemembered()
    }

    private func clearEstimates() {
        for slot in estimateSlots.indices {
            estimateSlots[slot].used = false
        }
        nextSlot = 0
    }

    private func invalidate() {
        guard let planner, let surface else { return }
        guard let region = planner.peekRegion(predicted: predicted) else { return }
        surface.invalidatePixels(region)
    }
}
