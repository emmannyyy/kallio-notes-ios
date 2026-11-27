import CoreGraphics
import XoppCore

/// Page points → overlay pixels: `px = (pt - x) * sx`.
public struct InkView: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var sx: Double
    public var sy: Double

    public init(x: Double, y: Double, sx: Double, sy: Double) {
        self.x = x
        self.y = y
        self.sx = sx
        self.sy = sy
    }
}

/// What one wet frame redraws. `tail` is only the live end (plus predicted samples).
/// `runs` are index ranges into the draft's confirmed points. Nothing here keeps the draft's storage.
public struct WetFrame: Sendable {
    public var region: CGRect?
    public var tail: [StrokePoint]
    public var runs: [Range<Int>]
    public var touchedPoints: Int
    public var tailDashPhase: Double
    public var runDashPhases: [Double]

    public init(
        region: CGRect?,
        tail: [StrokePoint],
        runs: [Range<Int>],
        touchedPoints: Int,
        tailDashPhase: Double = 0,
        runDashPhases: [Double] = []
    ) {
        self.region = region
        self.tail = tail
        self.runs = runs
        self.touchedPoints = touchedPoints
        self.tailDashPhase = tailDashPhase
        self.runDashPhases = runDashPhases
    }
}

/// The live stroke, planned with constant work per frame. Port of `ink/wetInk.ts`.
///
/// Predicted samples are extended on a copy of the tail and never written into `draft.points`.
/// The planner does not keep a `Stroke` of the growing point list: the next sample would
/// otherwise copy every point (copy-on-write).
public final class WetInkPlanner {
    public static let tailK = 3

    public let draft: StrokeDraft
    public let view: InkView
    public let canvasWidth: Int
    public let canvasHeight: Int
    public private(set) var tailDraws = 0
    public private(set) var fullRedraws = 0

    /// First confirmed point whose pixels may still change.
    private var baked = 0
    /// Points before this index are already baked into the overlay. An estimated-force
    /// correction is applied only when it still lands in the tail.
    public var bakedIndex: Int { baked }

    /// The points from `index` on may change (a corrected pressure). The next frame redraws them.
    public func markStale(from index: Int) {
        guard !draft.points.isEmpty else { return }
        let from = max(0, min(index, draft.points.count - 1))
        baked = min(baked, from)
        stale = union(stale, box(of: draft.points, from: from))
    }
    /// Device-pixel box of the pixels that are not final yet, before snapping.
    private var stale: CGRect?
    /// Cumulative arc length from `draft.points[0]` for dashed wet strokes.
    private var cumLengths: [Double] = []

    public init(
        canvasWidth: Int,
        canvasHeight: Int,
        pageWidth: Double,
        pageHeight: Double,
        draft: StrokeDraft,
        view: InkView? = nil
    ) {
        self.canvasWidth = canvasWidth
        self.canvasHeight = canvasHeight
        self.draft = draft
        if let view {
            self.view = view
        } else {
            let sx = pageWidth > 0 ? Double(canvasWidth) / pageWidth : 1
            let sy = pageHeight > 0 ? Double(canvasHeight) / pageHeight : 1
            self.view = InkView(x: 0, y: 0, sx: sx, sy: sy)
        }
    }

    /// Call after a full overlay repaint. Every point is stale once more.
    public func reset() {
        baked = 0
        cumLengths.removeAll(keepingCapacity: true)
        stale = box(of: draft.points, from: 0)
        fullRedraws += 1
    }

    /// The rectangle a touch handler should invalidate. Does not advance `baked` or `stale`:
    /// `frame` is what commits the plan, and it runs once, from inside `draw`.
    public func peekRegion(predicted: [Sample]) -> CGRect? {
        forecast(predicted: predicted).region
    }

    /// Plan the new confirmed points and the predicted tail.
    /// `mustCover` is a rectangle UIKit may already have cleared (often larger than the peek).
    /// It is unioned into the region before the crossing runs are chosen.
    /// State moves forward here, when the frame is planned for a draw, not when it is peeked.
    public func frame(predicted: [Sample], mustCover: CGRect? = nil) -> WetFrame {
        let points = draft.points
        let count = points.count
        let planned = forecast(predicted: predicted)
        baked = planned.nextBaked
        stale = planned.nextStale
        let region = snap(union(planned.region, mustCover))
        guard count > 0, canvasWidth > 0, canvasHeight > 0, let region else {
            return WetFrame(region: nil, tail: planned.tail, runs: [], touchedPoints: 0)
        }

        let tailStart = planned.tailStart
        let padding = pad
        var runs: [Range<Int>] = []
        var touched = planned.tail.count >= 2 ? planned.tail.count : 0
        var runStart: Int?
        var runEnd = 0
        func flush() {
            guard let startIndex = runStart else { return }
            let from = max(0, startIndex - 1)
            let through = min(runEnd + 1, tailStart)
            if through > from {
                let range = from..<(through + 1)
                if range.count >= 2 {
                    runs.append(range)
                    touched += range.count
                }
            }
            runStart = nil
        }
        if tailStart > 0 {
            for index in 0..<tailStart where index + 1 < count {
                let start = points[index]
                let end = points[index + 1]
                let minX = (min(start.x, end.x) - view.x) * view.sx - padding
                let maxX = (max(start.x, end.x) - view.x) * view.sx + padding
                let minY = (min(start.y, end.y) - view.y) * view.sy - padding
                let maxY = (max(start.y, end.y) - view.y) * view.sy + padding
                let misses = maxX < region.minX || minX > region.maxX || maxY < region.minY || minY > region.maxY
                if misses {
                    flush()
                    continue
                }
                if runStart == nil || runEnd < index {
                    flush()
                    runStart = index
                    runEnd = index + 1
                } else {
                    runEnd = index + 1
                }
            }
        }
        flush()
        tailDraws += 1
        var tailPhase = 0.0
        var runPhases: [Double] = []
        if !draft.dashes.isEmpty {
            syncCumLengths(for: points)
            if tailStart < cumLengths.count {
                tailPhase = cumLengths[tailStart]
            }
            runPhases.reserveCapacity(runs.count)
            for run in runs {
                runPhases.append(run.lowerBound < cumLengths.count ? cumLengths[run.lowerBound] : 0)
            }
        }
        return WetFrame(
            region: region,
            tail: planned.tail,
            runs: runs,
            touchedPoints: touched,
            tailDashPhase: tailPhase,
            runDashPhases: runPhases
        )
    }

