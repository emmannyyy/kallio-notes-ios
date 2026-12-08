import Foundation

/// Shape edit handles (catalogue SHP-12..17, contract: kallio-qa `specs/shape-edit-handles.md`).
///
/// Port of the web reference `src/ink/shapeEdit.ts` (kallio-notes-web PR #76), function by
/// function, with the same constants, so a file edited in one app behaves the same in the others.
/// Pure geometry, no UIKit. It covers
///
/// - reading a stroke as an editable shape: the `kshape` hint first (§1.1), else detection
///   from the points (§1.2), including both arrow point orders (desktop `S,T,w1,T,w2,T` and
///   web `S,T,h1,T,h2`);
/// - the handles each shape shows (§3) and what dragging one does, with snapping (§4);
/// - turning a shape back into stroke points (the same samplers the drawing tools use);
/// - the quadratic "curve" (§3.4) and the hold-to-snap curve check (§5).
///
/// All coordinates are page points. Screen-size tolerances (8 pt alignment, 4 pt straighten)
/// are divided by `zoom` (screen points per page point) so they feel the same at every zoom.

/// The `kshape` attribute values (§1.1). Anything else is ignored and detection is used.
public enum KShape: String, CaseIterable, Sendable {
    case line
    case arrow
    case darrow
    case poly
    case ellipse
    case curve
}

/// A quadratic Bézier through p0, m (its t = 0.5 point) and p2.
public struct QuadCurve: Equatable, Sendable {
    public var p0: Pt
    public var m: Pt
    public var p2: Pt

    public init(p0: Pt, m: Pt, p2: Pt) {
        self.p0 = p0
        self.m = m
        self.p2 = p2
    }
}

/// An arrow (`double == false`) or double arrow read from its points.
public struct ArrowShape: Equatable, Sendable {
    public var double: Bool
    public var tail: Pt
    public var tip: Pt
    /// Head length and half opening angle (radians) at the tip, measured from the wings.
    public var head: Double
    public var alpha: Double
    /// Double arrows: the same at the tail.
    public var tailHead: Double
    public var tailAlpha: Double

    public init(double: Bool, tail: Pt, tip: Pt, head: Double, alpha: Double, tailHead: Double, tailAlpha: Double) {
        self.double = double
        self.tail = tail
        self.tip = tip
        self.head = head
        self.alpha = alpha
        self.tailHead = tailHead
        self.tailAlpha = tailAlpha
    }
}

/// Ellipse centre, semi-axes along e1 = (cos θ, sin θ) and e2 = (−sin θ, cos θ), and θ.
public struct ShapeEllipseFit: Equatable, Sendable {
    public var cx: Double
    public var cy: Double
    public var rx: Double
    public var ry: Double
    public var theta: Double

    public init(cx: Double, cy: Double, rx: Double, ry: Double, theta: Double) {
        self.cx = cx
        self.cy = cy
        self.rx = rx
        self.ry = ry
        self.theta = theta
    }
}

/// An ellipse shape: its fit plus the number of distinct samples (the stored stroke has
/// count + 1 points: it repeats the first).
public struct EllipseShape: Equatable, Sendable {
    public var fit: ShapeEllipseFit
    public var count: Int

    public init(fit: ShapeEllipseFit, count: Int) {
        self.fit = fit
        self.count = count
    }
}

/// A stroke read as an editable shape. `kind` is also the `kshape` hint it saves with.
public enum EditableShape: Equatable, Sendable {
    case line(a: Pt, b: Pt)
    case arrow(ArrowShape)
    /// Every stored point, as stored. A closed polygon repeats its first point at the end.
    case poly(points: [Pt], closed: Bool)
    case ellipse(EllipseShape)
    case curve(QuadCurve)

    public var kind: KShape {
        switch self {
        case .line: return .line
        case .arrow(let arrow): return arrow.double ? .darrow : .arrow
        case .poly: return .poly
        case .ellipse: return .ellipse
        case .curve: return .curve
        }
    }
}

public enum HandleRole: String, Sendable {
    case vertex
    case endpoint
    case axis
    case bend
}

/// A draggable handle. `id` is stable for a shape kind:
/// poly → vertex index; line → 0 start, 1 end, 2 bend; arrow → 0 tail, 1 tip;
/// ellipse → 0 +e1, 1 −e1, 2 +e2, 3 −e2; curve → 0 start, 1 end, 2 bend.
public struct ShapeHandle: Equatable, Sendable {
    public var id: Int
    public var role: HandleRole
    public var x: Double
    public var y: Double

    public init(id: Int, role: HandleRole, x: Double, y: Double) {
        self.id = id
        self.role = role
        self.x = x
        self.y = y
    }
}

public struct ShapeDragOptions: Sendable {
    /// Screen points per page point.
    public var zoom: Double
    /// Snapping on (default). Alt/Option turns it off: the handle goes exactly where dragged.
    public var snap: Bool
    /// Shift: endpoints and vertices step in strict 15° steps (like SHP-07).
    public var strict: Bool

    public init(zoom: Double, snap: Bool = true, strict: Bool = false) {
        self.zoom = zoom
        self.snap = snap
        self.strict = strict
    }
}

// MARK: - Constants from the spec

