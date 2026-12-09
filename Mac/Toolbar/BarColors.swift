import KallioEditor
import SwiftUI
import XoppCore

/// The UI_SPEC §3 tokens as SwiftUI colours for the current appearance.
struct BarColors {
    let isDark: Bool

    init(_ scheme: ColorScheme) {
        isDark = scheme == .dark
    }

    private func color(_ token: KallioColor) -> Color {
        Color(rgba: token.rgba(dark: isDark))
    }

    var bar: Color { color(KallioPalette.bar) }
    var surface: Color { color(KallioPalette.surface) }
    var ink: Color { color(KallioPalette.ink) }
    var muted: Color { color(KallioPalette.muted) }
    /// Secondary text inside a popover. A popover is a translucent material over white paper, so
    /// in dark mode the muted token washes out: the primary ink stays crisp there (card 014).
    var popoverMuted: Color { isDark ? Color(rgba: KallioPalette.ink.dark) : muted }
    var button: Color { color(KallioPalette.button) }
    var buttonHover: Color { color(KallioPalette.buttonHover) }
    var line: Color { color(KallioPalette.line) }
    var accent: Color { color(KallioPalette.accent) }
    var onAccent: Color { color(KallioPalette.onAccent) }
    var ring: Color { color(KallioPalette.ring) }
    var danger: Color { color(KallioPalette.danger) }
    var page: Color { color(KallioPalette.page) }
}

extension Color {
    /// A stored Xournal++ colour (bytes) as a SwiftUI colour.
    init(rgba: Rgba) {
        self.init(
            .sRGB,
            red: Double(rgba.r) / 255,
            green: Double(rgba.g) / 255,
            blue: Double(rgba.b) / 255,
            opacity: Double(rgba.a) / 255
        )
    }
}

extension Rgba {
    /// The sRGB colour well value of a [`Color`], or nil when AppKit cannot convert it.
    init?(_ color: Color) {
        guard let converted = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        func byte(_ value: CGFloat) -> UInt8 {
            UInt8(max(0, min(255, (value * 255).rounded())))
        }
        self.init(
            r: byte(converted.redComponent),
            g: byte(converted.greenComponent),
            b: byte(converted.blueComponent),
            a: 255
        )
    }

    /// The same colour with full alpha, for comparisons and for ink that must stay opaque.
    var opaque: Rgba { XoppCore.opaque(self) }
}
