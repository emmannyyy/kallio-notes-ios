import XCTest
@testable import XoppCore

/// CLR-01 / CLR-05: typed hex codes, HSV, recent custom colours, and saving a custom colour exactly.
final class ColorPickTests: XCTestCase {
    private let teal = Rgba(r: 0x12, g: 0xab, b: 0x9f)

    // MARK: Hex input

    func testHexInputAcceptsThreeSixAndEightDigitsWithOrWithoutHash() {
        for raw in ["#12ab9f", "12ab9f", "#12AB9F", " 12Ab9F \n", "#12ab9fff"] {
            XCTAssertEqual(parseHexInput(raw), HexInput(color: teal), raw)
        }
        XCTAssertEqual(parseHexInput("#f0a"), HexInput(color: Rgba(r: 255, g: 0, b: 170)))
        XCTAssertEqual(parseHexInput("F0A"), HexInput(color: Rgba(r: 255, g: 0, b: 170)))
        XCTAssertEqual(parseHexInput("000"), HexInput(color: black))
        XCTAssertEqual(parseHexInput("#ffffff"), HexInput(color: white))
    }

    func testHexInputKeepsTheColourOpaqueAndSaysWhenAnOpacityWasIgnored() {
        XCTAssertEqual(parseHexInput("#12ab9f80"), HexInput(color: teal, ignoredAlpha: true))
        XCTAssertEqual(parseHexInput("12ab9f00"), HexInput(color: teal, ignoredAlpha: true))
        XCTAssertEqual(parseHexInput("12AB9FFF")?.ignoredAlpha, false)
    }

    func testHexInputRejectsEverythingElse() {
        let bad = ["", "#", "1", "12", "1234", "12345", "1234567", "123456789", "#ggg", "red", "12 ab 9f",
                   "##12ab9f", "0x12ab9f", "-12ab9", "+12ab9", "ＡＢＣ", "#12ab9g", "#12ab9fzz"]
        for raw in bad {
            XCTAssertNil(parseHexInput(raw), raw)
        }
    }

    func testHexRoundTripsEveryChannelValue() {
        for value in 0...255 {
            let byte = UInt8(value)
            let color = Rgba(r: byte, g: 255 - byte, b: byte &* 7)
            XCTAssertEqual(parseHexInput(colorToHex(color))?.color, color)
        }
    }

    // MARK: HSV

    func testHsvOfKnownColours() {
        XCTAssertEqual(rgbToHsv(Rgba(r: 255, g: 0, b: 0)), Hsv(h: 0, s: 1, v: 1))
        XCTAssertEqual(rgbToHsv(Rgba(r: 0, g: 255, b: 0)), Hsv(h: 120, s: 1, v: 1))
        XCTAssertEqual(rgbToHsv(Rgba(r: 0, g: 0, b: 255)), Hsv(h: 240, s: 1, v: 1))
        XCTAssertEqual(rgbToHsv(Rgba(r: 255, g: 0, b: 255)), Hsv(h: 300, s: 1, v: 1))
        XCTAssertEqual(rgbToHsv(black), Hsv(h: 0, s: 0, v: 0))
        XCTAssertEqual(rgbToHsv(white), Hsv(h: 0, s: 0, v: 1))
    }

    func testHsvRoundTripsADenseSampleAndTheEdgesExactly() {
        // Every third value per channel (86³ ≈ 636 000), plus the values next to each end and the middle.
        let values = Array(Set(Array(stride(from: 0, through: 255, by: 3)) + [1, 2, 126, 127, 128, 129, 253, 254, 255]))
        var failures: [Rgba] = []
        for r in values {
            for g in values {
                for b in values {
                    let color = Rgba(r: UInt8(r), g: UInt8(g), b: UInt8(b))
                    if hsvToRgb(rgbToHsv(color)) != color { failures.append(color) }
                }
            }
        }
        XCTAssertEqual(failures.count, 0, "\(failures.prefix(5))")
    }

    func testHsvInputOutOfRangeIsClampedOrWrapped() {
        XCTAssertEqual(hsvToRgb(Hsv(h: 360, s: 1, v: 1)), Rgba(r: 255, g: 0, b: 0))
        XCTAssertEqual(hsvToRgb(Hsv(h: -120, s: 1, v: 1)), Rgba(r: 0, g: 0, b: 255))
        XCTAssertEqual(hsvToRgb(Hsv(h: 0, s: 2, v: 2)), Rgba(r: 255, g: 0, b: 0))
        XCTAssertEqual(hsvToRgb(Hsv(h: 0, s: -1, v: -1)), black)
        XCTAssertEqual(hsvToRgb(Hsv(h: .nan, s: .nan, v: 1)), white)
    }

