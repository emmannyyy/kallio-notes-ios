import Foundation

/// Pen and highlighter favourites. Port of `storedPresets` / `presetsToPref` in `ui/prefs.ts`.

public struct WidthRange: Equatable, Sendable {
    public var min: Double
    public var max: Double
    public var step: Double

    public init(min: Double, max: Double, step: Double) {
        self.min = min
        self.max = max
        self.step = step
    }
}

public struct ToolPresets: Equatable, Sendable {
    public var colors: [Rgba]
    public var sizes: [Double]

    public init(colors: [Rgba], sizes: [Double]) {
        self.colors = colors
        self.sizes = sizes
    }
}

public let penWidthRange = WidthRange(min: 0.2, max: 12, step: 0.05)
public let highlighterWidthRange = WidthRange(min: 1, max: 40, step: 0.5)

public let defaultPenPresets = ToolPresets(
    colors: [
        Rgba(r: 0x33, g: 0x33, b: 0xcc),
        Rgba(r: 0, g: 0, b: 0),
        Rgba(r: 255, g: 0, b: 0),
        Rgba(r: 0, g: 128, b: 0),
        Rgba(r: 255, g: 128, b: 0),
    ],
    sizes: [0.85, 1.41, 2.26]
)

public let defaultHighlighterPresets = ToolPresets(
    colors: [
        Rgba(r: 255, g: 255, b: 0),
        Rgba(r: 0, g: 255, b: 0),
        Rgba(r: 0, g: 192, b: 255),
        Rgba(r: 255, g: 0, b: 255),
        Rgba(r: 255, g: 128, b: 0),
    ],
    sizes: [2.83, 8.5, 19.84]
)

public let paletteColors: [(name: String, color: Rgba)] = [
    ("Black", Rgba(r: 0, g: 0, b: 0)),
    ("Green", Rgba(r: 0, g: 128, b: 0)),
    ("Light Blue", Rgba(r: 0, g: 192, b: 255)),
    ("Light Green", Rgba(r: 0, g: 255, b: 0)),
    ("Blue", Rgba(r: 51, g: 51, b: 204)),
    ("Gray", Rgba(r: 128, g: 128, b: 128)),
    ("Red", Rgba(r: 255, g: 0, b: 0)),
    ("Magenta", Rgba(r: 255, g: 0, b: 255)),
    ("Orange", Rgba(r: 255, g: 128, b: 0)),
    ("Yellow", Rgba(r: 255, g: 255, b: 0)),
    ("White", Rgba(r: 255, g: 255, b: 255)),
]

public let prefToolbarHidden = "xournal-toolbar-hidden"
public let prefPenPresets = "xournal-pen-presets"
public let prefHighlighterPresets = "xournal-highlighter-presets"
public let prefPenColor = "xournal-pen-color"
public let prefHighlighterColor = "xournal-highlighter-color"
public let prefPenWidth = "xournal-pen-width"
public let prefHighlighterWidth = "xournal-highlighter-width"
/// Line style per tool (`solid`, `dot`, `dash`, `dashdot`), same keys as the web. Shapes use the pen's.
public let prefPenLineStyle = "xournal-pen-line-style"
public let prefHighlighterLineStyle = "xournal-highlighter-line-style"

/// Missing or unknown values mean whole-stroke erase, which is the default.
public func storedEraserMode(_ raw: String) -> String {
    raw == "standard" ? "standard" : "stroke"
}

public func colorToHex(_ color: Rgba) -> String {
    func hex(_ n: UInt8) -> String {
        String(format: "%02x", n)
    }
    return "#\(hex(color.r))\(hex(color.g))\(hex(color.b))"
}

public func hexToColor(_ raw: String) -> Rgba? {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.count == 7, text.hasPrefix("#") else { return nil }
    let digits = text.dropFirst()
    guard digits.allSatisfy({ $0.isHexDigit }), let value = Int(digits, radix: 16) else { return nil }
    return Rgba(r: UInt8((value >> 16) & 255), g: UInt8((value >> 8) & 255), b: UInt8(value & 255), a: 255)
}

public func storedColor(_ raw: String, fallback: Rgba) -> Rgba {
    hexToColor(raw) ?? fallback
}

/// A saved width is kept when it is finite and between 0 and 100. Anything else is the fallback.
public func storedWidth(_ raw: String, fallback: Double) -> Double {
    let number = Double(raw)
    guard let number, number.isFinite, number > 0, number < 100 else { return fallback }
    return number
}

/// The pen when none was chosen: an even-width ball pen.
public let defaultPenType = PenType.ball

/// The pen a saved `xournal-pen-type` value means. The app writes that key only when the user picks
/// a pen, so a saved value is kept and an absent (or unknown) one is the default.
public func storedPenType(_ raw: String?) -> PenType {
    raw.flatMap(PenType.init(rawValue:)) ?? defaultPenType
}

public func colorName(_ color: Rgba) -> String {
    paletteColors.first { $0.color.r == color.r && $0.color.g == color.g && $0.color.b == color.b }?.name
        ?? colorToHex(color)
}

/// Slots that are missing or broken fall back one by one to the defaults.
public func storedPresets(_ raw: String, fallback: ToolPresets, range: WidthRange) -> ToolPresets {
    let parsed = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any]
    let colors = parsed?["colors"] as? [Any] ?? []
    let sizes = parsed?["sizes"] as? [Any] ?? []
    return ToolPresets(
        colors: fallback.colors.enumerated().map { index, color in
            guard colors.indices.contains(index), let text = colors[index] as? String else { return color }
            return hexToColor(text) ?? color
        },
        sizes: fallback.sizes.enumerated().map { index, size in
            guard sizes.indices.contains(index), let number = sizes[index] as? Double ?? (sizes[index] as? Int).map(Double.init) else {
                return size
            }
            return number.isFinite && number >= range.min && number <= range.max ? number : size
        }
    )
}

public func presetsToPref(_ presets: ToolPresets) -> String {
    let object: [String: Any] = [
        "colors": presets.colors.map { colorToHex($0) },
        "sizes": presets.sizes,
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
          let text = String(data: data, encoding: .utf8) else { return "" }
    return text
}

public protocol PrefReading {
    func read(_ key: String) throws -> String?
    func write(_ key: String, _ value: String) throws
}

public func readPref(_ store: PrefReading, _ key: String, fallback: String = "") -> String {
    (try? store.read(key)) ?? fallback
}

public func writePref(_ store: PrefReading, _ key: String, _ value: String) {
    try? store.write(key, value)
}

public struct UserDefaultsPrefs: PrefReading {
    public init() {}

    public func read(_ key: String) throws -> String? {
        UserDefaults.standard.string(forKey: key)
    }

    public func write(_ key: String, _ value: String) throws {
        UserDefaults.standard.set(value, forKey: key)
    }
}