/// §1.2: a stroke is closed when its last point is within this of its first.
public let shapeCloseEps = 0.5
/// §1.2 ellipse check: |(u/rx)² + (v/ry)² − 1| ≤ this for every point.
private let ellipseTol = 0.03
/// §1.2 curve check (hinted curves) and the arrow wing checks.
private let curveTol = 0.5
private let wingLenTol = 0.05
private let wingAngleTol = (3 * Double.pi) / 180
/// Points closer than this are the same point (arrows repeat their tip exactly).
private let sameEps = 0.01
/// §4: alignment snap distance (screen pt), angle step and tolerance.
public let shapeAlignSnapPx = 8.0
private let angleStep = Double.pi / 12
private let angleTol = (4 * Double.pi) / 180
/// §4: an ellipse snaps to a circle when its axes are within 4 % of each other.
private let circleSnap = 0.04
/// §3.4: the bend handle within this many screen pt of the chord straightens the curve.
public let shapeStraightenPx = 4.0
/// §3.3: a dragged semi-axis never goes below this (no flipping).
private let minSemiAxis = 1.0
/// §3.4: curve sample count bounds and spacing (pt).
private let curveMinN = 17
private let curveMaxN = 129
private let curveStep = 3.0
/// The ellipse sampler's default (Shapes.swift / Recognizer.swift): 72 segments.
public let shapeEllipseSegmentCount = 72
/// §1.2: a detected (unhinted) polygon's edges are at least this long (pt).
private let detectMinEdge = 8.0
/// §1.2: every vertex of a detected polygon turns by at least this much (degrees).
private let detectMinTurnDeg = 20.0

// MARK: - Small vector helpers

private func dist(_ a: Pt, _ b: Pt) -> Double {
    hypot(a.x - b.x, a.y - b.y)
}

private func same(_ a: Pt, _ b: Pt, _ eps: Double = sameEps) -> Bool {
    abs(a.x - b.x) <= eps && abs(a.y - b.y) <= eps
}

private func pointToSegment(_ p: Pt, _ a: Pt, _ b: Pt) -> Double {
    let dx = b.x - a.x
    let dy = b.y - a.y
    let len2 = dx * dx + dy * dy
    if len2 < 1e-12 { return dist(p, a) }
    let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
    return hypot(p.x - (a.x + dx * t), p.y - (a.y + dy * t))
}

private func pathLength(_ pts: [Pt]) -> Double {
    guard pts.count >= 2 else { return 0 }
    var len = 0.0
    for i in 1..<pts.count { len += dist(pts[i - 1], pts[i]) }
    return len
}

/// A stroke with one width for all its points (no per-point pressure).
public func hasNoPressure(_ stroke: Stroke) -> Bool {
    stroke.points.allSatisfy { $0.z < 0 }
}

// MARK: - Quadratic curve (§3.4)

/// The Bézier control point of the quadratic through p0, m (at t = 0.5) and p2: C = 2M − (P0+P2)/2.
public func curveControl(_ p0: Pt, _ m: Pt, _ p2: Pt) -> Pt {
    Pt(x: 2 * m.x - (p0.x + p2.x) / 2, y: 2 * m.y - (p0.y + p2.y) / 2)
}

/// B(t) = (1−t)²P0 + 2t(1−t)C + t²P2.
public func quadAt(_ p0: Pt, _ c: Pt, _ p2: Pt, _ t: Double) -> Pt {
    let s = 1 - t
    return Pt(
        x: s * s * p0.x + 2 * s * t * c.x + t * t * p2.x,
        y: s * s * p0.y + 2 * s * t * c.y + t * t * p2.y
    )
}

/// Arc length of the curve (64-segment polyline; plenty for choosing a sample count).
public func curveLength(_ p0: Pt, _ m: Pt, _ p2: Pt) -> Double {
    let c = curveControl(p0, m, p2)
    var len = 0.0
    var prev = p0
    for i in 1...64 {
        let p = quadAt(p0, c, p2, Double(i) / 64)
        len += dist(prev, p)
        prev = p
    }
    return len
}

/// §3.4: N = clamp(odd(⌈arc length / 3 pt⌉), 17, 129).
public func curveSampleCount(_ arcLength: Double) -> Int {
    var n = arcLength.isFinite ? Int((arcLength / curveStep).rounded(.up)) : curveMaxN
    if n % 2 == 0 { n += 1 }
    return max(curveMinN, min(curveMaxN, n))
}

/// The curve as stroke points: N (odd) samples at uniform t, so index (N−1)/2 is exactly t = 0.5,
/// which is M itself. The first, middle and last points are written exactly.
public func curvePoints(_ p0: Pt, _ m: Pt, _ p2: Pt) -> [Pt] {
    let n = curveSampleCount(curveLength(p0, m, p2))
    let c = curveControl(p0, m, p2)
    var out: [Pt] = []
    out.reserveCapacity(n)
    for i in 0..<n { out.append(quadAt(p0, c, p2, Double(i) / Double(n - 1))) }
    out[0] = p0
    out[(n - 1) / 2] = m
    out[n - 1] = p2
    return out
}

public func curvePoints(_ curve: QuadCurve) -> [Pt] {
    curvePoints(curve.p0, curve.m, curve.p2)
}

