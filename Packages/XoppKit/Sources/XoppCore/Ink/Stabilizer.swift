// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec stroke-input.md (see CLEANROOM.md).
// The levels, their settings, `makeStabilizer` and `stabilizeEnd` are the owner's existing code;
// the `Stabilizer` class is the clean-room part.

import Foundation


/// Stroke stabiliser. Smoothed samples are what the stroke stores. It only ever hands out new samples.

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

/// The stabiliser for one stroke. Created at pen down with the first raw sample.
public final class Stabilizer {
    /// The real pen position (the last raw sample pushed, or the first sample).
    public var raw: Sample
    /// The last smoothed sample handed out (the first sample until `push` returns one).
    public var last: Sample

    /// One remembered input: the position after inertia, with the raw pressure and time.
    private struct Entry {
        var x: Double
        var y: Double
        var pressure: Double?
        var time: Double?
    }

    /// Catch-up distances strictly below this count as "no distance" or "no direction".
    private static let negligibleLength = 1e-9
    private static let catchUpSpacing = 0.75
    private static let catchUpMaxSamples = 16.0

    private let windowMs: Double?
    private let inertia: Inertia?
    /// The newest entries, oldest first. Always holds the same number, the averaging capacity.
    private var recent: [Entry]
    /// Nib velocity of the inertia model, in points per accepted sample.
    private var velocityX = 0.0
    private var velocityY = 0.0

    /// `firstTime`: the first sample's time in milliseconds, if known.
    public init(config: StabilizerConfig, first: Sample, firstTime: Double? = nil) {
        raw = first
        last = first
        windowMs = config.windowMs
        inertia = config.inertia
        let seed = Entry(x: first.x, y: first.y, pressure: first.pressure, time: firstTime)
        recent = Array(repeating: seed, count: max(1, config.buffer))
    }

    /// Feed one raw sample (`time` in milliseconds, if known). Returns the smoothed sample to store,
    /// or `nil` when this sample must be skipped.
    public func push(_ sample: Sample, time: Double? = nil) -> Sample? {
        // Zero pressure (either sign) is skipped. A non-finite position is skipped too, so that it
        // cannot stay in the inertia velocity for the rest of the stroke.
        if sample.pressure == 0 || !sample.x.isFinite || !sample.y.isFinite { return nil }
        raw = sample

        let nib = applyInertia(x: sample.x, y: sample.y)
        recent.removeFirst()
        recent.append(Entry(x: nib.x, y: nib.y, pressure: sample.pressure, time: time))

        last = average(recent.suffix(averagedCount(at: time)), withPressure: sample.pressure != nil)
        return last
    }

    /// A mass on a damped spring, anchored at the previous smoothed output, one time step per call.
    private func applyInertia(x: Double, y: Double) -> (x: Double, y: Double) {
        guard let inertia else { return (x, y) }
        let keep = 1 - inertia.drag
        velocityX = keep * velocityX + (x - last.x) / inertia.mass
        velocityY = keep * velocityY + (y - last.y) / inertia.mass
        return (last.x + velocityX, last.y + velocityY)
    }

    /// How many of the newest entries to average for a sample taken at `time`.
    private func averagedCount(at time: Double?) -> Int {
        guard let windowMs, let now = time, now.isFinite else { return recent.count }
        // The newest entry, then the unbroken run before it that lies inside the window.
        let run = recent.dropLast().reversed().prefix { entry in
            guard let then = entry.time, then.isFinite else { return false }
            return now - then <= windowMs
        }
        return run.count + 1
    }

    private func average(_ entries: ArraySlice<Entry>, withPressure: Bool) -> Sample {
        var sumX = 0.0
        var sumY = 0.0
        var sumPressure = 0.0
        var pressureCount = 0
        for entry in entries {
            sumX += entry.x
            sumY += entry.y
            if let pressure = entry.pressure {
                sumPressure += pressure
                pressureCount += 1
            }
        }
        let count = Double(entries.count)
        return Sample(
            x: sumX / count,
            y: sumY / count,
            pressure: withPressure && pressureCount > 0 ? sumPressure / Double(pressureCount) : nil
        )
    }

    /// Pen up: the samples to append after the last stored point `b` so the stroke ends exactly on
    /// `end`. `a` is the stored point before `b` (nil if none). `fromPressure` is the pressure at `b`
    /// (nil when the stroke has no pressure). The last returned sample is `end`.
    public func catchUp(a: StrokePoint?, b: StrokePoint, end: Sample, fromPressure: Double?) -> [Sample] {
        let chordX = end.x - b.x
        let chordY = end.y - b.y
        let chord = hypot(chordX, chordY)
        guard chord.isFinite, chord >= Self.negligibleLength else { return [] }

        // Pressure runs linearly in the curve parameter, from `fromPressure` to the release.
        func pressure(at t: Double) -> Double? {
            guard let target = end.pressure else { return nil }
            guard let from = fromPressure else { return target }
            return from + (target - from) * t
        }
        let landing = Sample(x: end.x, y: end.y, pressure: pressure(at: 1))

        guard let a else { return [landing] }
        let travelX = b.x - a.x
        let travelY = b.y - a.y
        let travel = hypot(travelX, travelY)
        guard travel.isFinite, travel >= Self.negligibleLength else { return [landing] }

        // Quadratic Bézier from `b` to `end`. The control point continues the direction of travel
        // beyond `b`, by chord / (2 |cos turn|) but never more than the chord.
        let headingX = travelX / travel
        let headingY = travelY / travel
        let cosTurn = headingX * (chordX / chord) + headingY * (chordY / chord)
        let reach = min(chord / (2 * abs(cosTurn)), chord) // cos 0 gives +inf, so `chord`
        let controlX = b.x + headingX * reach
        let controlY = b.y + headingY * reach

        let steps = Int(min(Self.catchUpMaxSamples, max(1, (chord / Self.catchUpSpacing).rounded(.up))))
        var samples: [Sample] = []
        samples.reserveCapacity(steps)
        for step in 1..<steps {
            let t = Double(step) / Double(steps)
            let u = 1 - t
            samples.append(Sample(
                x: u * u * b.x + 2 * u * t * controlX + t * t * end.x,
                y: u * u * b.y + 2 * u * t * controlY + t * t * end.y,
                pressure: pressure(at: t)
            ))
        }
        samples.append(landing) // exactly on `end`, free of rounding
        return samples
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
