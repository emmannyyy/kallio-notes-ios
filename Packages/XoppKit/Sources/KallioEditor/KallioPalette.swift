import CoreGraphics
import XoppCore

/// One UI colour token with its light and dark value, in sRGB bytes.
public struct KallioColor: Hashable, Sendable {
    public let light: Rgba
    public let dark: Rgba

    init(_ light: UInt32, _ dark: UInt32) {
        self.light = Self.rgba(hex: light)
        self.dark = Self.rgba(hex: dark)
    }

    public func rgba(dark isDark: Bool) -> Rgba {
        isDark ? dark : light
    }

    public func cgColor(dark isDark: Bool) -> CGColor {
        let color = rgba(dark: isDark)
        return CGColor(
            srgbRed: CGFloat(color.r) / 255,
            green: CGFloat(color.g) / 255,
            blue: CGFloat(color.b) / 255,
            alpha: CGFloat(color.a) / 255
        )
    }

    private static func rgba(hex: UInt32) -> Rgba {
        Rgba(r: UInt8((hex >> 16) & 0xff), g: UInt8((hex >> 8) & 0xff), b: UInt8(hex & 0xff))
    }
}

/// The unified Kallio Notes colour tokens (UI_SPEC §3), the same on every platform.
public enum KallioPalette {
    /// Top toolbar, tab strip, docked sidebars.
    public static let bar = KallioColor(0xf7f8fa, 0x1f2430)
    /// Active tab, popovers, cards, dialogs.
    public static let surface = KallioColor(0xffffff, 0x2a3142)
    /// The same token as `surface`.
    public static let pop = surface
    /// Desk behind the pages.
    public static let canvasDesk = KallioColor(0xd5d8e0, 0x141821)
    public static let libraryBackground = KallioColor(0xf6f7f9, 0x181c26)
    /// Primary text and icons.
    public static let ink = KallioColor(0x1b1f2a, 0xf4f6fb)
    /// Secondary text.
    public static let muted = KallioColor(0x4f566a, 0xc5cada)
    /// Default toolbar button chip.
    public static let button = KallioColor(0xe8ebf1, 0x2e3648)
    /// Hovered or pressed chip.
    public static let buttonHover = KallioColor(0xdce1ea, 0x3b455c)
    /// Hairline dividers and borders.
    public static let line = KallioColor(0xdfe3ea, 0x343b4c)
    public static let accent = KallioColor(0x2f62e6, 0x3b6bf0)
    public static let onAccent = KallioColor(0xffffff, 0xffffff)
    /// Selected colour swatch outer ring.
    public static let ring = KallioColor(0x1b1f2a, 0xffffff)
    /// Destructive actions and error messages.
    public static let danger = KallioColor(0xc43737, 0xff6b6b)
    /// Document paper. Never inverted in dark mode.
    public static let page = KallioColor(0xffffff, 0xffffff)
}