private struct ChordFrame {
    var mid: Pt
    var ux: Double
    var uy: Double
    var len: Double
}

private func chordFrame(_ a: Pt, _ b: Pt) -> ChordFrame? {
    let len = dist(a, b)
    if len < 1e-9 { return nil }
    return ChordFrame(mid: Pt(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), ux: (b.x - a.x) / len, uy: (b.y - a.y) / len, len: len)
}

/// The curve with its ends moved, keeping the bend relative to the chord (§3.4): M's offset from
/// the chord midpoint, in chord-relative coordinates (along, normal, scaled by chord length),
/// stays the same.
public func curveWithEnds(_ curve: QuadCurve, _ p0: Pt, _ p2: Pt) -> QuadCurve {
    guard let old = chordFrame(curve.p0, curve.p2), let next = chordFrame(p0, p2) else {
        return QuadCurve(p0: p0, m: Pt(x: (p0.x + p2.x) / 2, y: (p0.y + p2.y) / 2), p2: p2)
    }
    let dx = curve.m.x - old.mid.x
    let dy = curve.m.y - old.mid.y
    let along = (dx * old.ux + dy * old.uy) / old.len
    let normal = (dx * -old.uy + dy * old.ux) / old.len
    return QuadCurve(
        p0: p0,
        m: Pt(
            x: next.mid.x + (along * next.ux - normal * next.uy) * next.len,
            y: next.mid.y + (along * next.uy + normal * next.ux) * next.len
        ),
        p2: p2
    )
}

/// Does the quadratic through first, middle and last point reproduce every point within `tol`?
private func quadraticFits(_ pts: [Pt], _ tol: Double) -> Bool {
    let n = pts.count
    if n < 3 || n % 2 == 0 { return false }
    let p0 = pts[0]
    let m = pts[(n - 1) / 2]
    let p2 = pts[n - 1]
    if dist(p0, p2) < 1e-6 { return false }
    let c = curveControl(p0, m, p2)
    for i in 0..<n where dist(pts[i], quadAt(p0, c, p2, Double(i) / Double(n - 1))) > tol {
        return false
    }
    return true
}

// MARK: - Ellipse fit (§3.3)

private func det3(
    _ a: Double, _ b: Double, _ c: Double,
    _ d: Double, _ e: Double, _ f: Double,
    _ g: Double, _ h: Double, _ i: Double
) -> Double {
    a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
}

/// Ellipse fit (§3.3).
///
/// - Centre: the mean of the distinct points. Exact for any point-symmetric sampling, which
///   every Kallio sampler is (uniform angle on web/iOS/Android; per quadrant, mirrored on desktop).
/// - Axes: least squares on the centred conic A·u² + B·uv + C·v² = 1 (u, v relative to the
///   centre). Its matrix Q = [[A, B/2], [B/2, C]] has eigenvalues μ1 ≤ μ2: rx = 1/√μ1 (the major
///   semi-axis, rx ≥ ry), ry = 1/√μ2, and θ is the direction of μ1's eigenvector.
///
/// Exact for points on an ellipse sampled in ANY way, and stays exact after any affine
/// transform (move, resize, rotate). The covariance/PCA shortcut (r = √(2λ)) is deliberately not
/// used: it is exact only for uniform-angle samples, and files move between apps.
public func fitEllipse(_ pts: [Pt]) -> ShapeEllipseFit? {
    let n = pts.count
    if n < 5 { return nil }
    var cx = 0.0
    var cy = 0.0
    for p in pts {
        cx += p.x
        cy += p.y
    }
    cx /= Double(n)
    cy /= Double(n)
    // Normal equations M·[A, B, C]ᵀ = r for f = (u², uv, v²): M = Σ f fᵀ, r = Σ f.
    var m00 = 0.0, m01 = 0.0, m02 = 0.0, m11 = 0.0, m12 = 0.0, m22 = 0.0
    var r0 = 0.0, r1 = 0.0, r2 = 0.0
    for p in pts {
        let u = p.x - cx
        let v = p.y - cy
        let f0 = u * u
        let f1 = u * v
        let f2 = v * v
        m00 += f0 * f0
        m01 += f0 * f1
        m02 += f0 * f2
        m11 += f1 * f1
        m12 += f1 * f2
        m22 += f2 * f2
        r0 += f0
        r1 += f1
        r2 += f2
    }
    // Cramer's rule on the symmetric 3 × 3 system.
    let det = det3(m00, m01, m02, m01, m11, m12, m02, m12, m22)
    if !(abs(det) > 0) { return nil }
    let a = det3(r0, m01, m02, r1, m11, m12, r2, m12, m22) / det
    let b = det3(m00, r0, m02, m01, r1, m12, m02, r2, m22) / det
    let c = det3(m00, m01, r0, m01, m11, r1, m02, m12, r2) / det
    // Eigenvalues of [[A, B/2], [B/2, C]].
    let half = (a + c) / 2
    let disc = sqrt(((a - c) / 2) * ((a - c) / 2) + (b / 2) * (b / 2))
    let mu1 = half - disc
    let mu2 = half + disc
    if !(mu1 > 0) || !(mu2 > 0) { return nil }
    var theta: Double
    if disc <= 1e-5 * mu2 {
        // A circle has no main direction: keep its handles on the page axes.
        theta = 0
    } else {
        // 0.5·atan2(B, A − C) is the eigenvector of the larger eigenvalue μ2; the major axis is ⊥ to it.
        theta = 0.5 * atan2(b, a - c) + Double.pi / 2
        if theta > Double.pi / 2 { theta -= Double.pi }
    }
    return ShapeEllipseFit(cx: cx, cy: cy, rx: 1 / sqrt(mu1), ry: 1 / sqrt(mu2), theta: theta)
}

