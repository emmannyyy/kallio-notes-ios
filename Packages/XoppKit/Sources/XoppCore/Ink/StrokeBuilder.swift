// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec stroke-input.md (see CLEANROOM.md).
// `extendStroke` (with its private helpers) is the clean-room part. The rest of this file is the
// owner's existing code.

import Foundation

/// Turns pen samples into a stored stroke.

/// "No width". The last point of a pressured stroke, and every point of an unpressured one.
public let noPressure = -1.0

public let fountainMin = 0.35
public let fountainMax = 1.35

public enum DrawingTool: String, Sendable {
    case pen
    case highlighter
}

public enum PenType: String, Sendable {
    case ball
    case fountain
}

public enum PressureCurve: Sendable {
    case linear
    case fountain
}

public struct Sample: Hashable, Sendable {
    public var x: Double
    public var y: Double
    /// `nil` means the device has no pressure (mouse, most fingers).
    public var pressure: Double?

    public init(x: Double, y: Double, pressure: Double?) {
        self.x = x
        self.y = y
        self.pressure = pressure
    }
}

public struct BeginOptions: Sendable {
    /// `false` ignores stylus pressure (ball pen): the stroke has one width. Default is to use it.
    public var pressure: Bool?
    /// Dash pattern in page points. Empty means solid.
    public var dashes: [Double]

    public init(pressure: Bool? = nil, dashes: [Double] = []) {
        self.pressure = pressure
        self.dashes = dashes
    }
}

/// Working stroke. Mutated in place, the way the web draft object is.
public final class StrokeDraft {
    public let tool: DrawingTool
    public let color: Rgba
    public let width: Double
    public let hasPressure: Bool
    public let dashes: [Double]
    public var points: [StrokePoint]

    public init(
        tool: DrawingTool,
        color: Rgba,
        width: Double,
        hasPressure: Bool,
        points: [StrokePoint],
        dashes: [Double] = []
    ) {
        self.tool = tool
        self.color = color
        self.width = width
        self.hasPressure = hasPressure
        self.dashes = dashes
        self.points = points
    }
}

/// Fountain pen pressure curve, as a width factor: `0.45 + 0.9 × p^0.7`, clamped to `[0.35, 1.35]`.
/// Zero stays zero: the pen is lifting, and the stroke ignores it.
public func fountainPressure(_ p: Double) -> Double {
    if !(p > 0) { return 0 }
    let curved = 0.45 + 0.9 * pow(min(1, p), 0.7)
    return min(fountainMax, max(fountainMin, curved))
}

/// Pen pressure comes from the stylus. A mouse's reported `0.5` is not a real pressure.
public func samplePressure(pointerType: String, pressure: Double, curve: PressureCurve = .linear) -> Double? {
    if pointerType != "pen" || !pressure.isFinite { return nil }
    return curve == .fountain ? fountainPressure(pressure) : pressure
}

public func beginStroke(
    _ tool: DrawingTool,
    color: Rgba,
    width: Double,
    sample: Sample,
    options: BeginOptions = BeginOptions()
) -> StrokeDraft {
    let hasPressure = tool == .pen && options.pressure != false && sample.pressure != nil
    let z = hasPressure ? sample.pressure! * width : noPressure
    let draft = StrokeDraft(
        tool: tool,
        color: color,
        width: width,
        hasPressure: hasPressure,
        points: [StrokePoint(x: sample.x, y: sample.y, z: z)],
        dashes: options.dashes
    )
    draft.points.reserveCapacity(256)
    return draft
}

/// Closer than this to the last stored point, a sample adds nothing.
private let minimumMotion = 0.3
/// A pressure width change above this is spread over intermediate points of about this step.
private let widthStep = 0.3

