import Foundation
import XoppCore

/// A recorded stroke. Samples are page points. `time` is milliseconds from the start of the file.
struct ReplayStroke {
    var tool: DrawingTool
    var color: Rgba
    var width: Double
    var page: Int
    var samples: [InkSample]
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
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let strokes = root["strokes"] as? [[String: Any]] else { return nil }
        let parsed = strokes.compactMap(parse)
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
            return InkSample(x: x, y: y, time: time, pressure: pressure)
        }
        guard points.count >= 2 else { return nil }
        return ReplayStroke(tool: tool, color: color, width: width, page: page, samples: points)
    }

    private static func byte(_ values: [Any], _ index: Int) -> UInt8 {
        let number = (values[index] as? NSNumber)?.intValue ?? 0
        return UInt8(clamping: number)
    }
}