/// Largest |(u/rx)² + (v/ry)² − 1| over the points: 0 for points exactly on the ellipse.
public func ellipseResidual(_ pts: [Pt], _ e: ShapeEllipseFit) -> Double {
    let cosT = cos(e.theta)
    let sinT = sin(e.theta)
    var worst = 0.0
    for p in pts {
        let u = (p.x - e.cx) * cosT + (p.y - e.cy) * sinT
        let v = -(p.x - e.cx) * sinT + (p.y - e.cy) * cosT
        let k = (u / e.rx) * (u / e.rx) + (v / e.ry) * (v / e.ry) - 1
        worst = max(worst, abs(k))
    }
    return worst
}

/// The ellipse sampler (same as Shapes.swift and Recognizer.swift): `count` segments at uniform
/// parameter angle starting at t = 0, rotated by θ, closed by repeating the first point.
public func ellipsePoints(_ e: ShapeEllipseFit, count: Int = shapeEllipseSegmentCount) -> [Pt] {
    let cosT = cos(e.theta)
    let sinT = sin(e.theta)
    var out: [Pt] = []
    out.reserveCapacity(count + 1)
    for i in 0...count {
        let t = (Double(i) / Double(count)) * Double.pi * 2
        let u = e.rx * cos(t)
        let v = e.ry * sin(t)
        out.append(Pt(x: e.cx + u * cosT - v * sinT, y: e.cy + u * sinT + v * cosT))
    }
    out[count] = out[0]
    return out
}

// MARK: - Arrows (§1.2 step 2, §3.2)

private func signum(_ x: Double) -> Int {
    x > 0 ? 1 : (x < 0 ? -1 : 0)
}

/// Do the two wings w1, w2 at `tip` make a head for a shaft coming from `from`? Each wing's
/// length must match within 5 % and they must mirror each other about the shaft within 3°.
private func measureHead(_ tip: Pt, _ from: Pt, _ w1: Pt, _ w2: Pt) -> (head: Double, alpha: Double)? {
    let l1 = dist(tip, w1)
    let l2 = dist(tip, w2)
    guard let back = chordFrame(tip, from), l1 >= 1e-6, l2 >= 1e-6 else { return nil }
    if abs(l1 - l2) > wingLenTol * max(l1, l2) { return nil }
    // Signed angle of each wing from the backward shaft direction.
    func signed(_ w: Pt) -> Double {
        atan2(back.ux * (w.y - tip.y) - back.uy * (w.x - tip.x), back.ux * (w.x - tip.x) + back.uy * (w.y - tip.y))
    }
    let a1 = signed(w1)
    let a2 = signed(w2)
    if signum(a1) == signum(a2) || abs(a1) < 1e-6 || abs(a2) < 1e-6 { return nil }
    if abs(abs(a1) - abs(a2)) > wingAngleTol { return nil }
    return ((l1 + l2) / 2, (abs(a1) + abs(a2)) / 2)
}

