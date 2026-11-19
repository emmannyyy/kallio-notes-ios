import Foundation

/// Port of `format/color.ts`. Components are bytes, as Xournal++ stores them.
public struct Rgba: Hashable, Sendable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8
    public var a: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8, a: UInt8 = 255) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }
}

public let black = Rgba(r: 0, g: 0, b: 0)
public let white = Rgba(r: 255, g: 255, b: 255)
public let silver = Rgba(r: 0xbd, g: 0xbd, b: 0xbd)
public let dodgerBlue = Rgba(r: 0x40, g: 0xa0, b: 0xff)
public let deepPink = Rgba(r: 0xff, g: 0x00, b: 0x80)
public let darkSlate = Rgba(r: 0x43, g: 0x43, b: 0x43)
public let midnightBlue = Rgba(r: 0x22, g: 0x00, b: 0x80)

public func opaque(_ color: Rgba) -> Rgba {
    Rgba(r: color.r, g: color.g, b: color.b, a: 255)
}

public func isLight(_ color: Rgba) -> Bool {
    Int(color.r) + Int(color.g) + Int(color.b) > 0x180
}

/// `#RRGGBBAA`, `#RRGGBB`, and the names Xournal++ accepts. Anything else is `fallback`.
public func parseColor(_ raw: String?, fallback: Rgba) -> Rgba {
    guard let raw else { return fallback }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return fallback }
    if let named = namedColors[trimmed.lowercased()] { return named }
    guard trimmed.first == "#" else { return fallback }
    let hex = String(trimmed.dropFirst())
    guard !hex.isEmpty, hex.allSatisfy(\.isHexDigit), let n = UInt32(hex, radix: 16) else { return fallback }
    if hex.count == 8 {
        return Rgba(
            r: UInt8((n >> 24) & 255),
            g: UInt8((n >> 16) & 255),
            b: UInt8((n >> 8) & 255),
            a: UInt8(n & 255)
        )
    }
    if hex.count == 6 {
        return Rgba(
            r: UInt8((n >> 16) & 255),
            g: UInt8((n >> 8) & 255),
            b: UInt8(n & 255),
            a: 255
        )
    }
    return fallback
}

private let namedColors: [String: Rgba] = [
    "black": black,
    "white": white,
    "blue": Rgba(r: 0xa0, g: 0xe8, b: 0xff),
    "pink": Rgba(r: 0xff, g: 0xc0, b: 0xd4),
    "green": Rgba(r: 0x80, g: 0xff, b: 0xc0),
    "orange": Rgba(r: 0xff, g: 0xc0, b: 0x80),
    "yellow": Rgba(r: 0xff, g: 0xff, b: 0x80),
    "red": Rgba(r: 0xff, g: 0, b: 0),
    "gray": Rgba(r: 0x80, g: 0x80, b: 0x80),
    "grey": Rgba(r: 0x80, g: 0x80, b: 0x80),
    "lightblue": Rgba(r: 0, g: 0xbf, b: 0xff),
    "lightgreen": Rgba(r: 0, g: 0xff, b: 0),
    "magenta": Rgba(r: 0xff, g: 0, b: 0xff),
]