/// Add one pen sample to the stroke being drawn. Returns whether a point was stored for it.
/// May also store extra points before it, or change the first point (spec `stroke-input.md`).
public func extendStroke(_ draft: StrokeDraft, _ sample: Sample) -> Bool {
    guard sample.x.isFinite, sample.y.isFinite, sample.pressure?.isFinite != false else { return false }

    let width: Double
    if draft.hasPressure {
        guard let pressure = sample.pressure, pressure != 0 else { return false }
        width = pressure * draft.width
    } else {
        width = noPressure
    }
    let target = StrokePoint(x: sample.x, y: sample.y, z: width)

    // Only the last element is copied out: holding the whole array would make the append below
    // copy it, and the cost must not grow with the stroke.
    guard let previous = draft.points.last else {
        draft.points.append(target)
        return true
    }

    let distance = hypot(target.x - previous.x, target.y - previous.y)
    if distance < minimumMotion {
        // A pen pressed harder in place thickens a lone first point.
        if draft.hasPressure && draft.points.count == 1 && width > previous.z {
            draft.points[0].z = width
        }
        return false
    }

    if draft.hasPressure {
        appendWidthRamp(draft, from: previous, to: target, distance: distance)
    }
    draft.points.append(target)
    return true
}

/// Stores the intermediate points of a width jump, all those before `end` itself. Does nothing when
/// the change is small or the segment is too short to split.
private func appendWidthRamp(_ draft: StrokeDraft, from start: StrokePoint, to end: StrokePoint, distance: Double) {
    let change = end.z - start.z
    // An overflowed (infinite) distance cannot be interpolated: store the sample alone.
    guard abs(change) > widthStep, distance.isFinite else { return }
    // Enough parts for the width, but none shorter than the minimum motion. The minimum is taken
    // before converting, so a huge distance cannot overflow.
    let parts = min((abs(change) / widthStep).rounded(.up), (distance / minimumMotion).rounded(.down))
    guard parts >= 2, let count = Int(exactly: parts) else { return }

    let perPart = change / parts
    for index in 1..<count {
        let fraction = Double(index) / parts
        // Widths run one step ahead of positions: a point's width belongs to the segment it starts.
        let z = index + 1 < count ? start.z + Double(index + 1) * perPart : end.z
        draft.points.append(StrokePoint(
            x: start.x + (end.x - start.x) * fraction,
            y: start.y + (end.y - start.y) * fraction,
            z: z
        ))
    }
}

/// A dot needs two identical points. The last point has no width (`noPressure`).
public func finishStroke(_ draft: StrokeDraft, _ release: Sample?) -> Stroke {
    if draft.points.count == 1 {
        if draft.hasPressure {
            let inferred = max(draft.points[0].z, (release?.pressure ?? 0) * draft.width)
            draft.points[0].z = inferred
        }
        draft.points.append(draft.points[0])
    }
    if draft.hasPressure && !draft.points.isEmpty {
        draft.points[draft.points.count - 1].z = noPressure
    }
    return draftToModel(draft)
}

/// Wet-ink preview. Predicted samples are drawn on a copy and then discarded.
public func previewStroke(_ draft: StrokeDraft, predicted: [Sample]) -> Stroke {
    let copy = cloneDraft(draft)
    for sample in predicted { _ = extendStroke(copy, sample) }
    if copy.points.count == 1 { copy.points.append(copy.points[0]) }
    return draftToModel(copy)
}

public func cloneDraft(_ draft: StrokeDraft) -> StrokeDraft {
    StrokeDraft(
        tool: draft.tool,
        color: draft.color,
        width: draft.width,
        hasPressure: draft.hasPressure,
        points: draft.points,
        dashes: draft.dashes
    )
}

func draftToModel(_ draft: StrokeDraft) -> Stroke {
    let alpha: UInt8 = draft.tool == .highlighter ? 0x7f : 0xff
    var color = draft.color
    color.a = alpha
    return Stroke(
        tool: draft.tool.rawValue,
        color: color,
        width: draft.width,
        points: draft.points,
        fill: -1,
        cap: .round,
        dashes: draft.dashes
    )
}

/// When a pen sample happened. Never goes backwards or repeats, so a coalesced batch
/// gets strictly increasing times.
public func sampleTime(timeStamp: Double?, previous: Double, now: () -> Double = { ProcessInfo.processInfo.systemUptime * 1000 }) -> Double {
    let t: Double
    if let timeStamp, timeStamp.isFinite, timeStamp > 0 {
        t = timeStamp
    } else {
        t = now()
    }
    return t > previous ? t : previous + 0.001
}