/// Read an arrow or double arrow from its points in any order: the points are merged into
/// distinct nodes, consecutive points give edges, and the result must be a shaft S–T with two
/// single-edge wings at the tip (and at the tail for a double arrow). Accepts the desktop order
/// `S,T,w1,T,w2,T` (`S,s1,S,s2,S,T,w1,T,w2,T`) and the web/mobile order `S,T,h1,T,h2`
/// (`t1,S,t2,S,T,h1,T,h2`).
public func parseArrow(_ pts: [Pt]) -> ArrowShape? {
    if pts.count < 5 || pts.count > 12 { return nil }
    var nodes: [Pt] = []
    var ids: [Int] = []
    for p in pts {
        var k = nodes.firstIndex { same(p, $0) } ?? -1
        if k < 0 {
            k = nodes.count
            nodes.append(p)
        }
        ids.append(k)
    }
    if nodes.count != 4 && nodes.count != 6 { return nil }
    // Adjacency in insertion order (like a JS Set), so ties resolve the same way as on the web.
    var adj: [[Int]] = Array(repeating: [], count: nodes.count)
    for i in 1..<ids.count {
        let a = ids[i - 1]
        let b = ids[i]
        if a == b { continue }
        if !adj[a].contains(b) { adj[a].append(b) }
        if !adj[b].contains(a) { adj[b].append(a) }
    }
    let edges = adj.reduce(0) { $0 + $1.count } / 2
    func occurrences(_ k: Int) -> Int { ids.filter { $0 == k }.count }
    let hubs = nodes.indices.filter { adj[$0].count == 3 }
    func leaf(_ k: Int) -> Bool { adj[k].count == 1 }

    if nodes.count == 4 {
        if edges != 3 || hubs.count != 1 { return nil }
        let t = hubs[0]
        if occurrences(t) < 2 { return nil }
        let around = adj[t]
        if !around.allSatisfy(leaf) { return nil }
        var best: ArrowShape?
        for s in around {
            let wings = around.filter { $0 != s }
            guard let head = measureHead(nodes[t], nodes[s], nodes[wings[0]], nodes[wings[1]]) else { continue }
            let candidate = ArrowShape(
                double: false, tail: nodes[s], tip: nodes[t], head: head.head, alpha: head.alpha, tailHead: 0, tailAlpha: 0
            )
            if best == nil || dist(candidate.tail, candidate.tip) > dist(best!.tail, best!.tip) { best = candidate }
        }
        return best
    }

    if edges != 5 || hubs.count != 2 { return nil }
    let h0 = hubs[0]
    let h1 = hubs[1]
    if !adj[h0].contains(h1) { return nil }
    if occurrences(h0) < 2 || occurrences(h1) < 2 { return nil }
    // The tail is the hub the list reaches first (both orders start at or next to the tail).
    guard let tail = ids.first(where: { $0 == h0 || $0 == h1 }) else { return nil }
    let tip = tail == h0 ? h1 : h0
    let tipWings = adj[tip].filter { $0 != tail }
    let tailWings = adj[tail].filter { $0 != tip }
    if !(tipWings + tailWings).allSatisfy(leaf) { return nil }
    guard tipWings.count == 2, tailWings.count == 2,
          let tipHead = measureHead(nodes[tip], nodes[tail], nodes[tipWings[0]], nodes[tipWings[1]]),
          let tailHead = measureHead(nodes[tail], nodes[tip], nodes[tailWings[0]], nodes[tailWings[1]]) else { return nil }
    return ArrowShape(
        double: true,
        tail: nodes[tail],
        tip: nodes[tip],
        head: tipHead.head,
        alpha: tipHead.alpha,
        tailHead: tailHead.head,
        tailAlpha: tailHead.alpha
    )
}

/// Arrow points in the mobile/web generator's order (Shapes.swift `shapePath`).
public func arrowPoints(_ shape: ArrowShape) -> [Pt] {
    let h = arrowWings(shape.tip, shape.tail, shape.head, shape.alpha)
    let forward = [shape.tail, shape.tip, h.0, shape.tip, h.1]
    if !shape.double { return forward }
    let t = arrowWings(shape.tail, shape.tip, shape.tailHead, shape.tailAlpha)
    return [t.0, shape.tail, t.1] + forward
}

// MARK: - Reading a stroke (§1.1 hint, §1.2 detection)

private func closedPoints(_ pts: [Pt]) -> Bool {
    pts.count >= 3 && dist(pts[0], pts[pts.count - 1]) <= shapeCloseEps
}

private func edgesAtLeast(_ pts: [Pt], _ min: Double) -> Bool {
    guard pts.count >= 2 else { return true }
    for i in 1..<pts.count where dist(pts[i - 1], pts[i]) < min { return false }
    return true
}

/// Every vertex of the closed polygon turns by ≥ 20° between its incoming and outgoing edges.
private func cornersTurn(_ pts: [Pt]) -> Bool {
    let v = Array(pts.dropLast())
    let n = v.count
    if n < 3 { return false }
    for i in 0..<n {
        let a = v[(i - 1 + n) % n]
        let b = v[i]
        let c = v[(i + 1) % n]
        let t1 = atan2(b.y - a.y, b.x - a.x)
        let t2 = atan2(c.y - b.y, c.x - b.x)
        var d = abs(t2 - t1).truncatingRemainder(dividingBy: 2 * Double.pi)
        if d > Double.pi { d = 2 * Double.pi - d }
        if (d * 180) / Double.pi < detectMinTurnDeg { return false }
    }
    return true
}

/// All points distinct (§1.2 hinted open polyline): arrows and axes revisit their tips.
private func noRepeats(_ pts: [Pt]) -> Bool {
    for i in 0..<pts.count {
        for j in (i + 1)..<max(i + 1, pts.count) where same(pts[i], pts[j]) { return false }
    }
    return true
}

private func asLine(_ pts: [Pt]) -> EditableShape? {
    if pts.count != 2 || same(pts[0], pts[1]) { return nil }
    return .line(a: pts[0], b: pts[1])
}

private func asEllipse(_ pts: [Pt], _ minPoints: Int) -> EditableShape? {
    if pts.count < minPoints || !closedPoints(pts) { return nil }
    let unique = Array(pts.dropLast())
    guard let fit = fitEllipse(unique), ellipseResidual(unique, fit) <= ellipseTol else { return nil }
    return .ellipse(EllipseShape(fit: fit, count: unique.count))
}

private func asCurve(_ pts: [Pt], _ minPoints: Int) -> EditableShape? {
    if pts.count < minPoints || !quadraticFits(pts, curveTol) { return nil }
    let n = pts.count
    return .curve(QuadCurve(p0: pts[0], m: pts[(n - 1) / 2], p2: pts[n - 1]))
}

