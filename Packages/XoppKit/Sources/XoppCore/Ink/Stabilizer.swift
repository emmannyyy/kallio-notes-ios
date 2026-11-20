import Foundation

/// Stroke stabiliser, ported from `ink/stabilizer.ts` (Xournal++ Arithmetic and ArithmeticInertia).
/// Smoothed samples are what the stroke stores. It only ever hands out new samples.

public enum StabilizerLevel: String, Sendable {
    case off
    case light
    case strong
}

public struct StabilizerChoice: Sendable {
    public var id: StabilizerLevel
    public var label: String

    public init(id: StabilizerLevel, label: String) {
        self.id = id
        self.label = label
    }
}

public let stabilizerLevels: [StabilizerChoice] = [
    StabilizerChoice(id: .off, label: "Off"),
    StabilizerChoice(id: .light, label: "Light"),
    StabilizerChoice(id: .strong, label: "Strong"),
]

public func storedStabilizer(_ raw: String) -> StabilizerLevel {
    if raw == "off" || raw == "strong" { return StabilizerLevel(rawValue: raw)! }
    return .light
}

public struct Inertia: Equatable, Sendable {
    public var drag: Double
    public var mass: Double

    public init(drag: Double, mass: Double) {
        self.drag = drag
        self.mass = mass
    }
}

public struct StabilizerConfig: Equatable, Sendable {
    public var buffer: Int
    public var windowMs: Double?
    public var inertia: Inertia?

    public init(buffer: Int, windowMs: Double? = nil, inertia: Inertia? = nil) {
        self.buffer = buffer
        self.windowMs = windowMs
        self.inertia = inertia
    }
}

/// Light stabiliser on a stylus: average about 10 ms of samples.
public let lightPenWindowMs = 10.0

public func stabilizerConfig(_ level: StabilizerLevel, pointerType: String) -> StabilizerConfig? {
    let pen = pointerType == "pen"
    switch level {
    case .light:
        if pen { return StabilizerConfig(buffer: 3, windowMs: lightPenWindowMs, inertia: nil) }
        return StabilizerConfig(buffer: 5, inertia: nil)
    case .strong:
        return StabilizerConfig(buffer: pen ? 5 : 8, inertia: Inertia(drag: 0.4, mass: 3))
    case .off:
        return nil
    }
}

public final class Stabilizer {
    private let config: StabilizerConfig
    private var buf: [Sample] = []
    private var times: [Double] = []
    private var brush: (x: Double, y: Double)
    private var speed = (dx: 0.0, dy: 0.0)
    /// The real pen position (the last raw sample).
    public var raw: Sample
    /// The last smoothed sample handed out.
    public var last: Sample

    public init(config: StabilizerConfig, first: Sample, firstTime: Double? = nil) {
        self.config = config
        let t0 = firstTime ?? .nan
        for _ in 0..<config.buffer {
            buf.append(first)
            times.append(t0)
        }
        brush = (first.x, first.y)
        raw = first
        last = first
    }

    /// A copy for predicted samples. Pushing into the copy must not move the live stabiliser.
    public func copy() -> Stabilizer {
        let clone = Stabilizer(config: config, first: raw, firstTime: times.last)
        clone.buf = buf
        clone.times = times
        clone.brush = brush
        clone.speed = speed
        clone.raw = raw
        clone.last = last
        return clone
    }

    /// The smoothed sample for one real sample, or `nil` for a zero-pressure stylus sample.
    public func push(_ sample: Sample, time: Double? = nil) -> Sample? {
        if sample.pressure == 0 { return nil }
        raw = sample
        var ev = sample
        if let inertia = config.inertia {
            speed = (
                dx: (1 - inertia.drag) * speed.dx + (sample.x - brush.x) / inertia.mass,
                dy: (1 - inertia.drag) * speed.dy + (sample.y - brush.y) / inertia.mass
            )
            ev = Sample(x: brush.x + speed.dx, y: brush.y + speed.dy, pressure: sample.pressure)
        }
        buf.append(ev)
        times.append(time ?? .nan)
        while buf.count > config.buffer {
            buf.removeFirst()
            times.removeFirst()
        }
        var from = 0
        if let window = config.windowMs, let time, time.isFinite {
            from = buf.count - 1
            while from > 0 {
                let t = times[from - 1]
                if !t.isFinite || time - t > window { break }
                from -= 1
            }
        }
        var x = 0.0
        var y = 0.0
        var p = 0.0
        var pressured = 0
        for sample in buf[from...] {
            x += sample.x
            y += sample.y
            if let pressure = sample.pressure {
                p += pressure
                pressured += 1
            }
        }
        let n = Double(buf.count - from)
        brush = (x / n, y / n)
        let pressure: Double? = sample.pressure == nil ? nil : (pressured > 0 ? p / Double(pressured) : sample.pressure)
        last = Sample(x: x / n, y: y / n, pressure: pressure)
        return last
    }

