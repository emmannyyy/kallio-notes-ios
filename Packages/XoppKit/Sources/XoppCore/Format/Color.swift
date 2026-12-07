// SPDX-License-Identifier: GPL-2.0-or-later
// Derived from Xournal++ src/util/include/util/Color.h
// (https://github.com/xournalpp/xournalpp), Copyright (C) the Xournal++ authors.
// Ported to Swift for Kallio Notes, 2026. See NOTICE.md.

import Foundation

/// `#RRGGBBAA`, `#RRGGBB`, and the names Xournal++ accepts. Anything else is `fallback`.
/// Port of `format/color.ts` `parseColor`.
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
