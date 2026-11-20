import Foundation

/// Even-odd ray cast. Points on a horizontal edge follow the usual half-open rule.
public func pointInPolygon(_ x: Double, _ y: Double, _ poly: [Pt]) -> Bool {
    guard poly.count >= 3 else { return false }
    var inside = false
    var j = poly.count - 1
    for i in 0..<poly.count {
        let pi = poly[i]
        let pj = poly[j]
        let crosses = (pi.y > y) != (pj.y > y)
        if crosses {
            let xAt = ((pj.x - pi.x) * (y - pi.y)) / (pj.y - pi.y) + pi.x
            if x < xAt { inside.toggle() }
        }
        j = i
    }
    return inside
}

private func cross(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> Double {
    ax * by - ay * bx
}

private func segmentsIntersect(_ a: Pt, _ b: Pt, _ c: Pt, _ d: Pt) -> Bool {
    let rx = b.x - a.x
    let ry = b.y - a.y
    let sx = d.x - c.x
    let sy = d.y - c.y
    let denom = cross(rx, ry, sx, sy)
    let qpx = c.x - a.x
    let qpy = c.y - a.y
    if abs(denom) < 1e-12 { return false }
    let t = cross(qpx, qpy, sx, sy) / denom
    let u = cross(qpx, qpy, rx, ry) / denom
    return t >= 0 && t <= 1 && u >= 0 && u <= 1
}

private func boxCorners(_ box: Box) -> [Pt] {
    [
        Pt(x: box.minX, y: box.minY),
        Pt(x: box.maxX, y: box.minY),
        Pt(x: box.maxX, y: box.maxY),
        Pt(x: box.minX, y: box.maxY),
    ]
}

private let boxEdges: [(Int, Int)] = [(0, 1), (1, 2), (2, 3), (3, 0)]

/// True when the box overlaps the polygon, including a box fully inside or a lasso crossing it.
public func boxHitsPolygon(_ box: Box, _ poly: [Pt]) -> Bool {
    guard poly.count >= 3 else { return false }
    let corners = boxCorners(box)
    if corners.contains(where: { pointInPolygon($0.x, $0.y, poly) }) { return true }
    if poly.contains(where: { boxContains(box, $0.x, $0.y) }) { return true }
    for i in 0..<poly.count {
        let a = poly[i]
        let b = poly[(i + 1) % poly.count]
        for edge in boxEdges where segmentsIntersect(a, b, corners[edge.0], corners[edge.1]) {
            return true
        }
    }
    return false
}

private func segmentHitsBox(_ a: Pt, _ b: Pt, _ box: Box) -> Bool {
    if boxContains(box, a.x, a.y) || boxContains(box, b.x, b.y) { return true }
    let corners = boxCorners(box)
    return boxEdges.contains { segmentsIntersect(a, b, corners[$0.0], corners[$0.1]) }
}

#if DEBUG
/// How many stroke points a hit test walked. A box miss leaves this alone.
var hitPointWalks = 0
#endif

private func strokeHitsRect(_ stroke: Stroke, _ rect: Box) -> Bool {
    guard let b = stroke.bounds else { return false }
    let grown = expandBox(rect, strokeHalfWidth(stroke))
    if b.maxX < grown.minX || b.minX > grown.maxX || b.maxY < grown.minY || b.minY > grown.maxY { return false }
    let points = stroke.points
    #if DEBUG
    hitPointWalks += points.count
    #endif
    for index in 0..<points.count {
        let point = points[index]
        if boxContains(grown, point.x, point.y) { return true }
        if index > 0 {
            let previous = points[index - 1]
            if segmentHitsBox(Pt(x: previous.x, y: previous.y), Pt(x: point.x, y: point.y), grown) {
                return true
            }
        }
    }
    return false
}

private func strokeHitsLasso(_ stroke: Stroke, _ poly: [Pt]) -> Bool {
    let points = stroke.points
    #if DEBUG
    hitPointWalks += points.count
    #endif
    for index in 0..<points.count {
        let point = points[index]
        if pointInPolygon(point.x, point.y, poly) { return true }
        if index == 0 { continue }
        let previous = points[index - 1]
        let a = Pt(x: previous.x, y: previous.y)
        let b = Pt(x: point.x, y: point.y)
        for k in 0..<poly.count where segmentsIntersect(a, b, poly[k], poly[(k + 1) % poly.count]) {
            return true
        }
    }
    return false
}

public func elementHitsRect(
    _ element: Element,
    _ rect: Box,
    measure: TextMeasure,
    imageSize: ImageMeasure? = nil
) -> Bool {
    if rect.maxX < rect.minX || rect.maxY < rect.minY { return false }
    if case .stroke(let stroke) = element { return strokeHitsRect(stroke, rect) }
    guard let box = elementBox(element, measure: measure, imageSize: imageSize) else { return false }
    return boxesIntersect(box, rect)
}

func elementHitsLasso(
    _ element: Element,
    _ poly: [Pt],
    polyBox: Box,
    measure: TextMeasure,
    imageSize: ImageMeasure? = nil
) -> Bool {
    guard poly.count >= 3 else { return false }
    guard let box = elementBox(element, measure: measure, imageSize: imageSize),
          boxesIntersect(box, polyBox) else { return false }
    if case .stroke(let stroke) = element, strokeHitsLasso(stroke, poly) { return true }
    return boxHitsPolygon(box, poly)
}

public func elementHitsLasso(
    _ element: Element,
    _ poly: [Pt],
    measure: TextMeasure,
    imageSize: ImageMeasure? = nil
) -> Bool {
    guard let polyBox = aabbOf(poly) else { return false }
    return elementHitsLasso(element, poly, polyBox: polyBox, measure: measure, imageSize: imageSize)
}

/// Topmost element on the layer whose box contains the point. `-1` when nothing does.
public func hitTest(
    _ elements: [Element],
    _ x: Double,
    _ y: Double,
    measure: TextMeasure,
    slop: Double = 0,
    imageSize: ImageMeasure? = nil
) -> Int {
    let spot = Box(minX: x, minY: y, maxX: x, maxY: y)
    for index in stride(from: elements.count - 1, through: 0, by: -1) {
        let element = elements[index]
        if let box = elementBox(element, measure: measure, imageSize: imageSize),
           boxContains(expandBox(box, slop), x, y) {
            return index
        }
        if case .stroke(let stroke) = element, strokeHitsRect(stroke, spot) { return index }
    }
    return -1
}

public func indexesInRect(
    _ elements: [Element],
    _ rect: Box,
    measure: TextMeasure,
    imageSize: ImageMeasure? = nil
) -> [Int] {
    elements.indices.filter { elementHitsRect(elements[$0], rect, measure: measure, imageSize: imageSize) }
}

public func indexesInLasso(
    _ elements: [Element],
    _ poly: [Pt],
    measure: TextMeasure,
    imageSize: ImageMeasure? = nil
) -> [Int] {
    guard let polyBox = aabbOf(poly) else { return [] }
    return elements.indices.filter {
        elementHitsLasso(elements[$0], poly, polyBox: polyBox, measure: measure, imageSize: imageSize)
    }
}

/// What a tap with the select tool picks. Strokes count only near their ink.
public func tapTarget(
    _ elements: [Element],
    _ x: Double,
    _ y: Double,
    measure: TextMeasure,
    slop: Double = 0,
    imageSize: ImageMeasure? = nil
) -> Int {
    let spot = Box(minX: x - slop, minY: y - slop, maxX: x + slop, maxY: y + slop)
    for index in stride(from: elements.count - 1, through: 0, by: -1) {
        let element = elements[index]
        if case .stroke(let stroke) = element {
            if strokeHitsRect(stroke, spot) { return index }
            continue
        }
        if let box = elementBox(element, measure: measure, imageSize: imageSize),
           boxContains(expandBox(box, slop), x, y) {
            return index
        }
    }
    return -1
}
