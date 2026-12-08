#if DEBUG
import Foundation
import KallioEditor
import XoppCore

/// A recorded stroke. Samples are page points. `time` is milliseconds from the start of the file.
struct ReplayUpdate {
    var index: Int
    var pressure: Double
    /// Apply once this many samples have been stored. Ignored when `afterAll` is set.
    var at: Int
    /// Apply after every other update, so a dropped sample cannot be hidden by a later rewrite.
    var afterAll: Bool
}

struct ReplayStroke {
    var tool: DrawingTool
    var color: Rgba
    var width: Double
    var page: Int
    var samples: [InkSample]
    /// One predicted group per sample. Empty groups draw no tail.
    var predicted: [[InkSample]] = []
    var updates: [ReplayUpdate] = []
    /// Fed to the eraser instead of the pen. The canvas's current mode and size are used.
    var erases = false
    /// Milliseconds to rest at the end of the stroke before pen-up. Hold-to-snap uses this.
    var restMs: Double = 0
    /// When set, the stroke is placed this many page points from the ruler's top edge.
    var edgeOffset: Double?
}

struct ReplayFile {
    var strokes: [ReplayStroke]
    /// A finger pan, in points, that the pen then lands on. Used by the palm-rollback replay.
    var panPoints: Double?
    var panAgeMs: Double?
}

