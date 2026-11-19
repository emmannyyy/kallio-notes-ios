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

