import Foundation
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
}

struct ReplayFile {
    var strokes: [ReplayStroke]
    /// A finger pan, in points, that the pen then lands on. Used by the palm-rollback replay.
    var panPoints: Double?
    var panAgeMs: Double?
}

enum StrokeReplay {
    static func load(named name: String) -> ReplayFile? {
        guard let url = url(named: name), let data = try? Data(contentsOf: url) else { return nil }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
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

    private static func byte(_ values: [Any], _ index: Int) -> UInt8 {
        let number = (values[index] as? NSNumber)?.intValue ?? 0
        return UInt8(clamping: number)
    }
}