enum StrokeReplay {
    static func load(named name: String) -> ReplayFile? {
        if let url = url(named: name),
           let data = try? Data(contentsOf: url),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let strokes = root["strokes"] as? [[String: Any]] ?? []
            let parsed: [ReplayStroke]
            if let script = root["script"] as? String {
                parsed = generated(script)
            } else {
                parsed = strokes.compactMap(parse)
            }
            guard !parsed.isEmpty else { return nil }
            let palm = root["palm"] as? [String: Any]
            return ReplayFile(
                strokes: parsed,
                panPoints: (palm?["pan"] as? NSNumber)?.doubleValue,
                panAgeMs: (palm?["delayMs"] as? NSNumber)?.doubleValue
            )
        }
        let parsed = generated(name)
        guard !parsed.isEmpty else { return nil }
        return ReplayFile(strokes: parsed)
    }

    private static func url(named name: String) -> URL? {
        let bundle = Bundle.main
        let subdirectories = ["Replays", "Debug/Replays", "App/Debug/Replays", nil as String?]
        for subdirectory in subdirectories {
            if let url = bundle.url(forResource: name, withExtension: "json", subdirectory: subdirectory) {
                return url
            }
        }
        return nil
    }

    private static func parse(_ object: [String: Any]) -> ReplayStroke? {
        guard let toolName = object["tool"] as? String,
              let tool = DrawingTool(rawValue: toolName),
              let width = (object["width"] as? NSNumber)?.doubleValue,
              let colorValues = object["color"] as? [Any],
              colorValues.count >= 3,
              let samples = object["samples"] as? [[String: Any]] else { return nil }
        let color = Rgba(
            r: byte(colorValues, 0),
            g: byte(colorValues, 1),
            b: byte(colorValues, 2),
            a: colorValues.count > 3 ? byte(colorValues, 3) : 255
        )
        let page = object["page"] as? Int ?? 0
        let points: [InkSample] = samples.compactMap { sample in
            guard let x = (sample["x"] as? NSNumber)?.doubleValue,
                  let y = (sample["y"] as? NSNumber)?.doubleValue else { return nil }
            let time = (sample["t"] as? NSNumber)?.doubleValue ?? 0
            let pressure = (sample["p"] as? NSNumber)?.doubleValue
            let estimate = (sample["e"] as? NSNumber)?.intValue
            return InkSample(x: x, y: y, time: time, pressure: pressure, estimateIndex: estimate)
        }
        guard points.count >= 2 else { return nil }
        let predicted: [[InkSample]] = samples.map { sample in
            guard let group = sample["pred"] as? [[String: Any]] else { return [] }
            return group.compactMap { item in
                guard let x = (item["x"] as? NSNumber)?.doubleValue,
                      let y = (item["y"] as? NSNumber)?.doubleValue else { return nil }
                let pressure = (item["p"] as? NSNumber)?.doubleValue
                return InkSample(x: x, y: y, time: 0, pressure: pressure)
            }
        }
        return ReplayStroke(tool: tool, color: color, width: width, page: page, samples: points, predicted: predicted)
    }

    /// Short synthetic strokes the UI tests replay. Kept in code so a 70-point file is not handwritten JSON.
    private static func generated(_ script: String) -> [ReplayStroke] {
        switch script {
        case "estimates":
            return [estimateForceStroke()]
        case "strong-tail":
            return [strongTailStroke()]
        case "erase-split":
            return eraseSplit()
        case "erase-highlighter-only":
            return eraseHighlighterOnly()
        case "erase-squiggle":
            return eraseSquiggle()
        case "erase-dense":
            return eraseDense()
        case "hold-circle":
            return [roughCircle(restMs: 600)]
        case "hold-circle-short":
            return [roughCircle(restMs: 300)]
        case "hold-triangle":
            return [roughTriangle()]
        case "hold-curve":
            return [roughCurve()]
        case "ruler-lock":
            return [rulerWobble(offset: -5), rulerWobble(offset: -40)]
        case "ruler-body":
            // The Pencil starting on the ruler itself, near its top edge.
            return [rulerWobble(offset: 6)]
        case "highlighter-noisy":
            return [noisyHighlighter()]
        default:
            return []
        }
    }

    /// Seventy samples. The first three report force 0 and still keep their position.
    /// Corrections arrive six samples later, after those points are baked, and free the slot.
    /// Sample 30 does not move; its correction is applied last and must not rewrite the next point.
    private static func estimateForceStroke() -> ReplayStroke {
        var x = 40.0
        var samples: [InkSample] = []
        var updates: [ReplayUpdate] = []
        let count = 70
        for i in 0..<count {
            let drop = i == 30
            if i > 0, !drop { x += 6 }
            let pressure = i < 3 ? 0.0 : 0.25
            samples.append(
                InkSample(x: x, y: 140, time: Double(i) * 8, pressure: pressure, estimateIndex: i + 1)
            )
            if drop {
                updates.append(ReplayUpdate(index: i + 1, pressure: 0.08, at: count + 5, afterAll: true))
            } else {
                updates.append(ReplayUpdate(index: i + 1, pressure: 0.7, at: i + 6, afterAll: false))
            }
        }
        return ReplayStroke(
            tool: .pen,
            color: Rgba(r: 20, g: 20, b: 20),
            width: 2,
            page: 0,
            samples: samples,
            updates: updates
        )
    }

    /// A straight stroke whose prediction sits ahead of the pen. Strong must not hook back to the nib.
    private static func strongTailStroke() -> ReplayStroke {
        var samples: [InkSample] = []
        var predicted: [[InkSample]] = []
        for i in 0..<16 {
            let x = 40.0 + Double(i) * 18
            samples.append(InkSample(x: x, y: 180, time: Double(i) * 8, pressure: 0.6))
            predicted.append([InkSample(x: x + 36, y: 180, time: 0, pressure: 0.6)])
        }
        return ReplayStroke(
            tool: .pen,
            color: Rgba(r: 0x33, g: 0x33, b: 0xcc),
            width: 1.5,
            page: 0,
            samples: samples,
            predicted: predicted
        )
    }

    /// A horizontal pen line, then a vertical eraser pass through its middle.
    private static func eraseSplit() -> [ReplayStroke] {
        let blue = Rgba(r: 0x33, g: 0x33, b: 0xcc)
        var line: [InkSample] = []
        for i in 0...44 {
            line.append(InkSample(x: 40 + Double(i) * 10, y: 200, time: Double(i) * 8, pressure: 0.5))
        }
        var pass: [InkSample] = []
        for i in 0...20 {
            pass.append(InkSample(x: 250, y: 160 + Double(i) * 4, time: Double(i) * 8))
        }
        return [
            ReplayStroke(tool: .pen, color: blue, width: 1.41, page: 0, samples: line),
            ReplayStroke(tool: .pen, color: blue, width: 8.5, page: 0, samples: pass, erases: true),
        ]
    }

    /// A pen line and a highlighter line, then one eraser pass down through both (ERS-04).
    private static func eraseHighlighterOnly() -> [ReplayStroke] {
        let blue = Rgba(r: 0x33, g: 0x33, b: 0xcc)
        let yellow = Rgba(r: 0xff, g: 0xff, b: 0x00)
        var pen: [InkSample] = []
        var marker: [InkSample] = []
        for i in 0...30 {
            pen.append(InkSample(x: 100 + Double(i) * 10, y: 200, time: Double(i) * 8, pressure: 0.5))
            marker.append(InkSample(x: 100 + Double(i) * 10, y: 260, time: Double(i) * 8, pressure: 0.5))
        }
        var pass: [InkSample] = []
        for i in 0...40 {
            pass.append(InkSample(x: 250, y: 170 + Double(i) * 3, time: Double(i) * 8))
        }
        return [
            ReplayStroke(tool: .pen, color: blue, width: 1.41, page: 0, samples: pen),
            ReplayStroke(tool: .highlighter, color: yellow, width: 8.5, page: 0, samples: marker),
            ReplayStroke(tool: .pen, color: blue, width: 8.5, page: 0, samples: pass, erases: true),
        ]
    }

    /// Two pen strokes under a fast hatch. The hatch is a squiggle and must not be kept.
    private static func eraseSquiggle() -> [ReplayStroke] {
        let blue = Rgba(r: 0x33, g: 0x33, b: 0xcc)
        let top = strokeLine(x0: 12, y0: 22, x1: 68, y1: 24, color: blue)
        let bottom = strokeLine(x0: 12, y0: 58, x1: 68, y1: 60, color: blue)
        var hatch: [InkSample] = []
        var n = 0
        for row in 0..<14 {
            let y = Double(row * 6 + 10)
            let xs: [Double]
            if row % 2 == 0 {
                xs = stride(from: 10, through: 70, by: 3).map { Double($0) }
            } else {
                xs = stride(from: 70, through: 10, by: -3).map { Double($0) }
            }
            for x in xs {
                hatch.append(InkSample(x: x, y: y, time: Double(n) * 2, pressure: 0.6))
                n += 1
            }
        }
        return [
            top,
            bottom,
            ReplayStroke(tool: .pen, color: blue, width: 1.2, page: 0, samples: hatch),
        ]
    }

    /// Short strokes in one band, then one eraser drag through all of them.
    private static func eraseDense() -> [ReplayStroke] {
        let blue = Rgba(r: 0x33, g: 0x33, b: 0xcc)
        var strokes: [ReplayStroke] = []
        for i in 0..<16 {
            let x = 50 + Double(i) * 28
            strokes.append(strokeLine(x0: x, y0: 198, x1: x + 22, y1: 202, color: blue))
        }
        var pass: [InkSample] = []
        var x = 30.0
        var n = 0
        while x <= 530 {
            pass.append(InkSample(x: x, y: 200, time: Double(n) * 8))
            x += 12
            n += 1
        }
        strokes.append(ReplayStroke(tool: .pen, color: blue, width: 8.5, page: 0, samples: pass, erases: true))
        return strokes
    }

    private static func strokeLine(x0: Double, y0: Double, x1: Double, y1: Double, color: Rgba) -> ReplayStroke {
        ReplayStroke(
            tool: .pen,
            color: color,
            width: 1.41,
            page: 0,
            samples: [
                InkSample(x: x0, y: y0, time: 0, pressure: 0.5),
                InkSample(x: (x0 + x1) / 2, y: (y0 + y1) / 2, time: 8, pressure: 0.5),
                InkSample(x: x1, y: y1, time: 16, pressure: 0.5),
            ]
        )
    }

    /// The web hold-shape circle: 48 steps, radius about 80, a few points of wobble.
    private static func roughCircle(restMs: Double) -> ReplayStroke {
        let cx = 220.0
        let cy = 280.0
        var samples = [InkSample(x: cx + 80, y: cy, time: 0, pressure: 0.55)]
        for i in 1...48 {
            let t = (Double(i) / 48) * Double.pi * 2
            let x = cx + (80 + sin(Double(i) * 1.3) * 3) * cos(t)
            let y = cy + (78 + cos(Double(i) * 1.7) * 3) * sin(t)
            samples.append(InkSample(x: x, y: y, time: Double(i) * 16, pressure: 0.55))
        }
        return ReplayStroke(
            tool: .pen,
            color: Rgba(r: 0x33, g: 0x33, b: 0xcc),
            width: 1.41,
            page: 0,
            samples: samples,
            restMs: restMs
        )
    }

    /// SHP-12/13 (spec §9.3): a hand-drawn triangle held at the end, so hold-to-snap makes a
    /// `kshape="poly"` triangle with corners near (150, 430), (360, 470) and (295, 640).
    private static func roughTriangle() -> ReplayStroke {
        let corners = [(150.0, 430.0), (360.0, 470.0), (295.0, 640.0), (150.0, 430.0)]
        var samples: [InkSample] = []
        var time = 0.0
        for edge in 0..<3 {
            let (x0, y0) = corners[edge]
            let (x1, y1) = corners[edge + 1]
            for i in 0..<24 where edge == 0 || i > 0 {
                let t = Double(i) / 24
                let wobble = sin(Double(samples.count) * 1.9) * 0.7
                samples.append(InkSample(x: x0 + (x1 - x0) * t + wobble, y: y0 + (y1 - y0) * t - wobble, time: time, pressure: 0.55))
                time += 16
            }
        }
        samples.append(InkSample(x: 150, y: 430, time: time, pressure: 0.55))
        return ReplayStroke(tool: .pen, color: Rgba(r: 0x33, g: 0x33, b: 0xcc), width: 2.26, page: 0, samples: samples, restMs: 650)
    }

    /// SHP-15 (spec §5): a gently curved stroke held at the end snaps to a `kshape="curve"`.
    private static func roughCurve() -> ReplayStroke {
        var samples: [InkSample] = []
        for i in 0...60 {
            let t = Double(i) / 60
            let x = 150 + 300 * t + sin(Double(i) * 1.7) * 0.6
            let y = 600 - 320 * t * (1 - t) + cos(Double(i) * 1.3) * 0.6
            samples.append(InkSample(x: x, y: y, time: Double(i) * 16, pressure: 0.55))
        }
        return ReplayStroke(tool: .pen, color: Rgba(r: 0x16, g: 0xa3, b: 0x4a), width: 2.26, page: 0, samples: samples, restMs: 650)
    }

    /// X values sit on a horizontal ruler. Y is filled from the live ruler at replay time.
    private static func rulerWobble(offset: Double) -> ReplayStroke {
        var samples: [InkSample] = []
        for i in 0...24 {
            samples.append(InkSample(x: 140 + Double(i) * 10, y: 200, time: Double(i) * 12, pressure: 0.5))
        }
        return ReplayStroke(
            tool: .pen,
            color: Rgba(r: 0x33, g: 0x33, b: 0xcc),
            width: 2,
            page: 0,
            samples: samples,
            edgeOffset: offset
        )
    }

    /// Noisy horizontal highlighter stroke used to verify `HLT-05` stabiliser smoothing.
    private static func noisyHighlighter() -> ReplayStroke {
        var samples: [InkSample] = []
        for i in 0...40 {
            let jitter = (i % 2 == 0 ? 1.0 : -1.0) * (i == 0 || i == 40 ? 0.0 : 6.0)
            samples.append(InkSample(x: 60 + Double(i) * 8, y: 220 + jitter, time: Double(i) * 8))
        }
        return ReplayStroke(
            tool: .highlighter,
            color: Rgba(r: 0xff, g: 0xff, b: 0x00, a: 0x7f),
            width: 8.5,
            page: 0,
            samples: samples
        )
    }

    private static func byte(_ values: [Any], _ index: Int) -> UInt8 {
        let number = (values[index] as? NSNumber)?.intValue ?? 0
        return UInt8(clamping: number)
    }
}
#endif