    // MARK: Recent colours

    private func custom(_ n: Int) -> Rgba { Rgba(r: UInt8(n), g: 7, b: 9) }

    func testRecentColoursAreNewestFirstDistinctAndCappedAtEight() {
        var recent: [Rgba] = []
        for n in 1...10 { recent = addRecentColor(custom(n), to: recent) }
        XCTAssertEqual(recent, [10, 9, 8, 7, 6, 5, 4, 3].map(custom))
        recent = addRecentColor(custom(5), to: recent)
        XCTAssertEqual(recent, [5, 10, 9, 8, 7, 6, 4, 3].map(custom))
    }

    func testRecentColoursSkipThePaletteAndForceFullOpacity() {
        var recent = addRecentColor(teal, to: [])
        for entry in paletteColors { recent = addRecentColor(entry.color, to: recent) }
        XCTAssertEqual(recent, [teal])
        recent = addRecentColor(Rgba(r: 0x12, g: 0xab, b: 0x9f, a: 0x7f), to: recent)
        XCTAssertEqual(recent, [teal], "the highlighter's alpha is not a different colour")
        XCTAssertEqual(addRecentColor(Rgba(r: 0, g: 0, b: 0, a: 10), to: []), [])
    }

    func testRecentColoursPrefStoresHexWithAlphaAndSurvivesBadValues() {
        XCTAssertEqual(prefRecentColors, "xournal-recent-colors")
        let list = [teal, custom(3)]
        let raw = recentColorsToPref(list)
        XCTAssertEqual(raw, ##"["#12ab9fff","#030709ff"]"##)
        XCTAssertEqual(storedRecentColors(raw), list)
        XCTAssertEqual(storedRecentColors(""), [])
        XCTAssertEqual(storedRecentColors("{}"), [])
        XCTAssertEqual(storedRecentColors("not json"), [])
        XCTAssertEqual(
            storedRecentColors(##"["#zzz",7,"#12ab9fff","#12AB9F","#000000ff","#030709ff"]"##),
            list
        )
        let many = (1...20).map(custom)
        XCTAssertEqual(storedRecentColors(recentColorsToPref(many)).count, maxRecentColors)
    }

    // MARK: Presets and files

    func testPresetsKeepACustomColourExactly() {
        var edited = defaultPenPresets
        edited.colors[0] = teal
        edited.colors[4] = Rgba(r: 1, g: 2, b: 3)
        let raw = presetsToPref(edited)
        XCTAssertTrue(raw.contains("#12ab9f"), raw)
        XCTAssertEqual(storedPresets(raw, fallback: defaultPenPresets, range: penWidthRange), edited)
        XCTAssertEqual(storedColor(colorToHex(teal), fallback: black), teal)
        XCTAssertEqual(colorName(teal), "#12ab9f")
    }

    func testStrokeAndTextInACustomColourSaveAndReopenExactly() throws {
        let document = blankLinedDocument()
        let points = [Pt(x: 10, y: 10), Pt(x: 60, y: 40)]
        let pen = pathStroke(.pen, points, teal, 1.41, kind: nil)
        let highlighter = pathStroke(.highlighter, points, teal, 8.5, kind: nil)
        let text = TextBox(kind: .text, font: "Sans", size: 12, color: teal, matrix: .translation(x: 40, y: 80), text: "custom")
        _ = try insertElements(document, pageIndex: 0, elements: [.stroke(pen), .stroke(highlighter), .text(text)])

        let data = try write(document)
        let xml = String(decoding: try decodeXopp(data), as: UTF8.self)
        XCTAssertTrue(xml.contains("tool=\"pen\" color=\"#12ab9fff\""), xml)
        XCTAssertTrue(xml.contains("tool=\"highlighter\" color=\"#12ab9f7f\""), xml)
        XCTAssertTrue(xml.contains("color=\"#12ab9fff\">custom</text>"), xml)

        let elements = try read(data: data).pages[0].layers[0].elements
        var colors: [Rgba] = []
        for element in elements {
            switch element {
            case .stroke(let stroke): colors.append(stroke.color)
            case .text(let box): colors.append(box.color)
            default: break
            }
        }
        XCTAssertEqual(colors.map { [$0.r, $0.g, $0.b] }, Array(repeating: [teal.r, teal.g, teal.b], count: 3))
        XCTAssertEqual(colors.map(\.a), [0xff, 0x7f, 0xff])
    }
}