/// Read the points as the hinted kind; nil when they don't fit it (then detection runs).
private func parseHinted(_ kind: KShape, _ pts: [Pt]) -> EditableShape? {
    switch kind {
    case .line:
        return asLine(pts)
    case .arrow, .darrow:
        guard let arrow = parseArrow(pts), arrow.double == (kind == .darrow) else { return nil }
        return .arrow(arrow)
    case .poly:
        if pts.count < 3 { return nil }
        let closed = closedPoints(pts)
        return closed || noRepeats(pts) ? .poly(points: pts, closed: closed) : nil
    case .ellipse:
        return asEllipse(pts, 8)
    case .curve:
        return asCurve(pts, 3)
    }
}

/// §1.2 detection, in the spec's order: line, arrow, closed polygon (4–9 points, every edge
/// ≥ 8 pt, every vertex turning ≥ 20°), ellipse (closed, ≥ 24 points, conic-fit residual ≤ 0.03).
/// Open polylines and curves are editable only with a `kshape` hint: a quick stroke without
/// pressure has few points (it must not get a handle on every point), and an evenly sampled
/// straight stroke with an odd point count is exactly a degenerate quadratic.
/// Coordinate axes stay non-editable.
public func detectShape(_ pts: [Pt]) -> EditableShape? {
    if let line = asLine(pts) { return line }
    if let arrow = parseArrow(pts) { return .arrow(arrow) }
    if closedPoints(pts), pts.count >= 4, pts.count <= 9, edgesAtLeast(pts, detectMinEdge), cornersTurn(pts) {
        return .poly(points: pts, closed: true)
    }
    return asEllipse(pts, 24)
}

/// The stroke as an editable shape, or nil. Pressure strokes (freehand) never are. A valid
/// `kshape` hint is tried first; unknown hints and hints the points don't fit fall back to
/// detection.
public func readShape(_ stroke: Stroke) -> EditableShape? {
    if stroke.points.count < 2 || !hasNoPressure(stroke) { return nil }
    let pts = stroke.points.map { Pt(x: $0.x, y: $0.y) }
    if let raw = stroke.kshape, let kind = KShape(rawValue: raw), let hinted = parseHinted(kind, pts) {
        return hinted
    }
    return detectShape(pts)
}

// MARK: - Back to points

/// The shape's stroke points (closed shapes repeat their first point).
public func shapePoints(_ shape: EditableShape) -> [Pt] {
    switch shape {
    case .line(let a, let b):
        return [a, b]
    case .arrow(let arrow):
        return arrowPoints(arrow)
    case .poly(let points, _):
        return points
    case .ellipse(let e):
        return ellipsePoints(e.fit, count: e.count)
    case .curve(let curve):
        return curvePoints(curve)
    }
}

/// The stroke with the shape's points and `kshape` hint, edited in place: every other field
/// (tool, colour, width, fill, cap, dashes, audio) is kept. Points have no pressure.
public func strokeWithShape(_ stroke: Stroke, _ shape: EditableShape) -> Stroke {
    Stroke(
        tool: stroke.tool,
        color: stroke.color,
        width: stroke.width,
        points: shapePoints(shape).map { StrokePoint(x: $0.x, y: $0.y, z: noPressure) },
        fill: stroke.fill,
        cap: stroke.cap,
        dashes: stroke.dashes,
        fn: stroke.fn,
        ts: stroke.ts,
        kshape: shape.kind.rawValue,
        id: stroke.id
    )
}

// MARK: - Handles (§3)

/// The distinct vertices of a polygon: a closed one's repeated last point is not separate.
public func polyVertices(_ points: [Pt], closed: Bool) -> [Pt] {
    closed ? Array(points.dropLast()) : points
}

public func ellipseAxes(_ e: ShapeEllipseFit) -> (e1: Pt, e2: Pt) {
    let cosT = cos(e.theta)
    let sinT = sin(e.theta)
    return (Pt(x: cosT, y: sinT), Pt(x: -sinT, y: cosT))
}

public func shapeHandles(_ shape: EditableShape) -> [ShapeHandle] {
    switch shape {
    case .poly(let points, let closed):
        return polyVertices(points, closed: closed).enumerated().map { ShapeHandle(id: $0.offset, role: .vertex, x: $0.element.x, y: $0.element.y) }
    case .line(let a, let b):
        return [
            ShapeHandle(id: 0, role: .endpoint, x: a.x, y: a.y),
            ShapeHandle(id: 1, role: .endpoint, x: b.x, y: b.y),
            ShapeHandle(id: 2, role: .bend, x: (a.x + b.x) / 2, y: (a.y + b.y) / 2),
        ]
    case .arrow(let arrow):
        return [
            ShapeHandle(id: 0, role: .endpoint, x: arrow.tail.x, y: arrow.tail.y),
            ShapeHandle(id: 1, role: .endpoint, x: arrow.tip.x, y: arrow.tip.y),
        ]
    case .curve(let curve):
        return [
            ShapeHandle(id: 0, role: .endpoint, x: curve.p0.x, y: curve.p0.y),
            ShapeHandle(id: 1, role: .endpoint, x: curve.p2.x, y: curve.p2.y),
            ShapeHandle(id: 2, role: .bend, x: curve.m.x, y: curve.m.y),
        ]
    case .ellipse(let shape):
        let e = shape.fit
        let axes = ellipseAxes(e)
        return [
            ShapeHandle(id: 0, role: .axis, x: e.cx + e.rx * axes.e1.x, y: e.cy + e.rx * axes.e1.y),
            ShapeHandle(id: 1, role: .axis, x: e.cx - e.rx * axes.e1.x, y: e.cy - e.rx * axes.e1.y),
            ShapeHandle(id: 2, role: .axis, x: e.cx + e.ry * axes.e2.x, y: e.cy + e.ry * axes.e2.y),
            ShapeHandle(id: 3, role: .axis, x: e.cx - e.ry * axes.e2.x, y: e.cy - e.ry * axes.e2.y),
        ]
    }
}

