import Foundation

/// A ruler in one coordinate system (page points, or screen points for the overlay).
/// Port of `ink/ruler.ts`. The on-screen model is in `RulerOverlay.swift`.

public let ptPerCm = 72 / 2.54
public let rulerLength = 15 * ptPerCm
public let rulerThickness = 2.2 * ptPerCm
public let rulerSnapPx = 14.0
private let knobInset = 0.75 * ptPerCm

public struct RulerLabel: Equatable, Sendable {
    public var text: String
    public var s: Double

    public init(text: String, s: Double) {
        self.text = text
        self.s = s
    }
}

public struct Ruler: Equatable, Sendable {
    public var page: Int
    public var x: Double
    public var y: Double
    public var angle: Double
    public var length: Double
    public var thickness: Double
    public var label: RulerLabel?

    public init(
        page: Int,
        x: Double,
        y: Double,
        angle: Double,
        length: Double,
        label: RulerLabel? = nil,
        thickness: Double = rulerThickness
    ) {
        self.page = page
        self.x = x
        self.y = y
        self.angle = angle
        self.length = length
        self.thickness = thickness
        self.label = label
    }
}

public func toLocal(_ ruler: Ruler, _ x: Double, _ y: Double) -> (s: Double, t: Double) {
    let dx = x - ruler.x
    let dy = y - ruler.y
    let c = cos(ruler.angle)
    let sn = sin(ruler.angle)
    return (dx * c + dy * sn, -dx * sn + dy * c)
}

public func toPage(_ ruler: Ruler, _ s: Double, _ t: Double) -> Pt {
    let c = cos(ruler.angle)
    let sn = sin(ruler.angle)
    return Pt(x: ruler.x + s * c - t * sn, y: ruler.y + s * sn + t * c)
}

public func centre(_ ruler: Ruler) -> Pt {
    toPage(ruler, ruler.length / 2, ruler.thickness / 2)
}

public func knob(_ ruler: Ruler) -> Pt {
    toPage(ruler, ruler.length - knobInset, ruler.thickness / 2)
}

public enum RulerHit: String, Equatable, Sendable {
    case rotate
    case body
}

public func hitRuler(_ ruler: Ruler, _ x: Double, _ y: Double, _ zoom: Double) -> RulerHit? {
    let k = knob(ruler)
    let z = max(zoom, 0.15)
    if hypot(k.x - x, k.y - y) <= 22 / z { return .rotate }
    let local = toLocal(ruler, x, y)
    if local.s >= 0 && local.s <= ruler.length && local.t >= 0 && local.t <= ruler.thickness { return .body }
    return nil
}

/// Which edge a stroke starting here should follow: -1 the top edge, +1 the bottom edge.
public func snapEdge(_ ruler: Ruler, _ x: Double, _ y: Double, _ zoom: Double) -> Int? {
    let local = toLocal(ruler, x, y)
    let slop = rulerSnapPx / max(zoom, 0.15)
    if local.s < -slop || local.s > ruler.length + slop { return nil }
    if local.t >= -slop && local.t < 0 { return -1 }
    if local.t > ruler.thickness && local.t <= ruler.thickness + slop { return 1 }
    return nil
}

public func edgePoint(_ ruler: Ruler, _ s: Double, _ side: Int, _ width: Double) -> Pt {
    let t = side == -1 ? -width / 2 : ruler.thickness + width / 2
    return toPage(ruler, s, t)
}

public func snapRulerAngle(_ angle: Double) -> Double {
    let step = Double.pi / 12
    let near = jsRound(angle / step) * step
    return abs(angle - near) <= (3 * .pi / 180) ? near : angle
}

public func formatCm(_ pt: Double) -> String {
    let cm = abs(pt) / ptPerCm
    return String(format: "%.1f cm", locale: Locale(identifier: "en_US_POSIX"), cm)
}

public func formatDegrees(_ angle: Double) -> String {
    guard angle.isFinite else { return "0°" }
    var deg = Int(jsRound((angle * 180) / .pi)) % 360
    if deg > 180 { deg -= 360 }
    if deg <= -180 { deg += 360 }
    return "\(deg)°"
}
