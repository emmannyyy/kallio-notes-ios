import Foundation

/// Port of XournalPad `HeuristicScribbleClassifier` (`ink/squiggle.ts`).
/// "mmm", "www" and a zigzag underline stay ink.

public struct SquigglePoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

private let minSquigglePoints = 16
/// Base time budget; long scratch-outs get 250 ms per extra pass.
public let squiggleMaxMs = 1500.0
private let msPerPass = 250.0

private func squiggleBounds(_ points: [SquigglePoint]) -> Box {
    var minX = Double.infinity
    var minY = Double.infinity
    var maxX = -Double.infinity
    var maxY = -Double.infinity
    for point in points {
        minX = min(minX, point.x)
        minY = min(minY, point.y)
        maxX = max(maxX, point.x)
        maxY = max(maxY, point.y)
    }
    return Box(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
}

private func pathLength(_ points: [SquigglePoint]) -> Double {
    var length = 0.0
    if points.count < 2 { return 0 }
    for index in 1..<points.count {
        length += hypot(points[index].x - points[index - 1].x, points[index].y - points[index - 1].y)
    }
    return length
}

private enum SquiggleAxis {
    case x
    case y
}

private func axisValue(_ point: SquigglePoint, _ axis: SquiggleAxis) -> Double {
    switch axis {
    case .x: return point.x
    case .y: return point.y
    }
}

/// Direction reversals along one axis with hysteresis.
private func reversals(_ points: [SquigglePoint], _ axis: SquiggleAxis, _ deadband: Double) -> Int {
    let start = axisValue(points[0], axis)
    var count = 0
    var dir = 0
    var hi = start
    var lo = start
    for point in points {
        let value = axisValue(point, axis)
        if dir == 0 {
            hi = max(hi, value)
            lo = min(lo, value)
            if hi - start >= deadband {
                dir = 1
                lo = value
            } else if start - lo >= deadband {
                dir = -1
                hi = value
            }
        } else if dir == 1 {
            hi = max(hi, value)
            if value <= hi - deadband {
                count += 1
                dir = -1
                lo = value
            }
        } else {
            lo = min(lo, value)
            if value >= lo + deadband {
                count += 1
                dir = 1
                hi = value
            }
        }
    }
    return count
}

public func isSquiggle(_ points: [SquigglePoint], times: [Double]? = nil) -> Bool {
    guard points.count >= minSquigglePoints else { return false }
    let box = squiggleBounds(points)
    let w = box.maxX - box.minX
    let h = box.maxY - box.minY
    let length = pathLength(points)
    let axes: [(rev: Int, span: Double, drift: Double)] = [
        (reversals(points, .x, max(2, w * 0.3)), w, h),
        (reversals(points, .y, max(2, h * 0.3)), h, w),
    ]
    let elapsed: Double
    if let times, times.count >= 2 {
        elapsed = times[times.count - 1] - times[0]
    } else {
        elapsed = 0
    }
    for axis in axes {
        if axis.span < 8 { continue }
        if elapsed > max(squiggleMaxMs, Double(axis.rev + 1) * msPerPass) { continue }
        if length / axis.span < 3.5 { continue }
        if axis.rev >= 4 && axis.drift <= axis.span * 1.0 { return true }
        if axis.rev >= 6 && axis.drift <= axis.span * 2 { return true }
        if axis.rev >= 10 && axis.drift <= axis.span * 4 { return true }
    }
    return false
}

private func crosses(_ points: [SquigglePoint], _ element: Element, _ box: Box) -> Bool {
    let pad = 3.0
    if case .stroke(let stroke) = element {
        let half = stroke.width / 2 + pad
        return points.contains { strokeHitsEraser(stroke, $0.x, $0.y, half) }
    }
    return points.contains {
        $0.x >= box.minX - pad && $0.x <= box.maxX + pad && $0.y >= box.minY - pad && $0.y <= box.maxY + pad
    }
}

/// Indexes to delete, or nil when the stroke should be kept as ink.
public func squiggleTargets(
    _ points: [SquigglePoint],
    _ elements: [Element],
    measure: TextMeasure,
    times: [Double]? = nil
) -> [Int]? {
    guard isSquiggle(points, times: times) else { return nil }
    var hits: [Int] = []
    for (index, element) in elements.enumerated() {
        guard let box = elementBox(element, measure: measure) else { continue }
        if crosses(points, element, box) { hits.append(index) }
    }
    return hits.isEmpty ? nil : hits
}
