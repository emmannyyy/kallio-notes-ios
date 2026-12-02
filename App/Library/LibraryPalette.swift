import SwiftUI

enum LibraryPalette {
    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(0x1c, 0x1c, 0x1e) : rgb(0xf6, 0xf7, 0xf9)
    }

    static func sidebar(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(0x2c, 0x2c, 0x2e) : .white
    }

    static func card(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(0x2c, 0x2c, 0x2e) : .white
    }

    static func text(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(0xf2, 0xf2, 0xf7) : rgb(0x1c, 0x1c, 0x1e)
    }

    static func muted(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(0xa1, 0xa1, 0xa6) : rgb(0x6e, 0x6e, 0x73)
    }

    static func line(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(0x3a, 0x3a, 0x3c) : rgb(0xe4, 0xe5, 0xea)
    }

    static func accent(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(0x5b, 0x8d, 0xef) : rgb(0x2f, 0x6f, 0xed)
    }

    static func folder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(0x6d, 0x93, 0xe0) : rgb(0x7a, 0xa2, 0xf7)
    }

    static func pressed(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 90 / 255, green: 156 / 255, blue: 1).opacity(0.22) : Color(red: 47 / 255, green: 111 / 255, blue: 237 / 255).opacity(0.12)
    }

    static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r / 255, green: g / 255, blue: b / 255)
    }

    #if DEBUG
    static func debugHexColors(dark: Bool) -> [String: String] {
        let scheme: ColorScheme = dark ? .dark : .light
        func hex(_ color: Color) -> String {
            let ui = UIColor(color)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            ui.getRed(&r, green: &g, blue: &b, alpha: &a)
            return String(format: "#%02x%02x%02x", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
        }
        return [
            "libBg": hex(background(scheme)),
            "libSidebar": hex(sidebar(scheme)),
            "libText": hex(text(scheme)),
            "libMuted": hex(muted(scheme)),
            "libAccent": hex(accent(scheme)),
        ]
    }
    #endif
}
