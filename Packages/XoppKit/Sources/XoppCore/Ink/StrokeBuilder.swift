// SPDX-License-Identifier: GPL-2.0-or-later
// Parts of this file were translated from Xournal++ (https://github.com/xournalpp/xournalpp)
// C++ to Swift and changed for Kallio Notes in 2026. Upstream source:
//   src/core/control/tools/StrokeHandler.{h,cpp}
// Copyright (C) the Xournal++ authors. See NOTICE.md.

import Foundation

/// Port of `ink/strokeInput.ts`. Turns pen samples into a stored stroke.

public let pixelMotionThreshold = 0.3
public let maxWidthVariation = 0.3
/// Xournal++ `NO_PRESSURE`. The last point of a pressured stroke, and every point of an unpressured one.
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

/// Append one sample. Matches `StrokeHandler::paintTo`.
/// Returns whether a point was stored.
public func extendStroke(_ draft: StrokeDraft, _ sample: Sample) -> Bool {
    if !sample.x.isFinite || !sample.y.isFinite { return false }
    if let pressure = sample.pressure, !pressure.isFinite { return false }
    if draft.hasPressure && (sample.pressure == nil || sample.pressure == 0) { return false }
    let z = draft.hasPressure ? sample.pressure! * draft.width : noPressure
    if !draft.points.isEmpty {
        let last = draft.points[draft.points.count - 1]
        let distance = hypot(sample.x - last.x, sample.y - last.y)
        if distance < pixelMotionThreshold {
            if draft.points.count == 1 && draft.hasPressure && last.z < z {
                draft.points[0].z = z
            }
            return false
        }
        if draft.hasPressure {
            let widthDelta = z - last.z
            if abs(widthDelta) > maxWidthVariation {
                let nbSteps = min(
                    Int(ceil(abs(widthDelta) / maxWidthVariation)),
                    Int(floor(distance / pixelMotionThreshold))
                )
                if nbSteps >= 2 {
                    let step = 1.0 / Double(nbSteps)
                    let ix = (sample.x - last.x) * step
                    let iy = (sample.y - last.y) * step
                    let iz = widthDelta * step
                    var cx = last.x
                    var cy = last.y
                    var cz = last.z + iz
                    for _ in 1..<nbSteps {
                        cx += ix
                        cy += iy
                        cz += iz
                        draft.points.append(StrokePoint(x: cx, y: cy, z: cz))
                    }
                }
            }
        }
    }
    draft.points.append(StrokePoint(x: sample.x, y: sample.y, z: z))
    return true
}

/// A dot needs two identical points. The last pressure width is `NO_PRESSURE`.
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