/// The handle nearest (x, y) within `radius` page points, or nil. When targets overlap the
/// nearest handle centre wins (§4).
public func handleAt(_ handles: [ShapeHandle], _ x: Double, _ y: Double, radius: Double) -> ShapeHandle? {
    var best: ShapeHandle?
    var bestD = Double.infinity
    for h in handles {
        let d = hypot(h.x - x, h.y - y)
        if d <= radius && d < bestD {
            best = h
            bestD = d
        }
    }
    return best
}

// MARK: - Snapping (§4)

/// Rotate p about `anchor` onto the given angle, keeping its distance.
private func onRay(_ anchor: Pt, _ p: Pt, _ angle: Double) -> Pt {
    let len = dist(anchor, p)
    return Pt(x: anchor.x + cos(angle) * len, y: anchor.y + sin(angle) * len)
}

/// Snap a dragged point.
/// - `strict` (Shift): the edge to the best anchor goes to an exact 15° step.
/// - Alignment: within 8 screen pt of another vertex's x or y, take that x or y (both may apply,
///   which keeps a rectangle's corner square). When it engages, the angle snap does not.
/// - Angle: an edge to an anchor within 4° of a 15° step goes onto it (the closest one wins).
/// `others` are the shape's other vertices; `anchors` are the far ends of the edges the point is on.
public func snapPoint(_ p: Pt, others: [Pt], anchors: [Pt], _ opts: ShapeDragOptions) -> Pt {
    let zoom = max(opts.zoom, 1e-3)
    if opts.strict && !anchors.isEmpty {
        var best: (anchor: Pt, angle: Double, dev: Double)?
        for anchor in anchors where dist(anchor, p) >= 1e-9 {
            let raw = atan2(p.y - anchor.y, p.x - anchor.x)
            let angle = jsRound(raw / angleStep) * angleStep
            let dev = abs(raw - angle)
            if best == nil || dev < best!.dev { best = (anchor, angle, dev) }
        }
        if let best { return onRay(best.anchor, p, best.angle) }
        return p
    }
    if !opts.snap { return p }
    let tol = shapeAlignSnapPx / zoom
    var x = p.x
    var y = p.y
    var dx = tol
    var dy = tol
    var aligned = false
    for o in others {
        let ex = abs(o.x - p.x)
        let ey = abs(o.y - p.y)
        if ex <= dx {
            dx = ex
            x = o.x
            aligned = true
        }
        if ey <= dy {
            dy = ey
            y = o.y
            aligned = true
        }
    }
    if aligned { return Pt(x: x, y: y) }
    var best: (anchor: Pt, angle: Double, dev: Double)?
    for anchor in anchors where dist(anchor, p) >= 1e-9 {
        let raw = atan2(p.y - anchor.y, p.x - anchor.x)
        let angle = jsRound(raw / angleStep) * angleStep
        let dev = abs(raw - angle)
        if dev <= angleTol && (best == nil || dev < best!.dev) { best = (anchor, angle, dev) }
    }
    if let best { return onRay(best.anchor, p, best.angle) }
    return p
}

// MARK: - Dragging a handle (§3)

