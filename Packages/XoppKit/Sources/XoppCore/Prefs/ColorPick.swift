import Foundation

/// The logic behind the custom colour picker (CLR-01): typed hex codes, hue/saturation/brightness,
/// and the recently used custom colours. Everything stays in bytes (`Rgba`), so a picked colour
/// reaches the `.xopp` file exactly.

/// What a typed hex code means: the colour, always opaque, and whether it also named an opacity.
/// Pen, highlighter and text opacity are fixed by the tool when saved, so a typed one is not used.
public struct HexInput: Equatable, Sendable {
    public var color: Rgba
    public var ignoredAlpha: Bool

    public init(color: Rgba, ignoredAlpha: Bool = false) {
        self.color = color
        self.ignoredAlpha = ignoredAlpha
    }
}

/// `#RGB`, `#RRGGBB` or `#RRGGBBAA`, with or without `#`, any case. Anything else is nil.
public func parseHexInput(_ raw: String) -> HexInput? {
    var text = Substring(raw.trimmingCharacters(in: .whitespacesAndNewlines))
    if text.first == "#" { text = text.dropFirst() }
    // `isHexDigit` also accepts full-width forms, which `Int(radix:)` does not.
    guard [3, 6, 8].contains(text.count), text.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
    let digits = text.count == 3 ? text.map { "\($0)\($0)" }.joined() : String(text)
    guard let value = UInt32(digits, radix: 16) else { return nil }
    let rgb = digits.count == 8 ? value >> 8 : value
    return HexInput(
        color: Rgba(r: UInt8((rgb >> 16) & 255), g: UInt8((rgb >> 8) & 255), b: UInt8(rgb & 255)),
        ignoredAlpha: digits.count == 8 && value & 255 != 255
    )
}

/// Hue in degrees (0 up to 360), saturation and brightness from 0 to 1.
public struct Hsv: Equatable, Sendable {
    public var h: Double
    public var s: Double
    public var v: Double

    public init(h: Double, s: Double, v: Double) {
        self.h = h
        self.s = s
        self.v = v
    }
}

public func rgbToHsv(_ color: Rgba) -> Hsv {
    let r = Double(color.r) / 255
    let g = Double(color.g) / 255
    let b = Double(color.b) / 255
    let high = max(r, g, b)
    let delta = high - min(r, g, b)
    var h = 0.0
    if delta > 0 {
        if high == r {
            h = (g - b) / delta
        } else if high == g {
            h = (b - r) / delta + 2
        } else {
            h = (r - g) / delta + 4
        }
        h *= 60
        if h < 0 { h += 360 }
    }
    return Hsv(h: h, s: high > 0 ? delta / high : 0, v: high)
}

/// Rounds to the nearest byte, so `hsvToRgb(rgbToHsv(c)) == c` for every opaque colour.
public func hsvToRgb(_ hsv: Hsv) -> Rgba {
    func unit(_ value: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : 0
    }
    var hue = hsv.h.isFinite ? hsv.h.truncatingRemainder(dividingBy: 360) : 0
    if hue < 0 { hue += 360 }
    let s = unit(hsv.s)
    let v = unit(hsv.v)
    func channel(_ offset: Double) -> UInt8 {
        let k = (offset + hue / 60).truncatingRemainder(dividingBy: 6)
        let value = v - v * s * max(0, min(k, 4 - k, 1))
        return UInt8((value * 255).rounded())
    }
    return Rgba(r: channel(5), g: channel(3), b: channel(1))
}

// MARK: - Recently used custom colours

/// A new key (nothing else reads it): a JSON list of `#rrggbbaa`, newest first.
public let prefRecentColors = "xournal-recent-colors"
public let maxRecentColors = 8

private func isPaletteColor(_ color: Rgba) -> Bool {
    paletteColors.contains { $0.color == opaque(color) }
}

/// `color` moved to the front. The fixed palette colours are not recorded.
public func addRecentColor(_ color: Rgba, to recent: [Rgba]) -> [Rgba] {
    let next = opaque(color)
    guard !isPaletteColor(next) else { return recent }
    return Array(([next] + recent.filter { opaque($0) != next }).prefix(maxRecentColors))
}

/// Broken entries, repeats and palette colours are dropped.
public func storedRecentColors(_ raw: String) -> [Rgba] {
    let parsed = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [Any] ?? []
    var colors: [Rgba] = []
    for entry in parsed {
        guard let text = entry as? String, let input = parseHexInput(text) else { continue }
        if !isPaletteColor(input.color), !colors.contains(input.color) { colors.append(input.color) }
    }
    return Array(colors.prefix(maxRecentColors))
}

public func recentColorsToPref(_ colors: [Rgba]) -> String {
    let list = colors.map { formatXoppColor($0, alpha: 255) }
    guard let data = try? JSONSerialization.data(withJSONObject: list),
          let text = String(data: data, encoding: .utf8) else { return "" }
    return text
}