    private func syncCumLengths(for points: [StrokePoint]) {
        if points.isEmpty {
            cumLengths.removeAll(keepingCapacity: true)
            return
        }
        if cumLengths.count > points.count {
            cumLengths.removeAll(keepingCapacity: true)
        }
        if cumLengths.isEmpty {
            cumLengths.append(0)
        }
        while cumLengths.count < points.count {
            let index = cumLengths.count
            let prev = points[index - 1]
            let cur = points[index]
            cumLengths.append(cumLengths[index - 1] + hypot(cur.x - prev.x, cur.y - prev.y))
        }
    }

    private struct Forecast {
        var tail: [StrokePoint]
        var region: CGRect?
        var tailStart: Int
        var nextBaked: Int
        var nextStale: CGRect?
    }

    /// Tail, dirty rectangle and the baked index this frame would commit. Reads only.
    private func forecast(predicted: [Sample]) -> Forecast {
        let points = draft.points
        let count = points.count
        guard count > 0, canvasWidth > 0, canvasHeight > 0 else {
            return Forecast(tail: [], region: nil, tailStart: 0, nextBaked: baked, nextStale: stale)
        }
        let tailStart = max(0, baked - 1)
        var tail: [StrokePoint] = []
        tail.reserveCapacity(count - tailStart + predicted.count + 1)
        if tailStart < count {
            tail.append(contentsOf: points[tailStart..<count])
        }
        if !predicted.isEmpty && !tail.isEmpty {
            let scratch = StrokeDraft(
                tool: draft.tool,
                color: draft.color,
                width: draft.width,
                hasPressure: draft.hasPressure,
                points: tail,
                dashes: draft.dashes
            )
            // Drop our reference first so `extendStroke` mutates the scratch buffer in place
            // instead of copying the whole tail on the first predicted sample.
            tail = []
            for sample in predicted {
                _ = extendStroke(scratch, sample)
            }
            tail = scratch.points
        }
        if tail.count == 1 {
            tail.append(tail[0])
        }
        let nextBaked = max(0, count - 1 - Self.tailK)
        return Forecast(
            tail: tail,
            region: snap(union(stale, box(of: tail, from: 0))),
            tailStart: tailStart,
            nextBaked: nextBaked,
            nextStale: box(of: tail, from: nextBaked - tailStart)
        )
    }

    /// Half the widest the stroke can get, in device pixels, plus 2.
    private var pad: Double {
        let widest = draft.hasPressure ? draft.width * fountainMax : draft.width
        return (widest / 2) * max(view.sx, view.sy) + 2
    }

    private func box(of points: [StrokePoint], from: Int) -> CGRect? {
        let start = max(0, from)
        guard start < points.count else { return nil }
        var minX = (points[start].x - view.x) * view.sx
        var minY = (points[start].y - view.y) * view.sy
        var maxX = minX
        var maxY = minY
        if start + 1 < points.count {
            for point in points[(start + 1)...] {
                let x = (point.x - view.x) * view.sx
                let y = (point.y - view.y) * view.sy
                if x < minX { minX = x }
                if y < minY { minY = y }
                if x > maxX { maxX = x }
                if y > maxY { maxY = y }
            }
        }
        let padding = pad
        return CGRect(x: minX - padding, y: minY - padding, width: (maxX - minX) + padding * 2, height: (maxY - minY) + padding * 2)
    }

    private func union(_ a: CGRect?, _ b: CGRect?) -> CGRect? {
        guard let a else { return b }
        guard let b else { return a }
        let minX = min(a.minX, b.minX)
        let minY = min(a.minY, b.minY)
        let maxX = max(a.maxX, b.maxX)
        let maxY = max(a.maxY, b.maxY)
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Whole device pixels inside the canvas.
    private func snap(_ box: CGRect?) -> CGRect? {
        guard let box else { return nil }
        let minX = max(0, floor(box.minX))
        let minY = max(0, floor(box.minY))
        let maxX = min(Double(canvasWidth), ceil(box.maxX))
        let maxY = min(Double(canvasHeight), ceil(box.maxY))
        guard maxX > minX, maxY > minY else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