    /// Pen up: samples from the last stored point `b` to `end`, ending exactly on the release point.
    public func catchUp(a: StrokePoint?, b: StrokePoint, end: Sample, fromPressure: Double?) -> [Sample] {
        let bcx = end.x - b.x
        let bcy = end.y - b.y
        let normBC = hypot(bcx, bcy)
        if !normBC.isFinite || normBC < 1e-9 { return [] }
        func pressureAt(_ t: Double) -> Double? {
            if end.pressure == nil { return nil }
            if fromPressure == nil { return end.pressure }
            return fromPressure! + (end.pressure! - fromPressure!) * t
        }
        let abx = a == nil ? 0 : b.x - a!.x
        let aby = a == nil ? 0 : b.y - a!.y
        let normAB = hypot(abx, aby)
        if a == nil || normAB < 1e-9 {
            return [Sample(x: end.x, y: end.y, pressure: pressureAt(1))]
        }
        let dot = abx * bcx + aby * bcy
        let distance = dot == 0 ? normBC : min(abs((normBC * normBC * normAB) / (2 * dot)), normBC)
        let qx = b.x + (abx / normAB) * distance
        let qy = b.y + (aby / normAB) * distance
        let steps = max(1, min(16, Int(ceil(normBC / 0.75))))
        var out: [Sample] = []
        if steps > 1 {
            for i in 1..<steps {
                let t = Double(i) / Double(steps)
                let u = 1 - t
                out.append(
                    Sample(
                        x: u * u * b.x + 2 * u * t * qx + t * t * end.x,
                        y: u * u * b.y + 2 * u * t * qy + t * t * end.y,
                        pressure: pressureAt(t)
                    )
                )
            }
        }
        out.append(Sample(x: end.x, y: end.y, pressure: pressureAt(1)))
        return out
    }
}

public func makeStabilizer(
    _ level: StabilizerLevel,
    pointerType: String,
    first: Sample,
    firstTime: Double? = nil
) -> Stabilizer? {
    guard let config = stabilizerConfig(level, pointerType: pointerType) else { return nil }
    return Stabilizer(config: config, first: first, firstTime: firstTime)
}

/// Pen up with a stabiliser. Appends the catch-up so the stored stroke ends where the pen lifted.
/// Returns how many points were added.
public func stabilizeEnd(_ draft: StrokeDraft, _ stab: Stabilizer, _ release: Sample?) -> Int {
    let before = draft.points.count
    guard let b = draft.points.last else { return 0 }
    let target = release ?? stab.raw
    let pressure: Double? = {
        guard let value = target.pressure else { return nil }
        return value > 0 ? value : stab.raw.pressure
    }()
    let end = Sample(x: target.x, y: target.y, pressure: draft.hasPressure ? pressure : nil)
    let from = draft.hasPressure ? stab.last.pressure : nil
    let previous: StrokePoint? = draft.points.count >= 2 ? draft.points[draft.points.count - 2] : nil
    for sample in stab.catchUp(a: previous, b: b, end: end, fromPressure: from) {
        _ = extendStroke(draft, sample)
    }
    let last = draft.points[draft.points.count - 1]
    if last.x != end.x || last.y != end.y {
        let z = draft.hasPressure && end.pressure != nil && end.pressure! > 0 ? end.pressure! * draft.width : last.z
        draft.points.append(StrokePoint(x: end.x, y: end.y, z: z))
    }
    return draft.points.count - before
}
