import Foundation

/// Hold-to-shape. Port of `ink/recognize.ts`.

public enum RecognizedKind: String, Equatable, Sendable {
    case line
    case arc
    case circle
    case ellipse
    case rect
    case triangle
    case polygon
    /// SHP-15 (spec §5): a gentle quadratic curve.
    case curve
}

public struct Recognized: Equatable, Sendable {
    public var kind: RecognizedKind
    public var path: [Pt]
    /// A `curve` (SHP-15): its start, t = 0.5 point and end, so a held pen can keep moving the end.
    public var curve: QuadCurve?

    public init(kind: RecognizedKind, path: [Pt], curve: QuadCurve? = nil) {
        self.kind = kind
        self.path = path
        self.curve = curve
    }
}

private let ellipseSegments = 72
private let lineSnapDeg = 4.0
private let axisSnapDeg = 8.0

private func dist(_ a: Pt, _ b: Pt) -> Double {
    hypot(a.x - b.x, a.y - b.y)
}

private func pathLength(_ points: [Pt]) -> Double {
    guard points.count >= 2 else { return 0 }
    var length = 0.0
    for index in 1..<points.count {
        length += dist(points[index - 1], points[index])
    }
    return length
}

/// Evenly spaced points along the stroke, so slow and fast parts count the same.
public func resample(_ pts: [Pt], _ n: Int = 72) -> [Pt] {
    var clean: [Pt] = []
    for (index, point) in pts.enumerated() {
        if index == 0 || dist(point, pts[index - 1]) > 1e-9 { clean.append(point) }
    }
    guard clean.count >= 2 else { return clean }
    let total = pathLength(clean)
    let step = total / Double(n - 1)
    var out = [clean[0]]
    var carry = 0.0
    for index in 1..<clean.count {
        var a = clean[index - 1]
        let b = clean[index]
        var seg = dist(a, b)
        while carry + seg >= step && out.count < n {
            let t = (step - carry) / seg
            let p = Pt(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            out.append(p)
            a = p
            seg = dist(a, b)
            carry = 0
        }
        carry += seg
    }
    while out.count < n { out.append(clean[clean.count - 1]) }
    return out
}

private func bboxDiag(_ pts: [Pt]) -> Double {
    var minX = Double.infinity
    var minY = Double.infinity
    var maxX = -Double.infinity
    var maxY = -Double.infinity
    for point in pts {
        minX = min(minX, point.x)
        minY = min(minY, point.y)
        maxX = max(maxX, point.x)
        maxY = max(maxY, point.y)
    }
    return hypot(maxX - minX, maxY - minY)
}

private func pointToSegment(_ p: Pt, _ a: Pt, _ b: Pt) -> Double {
    let dx = b.x - a.x
    let dy = b.y - a.y
    let len2 = dx * dx + dy * dy
    if len2 < 1e-12 { return dist(p, a) }
    let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
    return hypot(p.x - (a.x + dx * t), p.y - (a.y + dy * t))
}

private func snapAngle(_ angle: Double, _ stepDeg: Double, _ tolDeg: Double) -> Double {
    let step = stepDeg * .pi / 180
    let nearest = jsRound(angle / step) * step
    return abs(angle - nearest) <= (tolDeg * .pi / 180) ? nearest : angle
}

/// A straight line from `a` towards `b`, snapped to 0/45/90° when close.
public func snappedLine(_ a: Pt, _ b: Pt) -> (Pt, Pt) {
    let len = dist(a, b)
    if len < 1e-9 { return (a, b) }
    let angle = snapAngle(atan2(b.y - a.y, b.x - a.x), 45, lineSnapDeg)
    return (a, Pt(x: a.x + cos(angle) * len, y: a.y + sin(angle) * len))
}

private func fitCircle(_ pts: [Pt]) -> (cx: Double, cy: Double, r: Double)? {
    let n = Double(pts.count)
    var mx = 0.0
    var my = 0.0
    for point in pts {
        mx += point.x
        my += point.y
    }
    mx /= n
    my /= n
    var suu = 0.0
    var svv = 0.0
    var suv = 0.0
    var suuu = 0.0
    var svvv = 0.0
    var suvv = 0.0
    var svuu = 0.0
    for point in pts {
        let u = point.x - mx
        let v = point.y - my
        suu += u * u
        svv += v * v
        suv += u * v
        suuu += u * u * u
        svvv += v * v * v
        suvv += u * v * v
        svuu += v * u * u
    }
    let det = suu * svv - suv * suv
    if abs(det) < 1e-9 { return nil }
    let b1 = 0.5 * (suuu + suvv)
    let b2 = 0.5 * (svvv + svuu)
    let uc = (b1 * svv - b2 * suv) / det
    let vc = (suu * b2 - suv * b1) / det
    let r = sqrt(uc * uc + vc * vc + (suu + svv) / n)
    return (mx + uc, my + vc, r)
}

private func recognizeOpen(_ pts: [Pt], _ diag: Double) -> Recognized? {
    let first = pts[0]
    let last = pts[pts.count - 1]
    let chord = dist(first, last)
    var maxDev = 0.0
    for point in pts { maxDev = max(maxDev, pointToSegment(point, first, last)) }
    if chord > 0 && maxDev / chord < 0.07 {
        let line = snappedLine(first, last)
        return Recognized(kind: .line, path: [line.0, line.1])
    }
    guard let circle = fitCircle(pts), circle.r <= diag * 4 else { return nil }
    var err = 0.0
    let centre = Pt(x: circle.cx, y: circle.cy)
    for point in pts { err += abs(dist(point, centre) - circle.r) }
    err /= Double(pts.count)
    if err / circle.r > 0.06 { return nil }
    let angles = pts.map { atan2($0.y - circle.cy, $0.x - circle.cx) }
    var sweep = 0.0
    for index in 1..<angles.count {
        var d = angles[index] - angles[index - 1]
        if d > .pi { d -= .pi * 2 }
        if d < -.pi { d += .pi * 2 }
        sweep += d
    }
    let deg = abs(sweep) * 180 / .pi
    if deg < 25 || deg > 340 { return nil }
    let steps = max(8, Int(jsRound(Double(ellipseSegments) * abs(sweep) / (.pi * 2))))
    var path: [Pt] = []
    if steps >= 0 {
        for i in 0...steps {
            let t = angles[0] + (sweep * Double(i)) / Double(steps)
            path.append(Pt(x: circle.cx + circle.r * cos(t), y: circle.cy + circle.r * sin(t)))
        }
    }
    return Recognized(kind: .arc, path: path)
}

private func simplify(_ pts: [Pt], _ eps: Double) -> [Pt] {
    guard pts.count >= 3 else { return pts }
    var index = -1
    var maxD = 0.0
    let a = pts[0]
    let b = pts[pts.count - 1]
    if pts.count >= 3 {
        for i in 1..<(pts.count - 1) {
            let d = pointToSegment(pts[i], a, b)
            if d > maxD {
                maxD = d
                index = i
            }
        }
    }
    if maxD <= eps { return [a, b] }
    let left = simplify(Array(pts[0...index]), eps)
    let right = simplify(Array(pts[index...]), eps)
    return left.dropLast() + right
}

private func corners(_ pts: [Pt], _ diag: Double) -> [Pt] {
    var cx = 0.0
    var cy = 0.0
    for point in pts {
        cx += point.x
        cy += point.y
    }
    cx /= Double(pts.count)
    cy /= Double(pts.count)
    var start = 0
    var far = -1.0
    for i in 0..<pts.count {
        let d = hypot(pts[i].x - cx, pts[i].y - cy)
        if d > far {
            far = d
            start = i
        }
    }
    var ring = Array(pts[start...]) + Array(pts[..<start])
    ring.append(pts[start])
    let simple = simplify(ring, diag * 0.06)
    var out = Array(simple.dropLast())
    var changed = true
    while changed && out.count > 3 {
        changed = false
        for i in 0..<out.count {
            let prev = out[(i - 1 + out.count) % out.count]
            let next = out[(i + 1) % out.count]
            if pointToSegment(out[i], prev, next) < diag * 0.05 {
                out.remove(at: i)
                changed = true
                break
            }
        }
    }
    return out
}

private func polygonError(_ pts: [Pt], _ poly: [Pt]) -> Double {
    var err = 0.0
    for point in pts {
        var best = Double.infinity
        for i in 0..<poly.count {
            best = min(best, pointToSegment(point, poly[i], poly[(i + 1) % poly.count]))
        }
        err += best
    }
    return err / Double(pts.count)
}

private struct EllipseFit {
    var cx: Double
    var cy: Double
    var rx: Double
    var ry: Double
    var angle: Double
    var error: Double
}

private func ellipseFit(_ pts: [Pt]) -> EllipseFit {
    var cx = 0.0
    var cy = 0.0
    for point in pts {
        cx += point.x
        cy += point.y
    }
    cx /= Double(pts.count)
    cy /= Double(pts.count)
    var sxx = 0.0
    var syy = 0.0
    var sxy = 0.0
    for point in pts {
        let dx = point.x - cx
        let dy = point.y - cy
        sxx += dx * dx
        syy += dy * dy
        sxy += dx * dy
    }
    var angle = 0.5 * atan2(2 * sxy, sxx - syy)
    angle = snapAngle(angle, 90, axisSnapDeg)
    let cosA = cos(angle)
    let sinA = sin(angle)
    var su = 0.0
    var sv = 0.0
    for point in pts {
        let u = (point.x - cx) * cosA + (point.y - cy) * sinA
        let v = -(point.x - cx) * sinA + (point.y - cy) * cosA
        su += u * u
        sv += v * v
    }
    let rx = sqrt((2 * su) / Double(pts.count))
    let ry = sqrt((2 * sv) / Double(pts.count))
    var error = 0.0
    for point in pts {
        let u = (point.x - cx) * cosA + (point.y - cy) * sinA
        let v = -(point.x - cx) * sinA + (point.y - cy) * cosA
        let k = hypot(u / max(rx, 1e-9), v / max(ry, 1e-9))
        error += abs(1 - k) * hypot(u, v) / max(k, 1e-9)
    }
    return EllipseFit(cx: cx, cy: cy, rx: rx, ry: ry, angle: angle, error: error / Double(pts.count))
}

private func ellipsePath(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ angle: Double) -> [Pt] {
    let cosA = cos(angle)
    let sinA = sin(angle)
    var out: [Pt] = []
    for i in 0...ellipseSegments {
        let t = (Double(i) / Double(ellipseSegments)) * .pi * 2
        let u = rx * cos(t)
        let v = ry * sin(t)
        out.append(Pt(x: cx + u * cosA - v * sinA, y: cy + u * sinA + v * cosA))
    }
    return out
}

private func cornerAngleDeg(_ prev: Pt, _ p: Pt, _ next: Pt) -> Double {
    let a = atan2(prev.y - p.y, prev.x - p.x)
    let b = atan2(next.y - p.y, next.x - p.x)
    var d = abs(a - b)
    if d > .pi { d = .pi * 2 - d }
    return d * 180 / .pi
}

private func squareUp(_ quad: [Pt]) -> [Pt] {
    var longest = 0.0
    var angle = 0.0
    for i in 0..<4 {
        let a = quad[i]
        let b = quad[(i + 1) % 4]
        let len = dist(a, b)
        if len > longest {
            longest = len
            angle = atan2(b.y - a.y, b.x - a.x)
        }
    }
    angle = snapAngle(angle, 90, axisSnapDeg)
    let cosA = cos(angle)
    let sinA = sin(angle)
    let us = quad.map { $0.x * cosA + $0.y * sinA }.sorted()
    let vs = quad.map { -$0.x * sinA + $0.y * cosA }.sorted()
    let u0 = (us[0] + us[1]) / 2
    let u1 = (us[2] + us[3]) / 2
    let v0 = (vs[0] + vs[1]) / 2
    let v1 = (vs[2] + vs[3]) / 2
    func back(_ u: Double, _ v: Double) -> Pt {
        Pt(x: u * cosA - v * sinA, y: u * sinA + v * cosA)
    }
    let a = back(u0, v0)
    return [a, back(u1, v0), back(u1, v1), back(u0, v1), a]
}

private func recognizeClosed(_ pts: [Pt], _ diag: Double) -> Recognized? {
    let ellipse = ellipseFit(pts)
    let poly = corners(pts, diag)
    let polyErr = poly.count >= 3 && poly.count <= 5 ? polygonError(pts, poly) : Double.infinity
    let ellErr = ellipse.error
    let tol = diag * 0.045
    if min(polyErr, ellErr) > tol { return nil }
    if ellErr <= polyErr * 0.9 || poly.count > 4 {
        if ellErr > tol { return nil }
        let ratio = min(ellipse.rx, ellipse.ry) / max(ellipse.rx, ellipse.ry)
        if ratio > 0.85 {
            let r = (ellipse.rx + ellipse.ry) / 2
            return Recognized(kind: .circle, path: ellipsePath(ellipse.cx, ellipse.cy, r, r, 0))
        }
        return Recognized(
            kind: .ellipse,
            path: ellipsePath(ellipse.cx, ellipse.cy, ellipse.rx, ellipse.ry, ellipse.angle)
        )
    }
    if poly.count == 3 { return Recognized(kind: .triangle, path: poly + [poly[0]]) }
    let square = poly.indices.allSatisfy { i in
        abs(cornerAngleDeg(poly[(i + 3) % 4], poly[i], poly[(i + 1) % 4]) - 90) < 20
    }
    if square { return Recognized(kind: .rect, path: squareUp(poly)) }
    return Recognized(kind: .polygon, path: poly + [poly[0]])
}

/// Recognise a freehand stroke. Nil when nothing fits, so the ink stays as drawn.
public func recognizeShape(_ raw: [Pt], _ minSize: Double) -> Recognized? {
    guard raw.count >= 2 else { return nil }
    let diag = bboxDiag(raw)
    if diag < minSize { return nil }
    let pts = resample(raw)
    let length = pathLength(pts)
    let gap = dist(pts[0], pts[pts.count - 1])
    // SHP-15 (spec §5): an open stroke (end gap > 30 % of its length) is tried as a gentle
    // quadratic curve before the line check; otherwise the shapes below are unchanged.
    if gap > 0.3 * length, let curve = fitHoldCurve(raw) {
        return Recognized(kind: .curve, path: curvePoints(curve), curve: curve)
    }
    let closed = gap < max(diag * 0.2, length * 0.08) && length > diag * 1.8
    return closed ? recognizeClosed(pts, diag) : recognizeOpen(pts, diag)
}
