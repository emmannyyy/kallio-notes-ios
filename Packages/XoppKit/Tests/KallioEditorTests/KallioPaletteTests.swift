import KallioEditor
import XCTest
import XoppCore

final class KallioPaletteTests: XCTestCase {
    /// UI_SPEC §3, token by token: light, dark.
    func testTokensEqualTheSpec() {
        let spec: [(String, KallioColor, String, String)] = [
            ("bar", KallioPalette.bar, "#f7f8fa", "#1f2430"),
            ("surface", KallioPalette.surface, "#ffffff", "#2a3142"),
            ("pop", KallioPalette.pop, "#ffffff", "#2a3142"),
            ("canvas-desk", KallioPalette.canvasDesk, "#d5d8e0", "#141821"),
            ("lib-bg", KallioPalette.libraryBackground, "#f6f7f9", "#181c26"),
            ("ink", KallioPalette.ink, "#1b1f2a", "#f4f6fb"),
            ("muted", KallioPalette.muted, "#4f566a", "#c5cada"),
            ("btn", KallioPalette.button, "#e8ebf1", "#2e3648"),
            ("btn-hover", KallioPalette.buttonHover, "#dce1ea", "#3b455c"),
            ("line", KallioPalette.line, "#dfe3ea", "#343b4c"),
            ("accent", KallioPalette.accent, "#2f62e6", "#3b6bf0"),
            ("on-accent", KallioPalette.onAccent, "#ffffff", "#ffffff"),
            ("ring", KallioPalette.ring, "#1b1f2a", "#ffffff"),
            ("danger", KallioPalette.danger, "#c43737", "#ff6b6b"),
            ("page", KallioPalette.page, "#ffffff", "#ffffff"),
        ]
        for (name, token, light, dark) in spec {
            XCTAssertEqual(hex(token.rgba(dark: false)), light, "\(name) light")
            XCTAssertEqual(hex(token.rgba(dark: true)), dark, "\(name) dark")
            XCTAssertEqual(token.light.a, 255, name)
            XCTAssertEqual(token.dark.a, 255, name)
        }
    }

    func testCGColorIsSRGB() throws {
        let color = KallioPalette.accent.cgColor(dark: false)
        let components = try XCTUnwrap(color.components)
        XCTAssertEqual(color.colorSpace?.name, CGColorSpace.sRGB)
        XCTAssertEqual(components[0], 0x2f / 255.0, accuracy: 1e-6)
        XCTAssertEqual(components[2], 0xe6 / 255.0, accuracy: 1e-6)
    }

    private func hex(_ color: Rgba) -> String {
        String(format: "#%02x%02x%02x", color.r, color.g, color.b)
    }
}