/// The shape after handle `id` is dragged to `to`. Always computed from the shape as it was when
/// the drag started, so a drag is one edit however many moves it had. The result's `kind` may
/// change: bending a line gives a curve, straightening a curve gives a line.
public func dragHandle(_ shape: EditableShape, _ id: Int, to: Pt, _ opts: ShapeDragOptions) -> EditableShape {
    let zoom = max(opts.zoom, 1e-3)
    let snapOn = opts.snap
    switch shape {
    case .poly(let stored, let closed):
        let verts = polyVertices(stored, closed: closed)
        let n = verts.count
        if id < 0 || id >= n { return shape }
        var anchors: [Pt] = []
        if closed || id > 0 { anchors.append(verts[(id - 1 + n) % n]) }
        if closed || id < n - 1 { anchors.append(verts[(id + 1) % n]) }
        let others = verts.enumerated().filter { $0.offset != id }.map(\.element)
        let p = snapPoint(to, others: others, anchors: anchors, opts)
        // Only that vertex moves (and the closing point with the first): every other point is kept as stored.
        var points = stored
        points[id] = p
        if closed && id == 0 { points[points.count - 1] = p }
        return .poly(points: points, closed: closed)
    case .line(let a, let b):
        if id == 2 {
            // Bend: the line becomes a curve through a, M, b (unless M is still on the chord).
            if snapOn && pointToSegment(to, a, b) <= shapeStraightenPx / zoom { return shape }
            if dist(a, b) < 1e-9 { return shape }
            return .curve(QuadCurve(p0: a, m: to, p2: b))
        }
        let other = id == 0 ? b : a
        let p = snapPoint(to, others: [other], anchors: [other], opts)
        if dist(p, other) < 1e-6 { return shape }
        return id == 0 ? .line(a: p, b: b) : .line(a: a, b: p)
    case .arrow(let arrow):
        let other = id == 0 ? arrow.tip : arrow.tail
        let p = snapPoint(to, others: [other], anchors: [other], opts)
        if dist(p, other) < 1e-6 { return shape }
        var next = arrow
        if id == 0 { next.tail = p } else { next.tip = p }
        return .arrow(next)
    case .curve(let curve):
        if id == 2 {
            if snapOn && pointToSegment(to, curve.p0, curve.p2) <= shapeStraightenPx / zoom {
                return .line(a: curve.p0, b: curve.p2)
            }
            return .curve(QuadCurve(p0: curve.p0, m: to, p2: curve.p2))
        }
        let other = id == 0 ? curve.p2 : curve.p0
        let p = snapPoint(to, others: [other], anchors: [other], opts)
        if dist(p, other) < 1e-6 { return shape }
        return .curve(id == 0 ? curveWithEnds(curve, p, curve.p2) : curveWithEnds(curve, curve.p0, p))
    case .ellipse(let ellipse):
        if id < 0 || id > 3 { return shape }
        let e = ellipse.fit
        let axes = ellipseAxes(e)
        let major = id < 2
        let axis = major ? axes.e1 : axes.e2
        let sign: Double = id % 2 == 0 ? 1 : -1
        let r = major ? e.rx : e.ry
        let otherR = major ? e.ry : e.rx
        // The opposite handle stays fixed; the semi-axis is half the projected distance to it.
        let fixed = Pt(x: e.cx - sign * r * axis.x, y: e.cy - sign * r * axis.y)
        let projected = sign * ((to.x - fixed.x) * axis.x + (to.y - fixed.y) * axis.y)
        var next = max(minSemiAxis, projected / 2)
        if snapOn && abs(next - otherR) <= circleSnap * max(next, otherR) { next = otherR }
        var fit = e
        fit.cx = fixed.x + sign * next * axis.x
        fit.cy = fixed.y + sign * next * axis.y
        if major { fit.rx = next } else { fit.ry = next }
        return .ellipse(EllipseShape(fit: fit, count: ellipse.count))
    }
}

/// Do two point lists match within `eps`? (A drag that changed nothing adds no undo step.)
public func samePoints(_ a: [Pt], _ b: [Pt], eps: Double = 1e-9) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { abs($0.x - $1.x) <= eps && abs($0.y - $1.y) <= eps }
}

// MARK: - Hold-to-snap curve (§5)

/// The point half way along the polyline by arc length.
private func arcMidpoint(_ pts: [Pt]) -> Pt {
    let half = pathLength(pts) / 2
    var walked = 0.0
    for i in 1..<pts.count {
        let a = pts[i - 1]
        let b = pts[i]
        let seg = dist(a, b)
        if walked + seg >= half && seg > 0 {
            let t = (half - walked) / seg
            return Pt(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
        walked += seg
    }
    return pts[pts.count - 1]
}

/// Distance from p to the quadratic (as a 128-segment polyline).
private func distanceToCurve(_ p: Pt, _ poly: [Pt]) -> Double {
    var best = Double.infinity
    for i in 1..<poly.count { best = min(best, pointToSegment(p, poly[i - 1], poly[i])) }
    return best
}

/// §5: is a held raw stroke a gentle curve? Not closed (end gap > 30 % of the stroke length),
/// bent away from its chord by more than max(6 pt, 4 % of the chord), and the quadratic through
/// the first point, the arc-length midpoint and the last point fits every raw point within
/// max(3 pt, 6 % of the chord). Returns the curve's three points, or nil.
public func fitHoldCurve(_ raw: [Pt]) -> QuadCurve? {
    var pts: [Pt] = []
    for (i, p) in raw.enumerated() where i == 0 || dist(p, raw[i - 1]) > 1e-9 { pts.append(p) }
    if pts.count < 3 { return nil }
    let p0 = pts[0]
    let p2 = pts[pts.count - 1]
    let chord = dist(p0, p2)
    let length = pathLength(pts)
    if chord <= 0.3 * length || chord < 1e-6 { return nil }
    var maxDev = 0.0
    for p in pts { maxDev = max(maxDev, pointToSegment(p, p0, p2)) }
    if maxDev <= max(6, 0.04 * chord) { return nil }
    let m = arcMidpoint(pts)
    let c = curveControl(p0, m, p2)
    var poly: [Pt] = []
    poly.reserveCapacity(129)
    for i in 0...128 { poly.append(quadAt(p0, c, p2, Double(i) / 128)) }
    let tol = max(3, 0.06 * chord)
    for p in pts where distanceToCurve(p, poly) > tol { return nil }
    return QuadCurve(p0: p0, m: m, p2: p2)
}
