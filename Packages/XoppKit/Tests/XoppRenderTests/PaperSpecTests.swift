// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec paper.md (see CLEANROOM.md).

import CoreGraphics
import Foundation
import XCTest
import XoppCore
@testable import XoppRender

/// Acceptance tests of the solid-paper spec, numbered as in its section 8.
final class PaperSpecTests: XCTestCase {
    private let a4 = (width: 595.275591, height: 841.889764)
    private let allStyles = ["plain", "ruled", "lined", "graph", "dotted", "staves", "isograph", "isodotted"]

    private let blue = Rgba(r: 0x40, g: 0xa0, b: 0xff)
    private let pink = Rgba(r: 0xff, g: 0x00, b: 0x80)
    private let grey = Rgba(r: 0xbd, g: 0xbd, b: 0xbd)
    private let slate = Rgba(r: 0x43, g: 0x43, b: 0x43)
    private let night = Rgba(r: 0x22, g: 0x00, b: 0x80)
    private let red = Rgba(r: 255, g: 0, b: 0)
    private let green = Rgba(r: 0, g: 255, b: 0)
    private let pureBlue = Rgba(r: 0, g: 0, b: 255)

    // MARK: - Fill, style names, config syntax

    func test01_unknownStylesArePlain() throws {
        for style in ["plain", "", "Ruled", "foo"] {
            let page = try render(200, 220, style)
            XCTAssertTrue(page.isBlank, style)
            XCTAssertTrue(page.isOpaque, style)
        }
    }

    func test02_paperAlphaIsIgnored() throws {
        let page = try render(20, 20, "plain", paper: Rgba(r: 255, g: 255, b: 128, a: 0))
        assertPixel(page, 40, 40, Rgba(r: 255, g: 255, b: 128))
    }

    func test03_configSyntax() throws {
        let repeated = try render(200, 220, "ruled", "r1=40,r1=60")
        assertRuns(repeated.columnRuns(400), [(319, 320), (559, 560)])
        for config in ["r1= 40 ", "r1=0x28"] {
            let page = try render(200, 220, "ruled", config)
            assertRuns(page.columnRuns(400), [(319, 320), (479, 480), (639, 640)], config)
        }
        let spacedKey = try render(200, 220, "ruled", "lw=0.5, r1=40")
        assertRuns(spacedKey.columnRuns(400), [(319, 320), (415, 416), (511, 512), (607, 608)])
    }

    // MARK: - Ruled and lined

    func test04_ruledDefault() throws {
        let page = try render(200, 220, "ruled")
        assertRuns(page.columnRuns(400), [(319, 320), (415, 416), (511, 512), (607, 608)])
        for (x, y) in [(400, 319), (400, 320), (0, 320), (799, 320)] { assertPixel(page, x, y, blue) }
        for (x, y) in [(400, 318), (400, 321), (288, 40)] { assertPixel(page, x, y, white) }
    }

    func test05_ruledFooter() throws {
        for (height, count) in [(212.0, 4), (211.0, 3), (140.0, 1), (139.0, 0)] {
            let page = try render(200, height, "ruled")
            XCTAssertEqual(page.columnRuns(400).count, count, "H=\(height)")
            if height == 140 { assertRuns(page.columnRuns(400), [(319, 320)]) }
        }
    }

    func test06_ruledA4() throws {
        let page = try render(a4.width, a4.height, "ruled")
        let runs = page.columnRuns(400)
        XCTAssertEqual(runs.count, 30)
        assertRuns(Array(runs.suffix(1)), [(3103, 3104)])
    }

    func test07_ruledSpacing() throws {
        XCTAssertEqual(try render(200, 220, "ruled", "r1=40").columnRuns(400).count, 3)
        assertRuns(try render(200, 220, "ruled", "r1=1e30").columnRuns(400), [(319, 320)])
    }

    func test08_ruledBadSpacing() throws {
        for config in ["r1=0", "r1=", "r1=-5", "r1=0.24", "r1=0.01", "r1=1e-320"] {
            XCTAssertTrue(try render(200, 220, "ruled", config).isBlank, config)
        }
        let standard = try render(200, 220, "ruled")
        for config in ["r1=abc", "r1=nan", "r1=1e999"] {
            XCTAssertEqual(try render(200, 220, "ruled", config).bytes, standard.bytes, config)
        }
    }

    func test09_ruledLineWidth() throws {
        let wide = try render(200, 220, "ruled", "lw=4")
        assertRuns(Array(wide.columnRuns(400).prefix(1)), [(312, 327)])
        let widest = try render(200, 220, "ruled", "lw=256")
        let runs = widest.columnRuns(400)
        XCTAssertEqual(runs.count, 1)
        XCTAssertLessThanOrEqual(runs.first?.0 ?? 99, 0)
        XCTAssertGreaterThanOrEqual(runs.first?.1 ?? 0, 879)
        let standard = try render(200, 220, "ruled")
        for config in ["lw=257", "lw=0", "lw=-1", "lw=", "lw=nan", "lw=1e308"] {
            XCTAssertEqual(try render(200, 220, "ruled", config).bytes, standard.bytes, config)
        }
    }

    func test10_ruledLineCap() throws {
        let under = try render(10, 5140, "ruled", "r1=0.25", scale: 1)
        XCTAssertFalse(under.isPaper(5, 1000))
        let over = try render(10, 5141, "ruled", "r1=0.25", scale: 1)
        XCTAssertTrue(over.isPaper(5, 1000))
    }

    func test11_linedDefault() throws {
        let page = try render(200, 220, "lined")
        assertRuns(page.rowRuns(40), [(287, 288)])
        for (x, y) in [(287, 40), (288, 40), (288, 0), (288, 879), (288, 320)] { assertPixel(page, x, y, pink) }
        assertPixel(page, 400, 320, blue)
        XCTAssertEqual(page.columnRuns(400).count, 4)
    }

    func test12_linedMarginPosition() throws {
        let fromRight = try render(200, 220, "lined", "m1=-72")
        assertPixel(fromRight, 512, 40, pink)
        assertPixel(fromRight, 288, 40, white)
        let empty = try render(200, 220, "lined", "m1=")
        assertRuns(empty.rowRuns(40), [(0, 0)])
        assertRuns(try render(200, 220, "lined", "m1=abc").rowRuns(40), [(287, 288)])
        for config in ["m1=1000", "m1=-1000"] {
            XCTAssertEqual(try render(200, 220, "lined", config).rowRuns(40).count, 0, config)
        }
    }

    func test13_linedMarginIndependence() throws {
        let noRuling = try render(200, 220, "lined", "r1=0")
        assertRuns(noRuling.rowRuns(40), [(287, 288)])
        XCTAssertEqual(noRuling.columnRuns(400).count, 0)
        assertRuns(try render(200, 220, "lined", "lw=4").rowRuns(40), [(280, 295)])
    }

    func test14_linedDarkPaper() throws {
        let page = try render(200, 220, "lined", paper: black)
        assertPixel(page, 400, 320, slate)
        assertPixel(page, 288, 40, night)
        assertPixel(page, 100, 40, black)
    }

    func test15_lightnessThreshold() throws {
        let dark = try render(200, 220, "ruled", paper: Rgba(r: 128, g: 128, b: 128))
        assertPixel(dark, 400, 320, slate)
        let light = try render(200, 220, "ruled", paper: Rgba(r: 129, g: 128, b: 128))
        assertPixel(light, 400, 320, blue)
    }

    func test16_configColours() throws {
        let light = try render(200, 220, "lined", "f1=ff0000,f2=00ff00,af1=0000ff")
        assertPixel(light, 400, 320, red)
        assertPixel(light, 288, 40, green)
        assertPixel(light, 288, 320, green)
        let dark = try render(200, 220, "lined", "f1=ff0000,f2=ff0000,af1=00ff00,af2=0000ff", paper: black)
        assertPixel(dark, 400, 320, green)
        assertPixel(dark, 288, 40, pureBlue)
    }

    func test17_colourForms() throws {
        for config in ["f1=#ff0000", "f1=ff000080", "f1=#ff0000ff"] {
            assertPixel(try render(200, 220, "ruled", config), 400, 320, red, config)
        }
        for config in ["f1=red", "f1=f00", "f1= ff0000", "f1=zz", "f1="] {
            assertPixel(try render(200, 220, "ruled", config), 400, 320, blue, config)
        }
        assertPixel(try render(200, 220, "lined", "f2=12345"), 288, 40, pink)
    }

    // MARK: - Graph

    func test18_graphRuns() throws {
        let page = try render(80, 80, "graph")
        let expected = [(55, 57), (112, 114), (169, 171), (225, 227), (282, 284)]
        assertRuns(page.columnRuns(100), expected)
        assertRuns(page.rowRuns(160), expected)
        for (x, y) in [(56, 160), (56, 0), (56, 319)] { assertPixel(page, x, y, grey) }
        assertPixel(page, 0, 160, white)
    }

    func test19_graphLastLine() throws {
        XCTAssertEqual(try render(100, 100, "graph", "r1=20").rowRuns(40).count, 4)
        XCTAssertEqual(try render(101, 101, "graph", "r1=20").rowRuns(40).count, 5)
    }

    func test20_graphBoldLines() throws {
        let page = try render(80, 80, "graph", "bli=2,blw=2")
        assertRuns(page.rowRuns(160), [(55, 57), (109, 117), (169, 171), (222, 230), (282, 284)])
        assertPixel(page, 110, 160, grey)
        assertPixel(page, 116, 160, grey)
        assertPixel(page, 108, 160, white)
        assertPixel(page, 118, 160, white)
        XCTAssertEqual(try render(80, 80, "graph", "bli=2.9,blw=2").bytes, page.bytes)
    }

    func test21_graphBoldInterval() throws {
        let standard = try render(80, 80, "graph")
        for config in ["bli=-2", "bli=1e30", "bli=abc"] {
            XCTAssertEqual(try render(80, 80, "graph", config).bytes, standard.bytes, config)
        }
        let runs = try render(80, 80, "graph", "bli=1,blw=2").rowRuns(160)
        XCTAssertEqual(runs.count, 5)
        for run in runs { XCTAssertEqual(Double(run.1 - run.0 + 1), 9, accuracy: 1, "\(run)") }
    }

    func test22_graphMarginOnSquares() throws {
        let page = try render(200, 200, "graph", "r1=20,m1=20")
        XCTAssertEqual(page.columnRuns(120).count, 9)
        XCTAssertEqual(page.rowRuns(120).count, 9)
        for (x, y) in [(160, 40), (160, 724), (40, 160), (724, 160)] { assertPixel(page, x, y, white) }
        for (x, y) in [(160, 80), (160, 720), (80, 160)] { assertPixel(page, x, y, grey) }
    }

    func test23_graphMarginBetweenSquares() throws {
        try checkMarginThirty(try render(200, 200, "graph", "r1=20,m1=30"))
    }

    func test24_graphWholeSquares() throws {
        let page = try render(200, 200, "graph", "r1=20,m1=30,rm=1")
        XCTAssertEqual(page.columnRuns(200).count, 7)
        XCTAssertEqual(page.rowRuns(200).count, 7)
        for (x, y) in [(240, 140), (140, 240), (240, 644)] { assertPixel(page, x, y, white) }
        for (x, y) in [(240, 160), (160, 240), (240, 640)] { assertPixel(page, x, y, grey) }
        let unrounded = try render(200, 200, "graph", "r1=20,m1=30")
        for config in ["r1=20,m1=30,rm=0", "r1=20,m1=30,rm=abc"] {
            let other = try render(200, 200, "graph", config)
            XCTAssertEqual(other.bytes, unrounded.bytes, config)
            try checkMarginThirty(other)
        }
    }

    func test25_graphNoMarginCases() throws {
        let standard = try render(200, 200, "graph", "r1=20")
        XCTAssertEqual(standard.rowRuns(120).count, 9)
        for config in ["r1=20,rm=1", "r1=20,m1=-20"] {
            XCTAssertEqual(try render(200, 200, "graph", config).bytes, standard.bytes, config)
        }
        XCTAssertTrue(try render(200, 200, "graph", "r1=20,m1=120").isBlank)
    }

    func test26_graphDarkPaper() throws {
        assertPixel(try render(80, 80, "graph", paper: black), 56, 160, slate)
    }

    func test27_graphCapPerDirection() throws {
        let region = CGRect(x: 0, y: 100, width: 20, height: 20)
        let over = try render(100, 21000, "graph", "r1=1", scale: 8, region: region)
        XCTAssertEqual(over.columnRuns(4).count, 0)
        XCTAssertEqual(over.rowRuns(4).count, 20)
        let under = try render(100, 20000, "graph", "r1=1", scale: 8, region: region)
        XCTAssertEqual(under.columnRuns(4).count, 21)
        XCTAssertEqual(under.rowRuns(4).count, 20)
    }

    // MARK: - Dotted

    func test28_dottedDefault() throws {
        let page = try render(60, 60, "dotted")
        XCTAssertEqual(page.dotCount(), 16)
        assertPixel(page, 56, 56, grey)
        assertPixel(page, 226, 226, grey)
        for (x, y) in [(28, 28), (0, 0), (56, 0), (0, 56)] { assertPixel(page, x, y, white) }
    }

    func test29_dottedSize() throws {
        let page = try render(60, 60, "dotted", "r1=20,lw=8")
        XCTAssertEqual(page.dotCount(), 4)
        assertPixel(page, 80, 80, grey)
        assertPixel(page, 95, 80, grey)
        assertPixel(page, 97, 80, white)
        assertPixel(page, 92, 92, white)
    }

    func test30_dottedCounts() throws {
        XCTAssertEqual(try render(60, 60, "dotted", "r1=20").dotCount(), 4)
        XCTAssertEqual(try render(61, 61, "dotted", "r1=20").dotCount(), 9)
        let page = try render(595, 842, "dotted")
        XCTAssertEqual(page.dotCount(), 2419)
        XCTAssertEqual(try render(595, 842, "dotted", "m1=30").bytes, page.bytes)
    }

    func test31_dottedAlpha() throws {
        let page = try render(60, 60, "dotted", "r1=20,lw=8,f1=ff000080")
        assertPixel(page, 80, 80, Rgba(r: 255, g: 127, b: 127))
        assertPixel(try render(60, 60, "dotted", "r1=20,lw=8", paper: black), 80, 80, slate)
    }

    func test32_dottedCap() throws {
        let region = CGRect(x: 0, y: 100, width: 2, height: 2)
        let under = try render(10, 5000, "dotted", "r1=0.25,lw=0.1", scale: 40, region: region)
        XCTAssertGreaterThanOrEqual(under.columnRuns(10).count, 8)
        let over = try render(10, 5002, "dotted", "r1=0.25,lw=0.1", scale: 40, region: region)
        XCTAssertTrue(over.isBlank)
    }

    // MARK: - Staves

    func test33_stavesRows() throws {
        let page = try render(200, 220, "staves")
        assertRuns(page.columnRuns(400), [
            (319, 320), (339, 340), (359, 360), (379, 380), (399, 400),
            (569, 570), (589, 590), (609, 610), (629, 630), (649, 650),
        ])
        assertPixel(page, 400, 320, black)
        assertPixel(page, 400, 410, white)
    }

    func test34_stavesBarsAndCorners() throws {
        let page = try render(200, 220, "staves")
        for (x, y) in [(199, 320), (600, 320), (200, 330), (600, 330)] { assertPixel(page, x, y, black) }
        for (x, y) in [(197, 320), (602, 320), (400, 330), (200, 480)] { assertPixel(page, x, y, white) }
        assertRuns(page.columnRuns(200), [(319, 400), (569, 650)])
    }

    func test35_stavesCount() throws {
        for (height, count) in [(202.5, 2), (202.0, 1), (140.0, 1), (139.0, 0)] {
            XCTAssertEqual(try render(200, height, "staves").columnRuns(400).count, count * 5, "H=\(height)")
        }
        XCTAssertEqual(try render(a4.width, a4.height, "staves").columnRuns(400).count, 12 * 5)
    }

    func test36_stavesWidth() throws {
        let runs = try render(200, 220, "staves", "lw=2").columnRuns(400)
        XCTAssertGreaterThanOrEqual(runs.count, 6)
        guard runs.count >= 6 else { return }
        assertRuns([runs[0], runs[5]], [(316, 323), (596, 603)])
    }

    func test37_stavesIgnoredKeysAndDarkPaper() throws {
        let standard = try render(200, 220, "staves")
        XCTAssertEqual(try render(200, 220, "staves", "r1=3,m1=10").bytes, standard.bytes)
        assertPixel(try render(200, 220, "staves", paper: black), 400, 320, white)
    }

    // MARK: - Isometric

    func test38_isodotted() throws {
        let page = try render(200, 200, "isodotted", "r1=40")
        XCTAssertEqual(page.dotCount(), 14)
        for (x, y) in [(192, 240), (330, 160), (469, 240), (607, 160)] { assertPixel(page, x, y, grey) }
        assertPixel(page, 192, 160, white)
        assertPixel(page, 330, 240, white)
    }

    func test39_isograph() throws {
        let page = try render(200, 200, "isograph", "r1=40")
        let runs = page.columnRuns(400)
        let centres = [40.0, 50, 70, 90, 110, 130, 150, 160]
        XCTAssertEqual(runs.count, centres.count, "\(runs)")
        for (run, centre) in zip(runs, centres) {
            XCTAssertEqual(Double(run.0 + run.1 + 1) / 2 / 4, centre, accuracy: 0.25, "\(run)")
        }
        for (x, y) in [(192, 400), (330, 400), (469, 400), (607, 400), (400, 160), (400, 640), (400, 200)] {
            assertPixel(page, x, y, grey)
        }
        for (x, y) in [(284, 240), (120, 400), (400, 100)] { assertPixel(page, x, y, white) }
    }

    func test40_isometricOddHalfRows() throws {
        let dots = try render(200, 220, "isodotted", "r1=40")
        XCTAssertEqual(dots.dotCount(), 14)
        assertPixel(dots, 192, 720, white)
        let grid = try render(200, 220, "isograph", "r1=40")
        assertPixel(grid, 192, 720, grey)
        assertPixel(grid, 400, 720, grey)
        XCTAssertEqual(grid.columnRuns(400).count, 9)
    }

    func test41_isometricDegenerate() throws {
        for style in ["isograph", "isodotted"] {
            XCTAssertTrue(try render(20, 20, style).isBlank, style)
            XCTAssertTrue(try render(80, 80, style, "r1=40").isBlank, style)
        }
    }

    func test42_isodottedOneHalfRow() throws {
        XCTAssertEqual(try render(200, 100, "isodotted", "r1=40").dotCount(), 2)
    }

    func test43_isometricFullLatticeRows() throws {
        let side = 14.17
        let halfRows = ((a4.height - 2 * side) / (side / 2)).rounded(.down)
        XCTAssertEqual(halfRows, 114)
        let bottom = (a4.height - 114 * 7.085) / 2 + 114 * 7.085
        let grid = try render(a4.width, a4.height, "isograph", region: CGRect(x: 0, y: 790, width: 100, height: 50))
        let lowest = try XCTUnwrap(grid.columnRuns(100).last)
        let lowestEdge = 790 + Double(lowest.1 + 1) / 4
        XCTAssertEqual(lowestEdge, bottom + 0.5, accuracy: 0.5)
        XCTAssertLessThanOrEqual(lowestEdge, 826)

        let n = Int(((595 - 2 * side) / (side * 3.0.squareRoot() / 2)).rounded(.down))
        let m = Int(((842 - 2 * side) / (side / 2)).rounded(.down))
        var vertices = 0
        for i in 0...n {
            for j in 0...(2 * (m / 2)) where (i + j) % 2 == 1 { vertices += 1 }
        }
        XCTAssertEqual(try render(595, 842, "isodotted").dotCount(), vertices)
    }

    func test44_isometricFullLatticeColumns() throws {
        let region = CGRect(x: 520, y: 380, width: 92, height: 20)
        let page = try render(612, 792, "isograph", "r1=40", region: region)
        let right = try XCTUnwrap(page.rowRuns(40).last)
        XCTAssertEqual(520 + Double(right.0 + right.1 + 1) / 2 / 4, 565.81, accuracy: 0.5)
        let firstColumnBeyond = Int((567.0 - 520) * 4)
        for x in firstColumnBeyond..<page.width {
            XCTAssertEqual(page.columnRuns(x).count, 0, "column \(x)")
        }
    }

    func test45_isometricMinimumSideAndCap() throws {
        for style in ["isograph", "isodotted"] {
            XCTAssertTrue(try render(100, 100, style, "r1=0.4").isBlank, style)
            XCTAssertFalse(try render(100, 100, style, "r1=0.6").isBlank, style)
        }
        XCTAssertFalse(try render(100, 100, "graph", "r1=0.4").isBlank)
        // The whole 100 × 200000 page is too big for one bitmap, so a window inside it is rendered.
        let window = CGRect(x: 0, y: 100, width: 100, height: 100)
        XCTAssertTrue(try render(100, 200_000, "isograph", "r1=0.6", region: window).isBlank)
    }

    // MARK: - Robustness

    /// Limits of section 6 that no numbered test covers.
    func testExtra_section6Limits() throws {
        XCTAssertTrue(try render(200, 220, "graph", "r1=1e30").isBlank)
        XCTAssertTrue(try render(200, 220, "dotted", "r1=1e30").isBlank)
        XCTAssertTrue(try render(200, 220, "graph", "m1=1e300").isBlank)
        XCTAssertTrue(try render(200, 220, "graph", "m1=1e300,rm=1").isBlank)
        // Dotted: one direction over the cap removes every dot.
        let window = CGRect(x: 0, y: 0, width: 10, height: 10)
        XCTAssertTrue(try render(6000, 10, "dotted", "r1=0.25,lw=0.1", scale: 20, region: window).isBlank)
        // Ruled over the cap keeps the margin line.
        let lined = try render(200, 5141, "lined", "r1=0.25", scale: 1, region: CGRect(x: 0, y: 0, width: 200, height: 200))
        XCTAssertEqual(lined.columnRuns(100).count, 0)
        XCTAssertEqual(lined.rowRuns(100).count, 1)
        // Staves over the cap: more than 20 001 staves need a page over 1.25 million points.
        XCTAssertTrue(try render(200, 1_300_000, "staves", scale: 1, region: CGRect(x: 0, y: 0, width: 200, height: 200)).isBlank)
        // Billionth indices.
        XCTAssertTrue(try render(200, 1e12, "ruled", scale: 1, region: CGRect(x: 0, y: 0, width: 200, height: 200)).isBlank)
        // Isometric over the cap: N or M above 20 000 is plain paper.
        for style in ["isograph", "isodotted"] {
            let corner = CGRect(x: 0, y: 0, width: 60, height: 60)
            XCTAssertTrue(try render(200, 10_100, style, "r1=1", scale: 2, region: corner).isBlank, style)
            XCTAssertTrue(try render(17_400, 200, style, "r1=1", scale: 2, region: corner).isBlank, style)
            XCTAssertFalse(try render(200, 9_000, style, "r1=1", scale: 2, region: corner).isBlank, style)
        }
    }

    func testExtra_oddPageSizesDoNotCrash() throws {
        let sizes: [Double] = [.nan, .infinity, -.infinity, -200, 0, 1e-300, 99, 1e12, 1e300, .greatestFiniteMagnitude]
        let configs = ["", "r1=1e30", "r1=0.25,lw=256", "m1=-1e300,rm=1,bli=1"]
        let bitmap = try XCTUnwrap(BitmapContext(width: 8, height: 8))
        for style in allStyles {
            for size in sizes {
                for config in configs {
                    for (w, h) in [(size, 200.0), (200.0, size)] {
                        bitmap.setPageTransform(scaleX: 1, scaleY: 1)
                        PaperPainter.draw(width: w, height: h, color: white, style: style, config: config, in: bitmap.context)
                    }
                }
            }
        }
    }

    func test46_hostileConfigsAreFastAndOpaque() throws {
        let configs = ["r1=0", "r1=1e-320", "r1=0.01", "bli=1e30", "lw=1e308", "r1=", "lw=nan"]
        _ = try render(400, 400, "plain", scale: 1) // warm up
        for style in allStyles {
            let standard = try render(400, 400, style, scale: 1)
            for config in configs {
                let bitmap = try XCTUnwrap(BitmapContext(width: 400, height: 400))
                let start = Date()
                paint(bitmap, 400, 400, style, config, paper: white, scale: 1, region: CGRect(x: 0, y: 0, width: 400, height: 400))
                let elapsed = Date().timeIntervalSince(start)
                let label = "\(style) \(config)"
                XCTAssertLessThan(elapsed, 0.1, label)
                let page = Shot(bitmap, paper: white)
                XCTAssertTrue(page.isOpaque, label)
                switch config {
                case "lw=1e308", "lw=nan", "bli=1e30":
                    XCTAssertEqual(page.bytes, standard.bytes, label)
                default:
                    switch style {
                    case "lined":
                        for y in 0..<400 {
                            let runs = page.rowRuns(y)
                            XCTAssertEqual(runs.count, 1, "\(label) row \(y)")
                            XCTAssertEqual(Double(runs.first?.0 ?? 0), 71.5, accuracy: 1.5, "\(label) row \(y)")
                        }
                    case "plain", "staves":
                        XCTAssertEqual(page.bytes, standard.bytes, label)
                    default:
                        XCTAssertTrue(page.isBlank, label)
                    }
                }
            }
        }
    }

    func test47_graphicsStateIsLeftAlone() throws {
        func shapes(paintBetween: Bool, style: String) throws -> [UInt8] {
            let bitmap = try XCTUnwrap(BitmapContext(width: 120, height: 120))
            bitmap.setPageTransform(scaleX: 1, scaleY: 1)
            let context = bitmap.context
            func setState() {
                context.setFillColor(red: 0.8, green: 0.2, blue: 0.1, alpha: 1)
                context.setStrokeColor(red: 0.1, green: 0.6, blue: 0.3, alpha: 1)
                context.setLineWidth(9)
                context.setLineCap(.round)
            }
            func paintPaper() {
                PaperPainter.draw(width: 120, height: 120, color: white, style: style, config: "r1=30,bli=2", in: context)
            }
            if paintBetween {
                setState()
                // A path begun by the caller must survive too.
                context.move(to: CGPoint(x: 20, y: 90))
                context.addLine(to: CGPoint(x: 100, y: 90))
                paintPaper()
            } else {
                paintPaper()
                setState()
                context.beginPath()
                context.move(to: CGPoint(x: 20, y: 90))
                context.addLine(to: CGPoint(x: 100, y: 90))
            }
            context.strokePath()
            context.fill(CGRect(x: 10, y: 10, width: 30, height: 30))
            context.move(to: CGPoint(x: 20, y: 60))
            context.addLine(to: CGPoint(x: 100, y: 60))
            context.strokePath()
            return Shot(bitmap, paper: white).bytes
        }
        for style in allStyles + ["unknown"] {
            XCTAssertEqual(
                try shapes(paintBetween: true, style: style),
                try shapes(paintBetween: false, style: style),
                style
            )
        }
    }

    // MARK: - Dense dots

    func test48_denseDotsDoNotHang() throws {
        var cases: [(style: String, config: String, width: Double, height: Double)] = []
        for pitch in ["0.25", "0.5", "1", "1.07", "1.5", "2", "3"] {
            for size in ["", ",lw=0.1"] {
                cases.append(("dotted", "r1=\(pitch)\(size)", a4.width, a4.height))
            }
        }
        for pitch in ["0.5", "1", "1.3", "2", "3"] {
            for size in ["", ",lw=0.1"] {
                cases.append(("isodotted", "r1=\(pitch)\(size)", a4.width, a4.height))
            }
        }
        for config in ["r1=0.25,lw=256", "r1=6,lw=256", "r1=5.7,lw=8", "r1=0.5,lw=0.6"] {
            cases.append(("dotted", config, a4.width, a4.height))
            cases.append(("isodotted", config, a4.width, a4.height))
        }
        cases.append(("dotted", "r1=0.25", 200, 220))
        // The most dots that must all be placed one by one: tiny or overlapping at 0.55 and 0.7.
        for config in ["r1=0.55,lw=0.66", "r1=0.55,lw=0.1", "r1=0.7,lw=0.84", "r1=0.55,lw=0.76"] {
            cases.append(("dotted", config, a4.width, a4.height))
        }
        for config in ["r1=0.55,lw=0.62", "r1=0.55,lw=0.1", "r1=0.7,lw=0.78"] {
            cases.append(("isodotted", config, a4.width, a4.height))
        }
        // A single row or column of the biggest dots, which cannot be drawn as an outline.
        cases.append(("dotted", "r1=0.25,lw=256", 256.1, a4.height))
        cases.append(("dotted", "r1=0.25,lw=256", a4.width, 256.1))
        cases.append(("dotted", "r1=0.2603,lw=0.1", a4.width, a4.height))
        cases.append(("dotted", "r1=0.5013,lw=0.1", a4.width, a4.height)) // just under 2 million
        cases.append(("isodotted", "r1=0.5413,lw=0.1", a4.width, a4.height))

        var slowest: (seconds: Double, label: String) = (0, "")
        for item in cases {
            for colour in ["", ",f1=4040ff80"] {
                let config = item.config + colour
                let label = "\(item.style) \(config) \(Int(item.width))x\(Int(item.height))"
                let limit = item.style == "dotted" && item.config == "r1=1" ? 1.0 : 2.0
                for scale in [2.0, 4.0] {
                    let seconds = try timeBitmap(item.width, item.height, item.style, config, scale: scale)
                    XCTAssertLessThan(seconds, limit, "\(label) bitmap x\(scale)")
                    if seconds > slowest.seconds { slowest = (seconds, "\(label) bitmap x\(scale)") }
                    if item.config == "r1=1" || item.config.hasPrefix("r1=0.25") || item.config.hasPrefix("r1=0.55") {
                        print(String(format: "paper-time %@ bitmap x%.0f %.3f s", label, scale, seconds))
                    }
                }
                let start = Date()
                let data = try exportPDF(item.width, item.height, item.style, config)
                let seconds = Date().timeIntervalSince(start)
                XCTAssertLessThan(seconds, limit, "\(label) PDF")
                XCTAssertGreaterThan(data.count, 0, label)
                if seconds > slowest.seconds { slowest = (seconds, "\(label) PDF") }
                if item.config == "r1=1" || item.config.hasPrefix("r1=0.25") || item.config.hasPrefix("r1=0.55") {
                    print(String(format: "paper-time %@ pdf %.3f s %d bytes", label, seconds, data.count))
                }
            }
        }
        print(String(format: "paper-time slowest %.3f s: %@", slowest.seconds, slowest.label))
    }

    func test48_translucentDotsExportToPdfInTheRightColour() throws {
        let cases = [
            ("dotted", ""), // 2419 dots on A4
            ("isodotted", ""),
            ("dotted", "r1=1,"),
            ("dotted", "r1=2,"),
            ("dotted", "r1=1.5,lw=0.8,"),
            ("dotted", "r1=0.5,lw=0.1,"),
            ("isodotted", "r1=1,"),
            ("isodotted", "r1=1.3,"),
            ("dotted", "r1=1.2,"), // overlapping, not fused
            ("dotted", "r1=0.25,lw=0.1,"), // eight million dots
            ("dotted", "r1=0.2603,lw=0.1,"),
            ("dotted", "r1=1.37,lw=0.7,"),
            ("isodotted", "r1=0.5,lw=0.1,"),
            ("dotted", "r1=0.5013,lw=0.1,"),
        ]
        for (style, prefix) in cases {
            let config = prefix + "f1=4040ff80"
            let label = "\(style) \(config)"
            let screen = try render(a4.width, a4.height, style, config, scale: 2)
            let printed = try rasterisePDF(try exportPDF(a4.width, a4.height, style, config), a4.width, a4.height, scale: 2)
            var worst = 0
            var differing = 0
            for y in 0..<screen.height {
                for x in 0..<screen.width {
                    let a = screen.rgba(x, y)
                    let b = printed.rgba(x, y)
                    let delta = max(abs(a.0 - b.0), abs(a.1 - b.1), abs(a.2 - b.2))
                    worst = max(worst, delta)
                    if delta > 3 { differing += 1 }
                }
            }
            XCTAssertEqual(differing, 0, "\(label): \(differing) pixels differ, by up to \(worst)")
        }
        // The colour itself: half-opaque 4040FF over white.
        let page = try rasterisePDF(try exportPDF(a4.width, a4.height, "dotted", "f1=4040ff80"), a4.width, a4.height, scale: 4)
        assertPixel(page, 57, 57, Rgba(r: 159, g: 159, b: 255))
    }

    // MARK: - Every dot, exactly (verification round 2)

    private let sweepPitches = [0.55, 0.7, 1, 1.2, 1.3, 1.33, 1.4, 1.5, 1.51, 2, 3, 4]
    /// Set to run every pitch on the large page, and all four of bitmap/PDF x opaque/translucent.
    private var wholeSweep: Bool { ProcessInfo.processInfo.environment["PAPER_FULL_SWEEP"] != nil }

    /// The pages the report named.
    func testExact_reportedPages() throws {
        try checkExact("isodotted", 2400, 1800, "r1=4")
        try checkExact("isodotted", a4.width, a4.height, "r1=1.5")
        try checkExact("dotted", a4.width, a4.height, "r1=1.4")
        try checkExact("dotted", a4.width, a4.height, "r1=1.51")
        try checkExact("dotted", a4.width, a4.height, "r1=1.3")
    }

    func testExact_sweepDottedA4() throws { try sweep("dotted", a4.width, a4.height, pitches: sweepPitches) }

    func testExact_sweepIsodottedA4() throws { try sweep("isodotted", a4.width, a4.height, pitches: sweepPitches) }

    func testExact_sweepDottedLargePage() throws {
        try sweep("dotted", 2400, 1800, pitches: wholeSweep ? sweepPitches : [1.33, 2, 4])
    }

    func testExact_sweepIsodottedLargePage() throws {
        try sweep("isodotted", 2400, 1800, pitches: wholeSweep ? sweepPitches : [1.33, 2, 4])
    }

    /// The screen paints tiles, which see only part of the page.
    func testExact_tiles() throws {
        for style in ["dotted", "isodotted"] {
            for config in ["r1=0.7", "r1=1.3", "r1=0.7,lw=0.84", "r1=3,lw=6"] {
                for origin in [(0.0, 0.0), (24.0, 400.0), (531.0, 778.0)] {
                    let region = CGRect(x: origin.0, y: origin.1, width: 64, height: 64)
                    let tile = try render(a4.width, a4.height, style, config, region: region)
                    let oracle = DotOracle(style, a4.width, a4.height, config)
                    let window = PixelWindow(x: Int(origin.0) * 4, y: Int(origin.1) * 4, width: 256, height: 256)
                    let faults = oracle.faults(
                        in: tile, window: window, map: oracle.map(window, scale: 4), scale: 4, dot: silver,
                        pageWidth: Int(a4.width * 4), pageHeight: Int(a4.height * 4)
                    )
                    XCTAssertEqual(faults.total, 0, "\(style) \(config) tile \(origin): \(faults)")
                }
            }
        }
    }

    /// Every pixel of an A4 page, not just strips, and the PDF against the bitmap. The second
    /// group has dots far larger than the pitch.
    func testExact_wholePages() throws {
        var cases = [
            ("dotted", "r1=1"), ("dotted", "r1=1.3"), ("dotted", "r1=4,lw=4.8"),
            ("isodotted", "r1=1"), ("isodotted", "r1=1.5"), ("isodotted", "r1=0.7,lw=0.78"),
        ]
        for style in ["dotted", "isodotted"] {
            for config in ["r1=0.55,lw=40", "r1=0.55,lw=256", "r1=4,lw=40", "r1=4,lw=256"] {
                cases.append((style, config))
            }
        }
        let scale = 4.0
        let window = PixelWindow(x: 0, y: 0, width: Int(a4.width * scale), height: Int(a4.height * scale))
        for (style, config) in cases {
            try autoreleasepool {
                let full = config + ",f1=4040ff80"
                let screen = try render(a4.width, a4.height, style, full)
                let data = try exportPDF(a4.width, a4.height, style, full)
                let printed = try rasterisePDF(data, a4.height, window: window, scale: scale)
                let oracle = DotOracle(style, a4.width, a4.height, config)
                let map = oracle.map(window, scale: scale)
                for (name, shot) in [("bitmap", screen), ("PDF", printed)] {
                    let faults = oracle.faults(
                        in: shot, window: window, map: map, scale: scale, dot: Rgba(r: 159, g: 159, b: 255),
                        pageWidth: window.width, pageHeight: window.height, shotOrigin: (0, 0)
                    )
                    XCTAssertEqual(faults.total, 0, "\(style) \(config) \(name): \(faults)")
                }
                var differing = 0
                var worst = 0
                for y in 0..<window.height {
                    for x in 0..<window.width {
                        let a = screen.rgba(x, y)
                        let b = printed.rgba(x, y)
                        let delta = max(abs(a.0 - b.0), abs(a.1 - b.1), abs(a.2 - b.2))
                        worst = max(worst, delta)
                        if delta > 3 { differing += 1 }
                    }
                }
                // Not zero: a PDF stores coordinates rounded, which can tip the antialiasing of an
                // odd edge pixel by one step. Seen once (1 pixel in 8 million, 4 levels, on
                // isodotted r1=0.7,lw=0.78), and the same with every dot written inline.
                XCTAssertLessThanOrEqual(differing, 2, "\(style) \(config): PDF and bitmap differ")
                XCTAssertLessThanOrEqual(worst, 6, "\(style) \(config): PDF and bitmap differ")
            }
        }
    }

    private func sweep(_ style: String, _ width: Double, _ height: Double, pitches: [Double]) throws {
        for pitch in pitches {
            for size in [nil, 1.2 * pitch, 2 * pitch] as [Double?] {
                let config = "r1=\(pitch)" + (size.map { ",lw=\($0)" } ?? "")
                try autoreleasepool {
                    try checkExact(style, width, height, config)
                }
            }
        }
    }

    /// Renders the whole page, bitmap and PDF, and holds strips of it against the oracle: both
    /// edges in x and y, the full height around x = 28, a full-width band and two blocks.
    private func checkExact(_ style: String, _ width: Double, _ height: Double, _ config: String) throws {
        let scale = 4.0
        let pageWidth = Int(width * scale)
        let pageHeight = Int(height * scale)
        let strips: [(Double, Double, Double, Double)] = [
            (0, 0, 36, 36),
            (22, 0, 10, height),
            (width - 9, 0, 9, height),
            (0, height - 9, width, 9),
            (0, 100, width, 3),
            (width / 2, height / 2, 36, 36),
        ]
        let oracle = DotOracle(style, width, height, config)
        let windows = strips.map { strip -> PixelWindow in
            let x = max(0, Int(strip.0 * scale))
            let y = max(0, Int(strip.1 * scale))
            return PixelWindow(
                x: x, y: y,
                width: min(pageWidth - x, Int(strip.2 * scale)),
                height: min(pageHeight - y, Int(strip.3 * scale))
            )
        }
        let maps = windows.map { oracle.map($0, scale: scale) }

        let tinted = Rgba(r: 159, g: 159, b: 255)
        var variants: [(pdf: Bool, colour: String, dot: Rgba)] = [
            (false, "", silver),
            (true, ",f1=4040ff80", tinted),
        ]
        if wholeSweep {
            variants += [(true, "", silver), (false, ",f1=4040ff80", tinted)]
        }
        for variant in variants {
            let target = variant.pdf ? "PDF" : "bitmap"
            let label = "\(style) \(config)\(variant.colour) \(Int(width))x\(Int(height)) \(target)"
            let full = config + variant.colour
            let page: Shot? = variant.pdf ? nil : try render(width, height, style, full)
            let data = variant.pdf ? try exportPDF(width, height, style, full) : Data()
            for (window, map) in zip(windows, maps) {
                let shot: Shot
                let origin: (Int, Int)
                if let page {
                    shot = page
                    origin = (0, 0)
                } else {
                    shot = try rasterisePDF(data, height, window: window, scale: scale)
                    origin = (window.x, window.y)
                }
                let faults = oracle.faults(
                    in: shot, window: window, map: map, scale: scale, dot: variant.dot,
                    pageWidth: pageWidth, pageHeight: pageHeight, shotOrigin: origin
                )
                XCTAssertEqual(faults.total, 0, "\(label) window \(window): \(faults)")
            }
        }
    }

    private func rasterisePDF(_ data: Data, _ height: Double, window: PixelWindow, scale: Double) throws -> Shot {
        let provider = try XCTUnwrap(CGDataProvider(data: data as CFData))
        let page = try XCTUnwrap(CGPDFDocument(provider)?.page(at: 1))
        let bitmap = try XCTUnwrap(BitmapContext(width: window.width, height: window.height))
        bitmap.fill(white)
        bitmap.resetToPixels()
        bitmap.context.translateBy(x: CGFloat(-window.x), y: CGFloat(-window.y))
        bitmap.context.translateBy(x: 0, y: CGFloat(height * scale))
        bitmap.context.scaleBy(x: CGFloat(scale), y: CGFloat(-scale))
        bitmap.context.drawPDFPage(page)
        return Shot(bitmap, paper: white)
    }

    // MARK: - Beyond the numbered tests

    /// Fused dots are drawn as one outline. It must look like every disc filled as one union.
    func testExtra_fusedDotsMatchTheUnionOfAllDiscs() throws {
        let cases: [(style: String, side: Double, size: Double)] = [
            ("dotted", 1, 1.5), ("dotted", 3, 8), ("dotted", 2, 20),
            ("isodotted", 1, 1.5), ("isodotted", 5, 8), ("isodotted", 3, 20),
        ]
        let (width, height, scale) = (60.0, 57.0, 8.0)
        for item in cases {
            let config = "r1=\(item.side),lw=\(item.size)"
            let drawn = try render(width, height, item.style, config, scale: scale)

            let reference = try XCTUnwrap(BitmapContext(width: Int(width * scale), height: Int(height * scale)))
            reference.fill(white)
            reference.setPageTransform(scaleX: scale, scaleY: scale)
            let radius = item.size / 2
            for centre in specCentres(item.style, width, height, side: item.side, radius: radius) {
                reference.context.addEllipse(in: CGRect(
                    x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2
                ))
            }
            PaperPainter.setFill(silver, in: reference.context)
            reference.context.fillPath()
            let union = Shot(reference, paper: white)

            var differing = 0
            for y in 0..<drawn.height {
                for x in 0..<drawn.width where abs(drawn.rgba(x, y).0 - union.rgba(x, y).0) > 24 {
                    differing += 1
                }
            }
            XCTAssertEqual(differing, 0, "\(item.style) \(config)")
        }
    }

    /// A whole page of very crowded dots and a small tile of it agree.
    func testExtra_crowdedPageMatchesDotByDotTiles() throws {
        for (style, config) in [("dotted", "r1=1.5,lw=0.8"), ("dotted", "r1=1.2,lw=1.5"), ("isodotted", "r1=1.3,lw=0.8")] {
            let scale = 4.0
            let whole = try render(a4.width, a4.height, style, config, scale: scale)
            for origin in [(0.0, 0.0), (300.0, 400.0), (545.0, 791.0)] {
                let region = CGRect(x: origin.0, y: origin.1, width: 50, height: 50)
                let tile = try render(a4.width, a4.height, style, config, scale: scale, region: region)
                let dx = Int(origin.0 * scale)
                let dy = Int(origin.1 * scale)
                var differing = 0
                var inked = 0
                for y in 0..<tile.height where y + dy < whole.height {
                    for x in 0..<tile.width where x + dx < whole.width {
                        if !tile.isPaper(x, y) { inked += 1 }
                        if abs(tile.rgba(x, y).0 - whole.rgba(x + dx, y + dy).0) > 16 { differing += 1 }
                    }
                }
                XCTAssertGreaterThan(inked, 1000, "\(style) \(origin)")
                XCTAssertLessThan(Double(differing), 0.005 * Double(tile.width * tile.height), "\(style) \(origin)")
            }
        }
    }


    func testExtra_overlappingTranslucentDotsArePaintedOnce() throws {
        let half = Rgba(r: 255, g: 127, b: 127)
        // Few dots (one path) and many dots (several paths in a layer).
        for side in [40.0, 400.0] {
            let page = try render(side, side, "dotted", "r1=4,lw=8,f1=ff000080", scale: 2)
            let middle = Int(side)
            for x in (middle - 8)...(middle + 8) {
                assertPixel(page, x, middle, half, "side \(side) x \(x)")
            }
        }
    }

    /// Core Graphics antialiases a diagonal a few levels differently under a shifted transform,
    /// so the channels are compared within 8.
    func testExtra_aTileMatchesTheSameAreaOfTheWholePage() throws {
        for style in allStyles {
            let config = "bli=3,r1=17"
            let whole = try render(300, 300, style, config, scale: 2)
            let tile = try render(300, 300, style, config, scale: 2, region: CGRect(x: 128, y: 128, width: 128, height: 128))
            var differing = 0
            for y in 0..<tile.height {
                for x in 0..<tile.width {
                    let a = tile.rgba(x, y)
                    let b = whole.rgba(x + 256, y + 256)
                    if abs(a.0 - b.0) > 8 || abs(a.1 - b.1) > 8 || abs(a.2 - b.2) > 8 { differing += 1 }
                }
            }
            XCTAssertEqual(differing, 0, style)
        }
    }

    // MARK: - Helpers

    private func timeBitmap(
        _ width: Double,
        _ height: Double,
        _ style: String,
        _ config: String,
        scale: Double
    ) throws -> Double {
        let bitmap = try XCTUnwrap(BitmapContext(
            width: Int((width * scale).rounded(.up)),
            height: Int((height * scale).rounded(.up))
        ))
        let start = Date()
        paint(bitmap, width, height, style, config, paper: white, scale: scale,
              region: CGRect(x: 0, y: 0, width: width, height: height))
        _ = bitmap.makeImage()
        return Date().timeIntervalSince(start)
    }

    /// One page through the app's exporter.
    private func exportPDF(_ width: Double, _ height: Double, _ style: String, _ config: String) throws -> Data {
        let page = Page(
            width: width,
            height: height,
            background: .solid(color: white, style: style, config: config),
            layers: [],
            node: XmlElement(name: "page")
        )
        let root = XmlElement(name: "xournal", attrs: [XmlAttr(name: "fileversion", value: "4")])
        let document = XoppDocument(
            creator: "paper-test",
            fileversion: 4,
            title: "T",
            pages: [page],
            xml: XmlDocument(declaration: xoppDeclaration, root: root)
        )
        return PdfExporter.makePDF(document: document, pdf: nil, cache: ImageCache(), assets: PdfAssetBag())
    }

    /// The first page of `data` through Core Graphics' PDF renderer.
    private func rasterisePDF(_ data: Data, _ width: Double, _ height: Double, scale: Double) throws -> Shot {
        let provider = try XCTUnwrap(CGDataProvider(data: data as CFData))
        let page = try XCTUnwrap(CGPDFDocument(provider)?.page(at: 1))
        let bitmap = try XCTUnwrap(BitmapContext(
            width: Int((width * scale).rounded(.up)),
            height: Int((height * scale).rounded(.up))
        ))
        bitmap.fill(white)
        bitmap.resetToPixels()
        bitmap.context.translateBy(x: 0, y: CGFloat(height * scale))
        bitmap.context.scaleBy(x: CGFloat(scale), y: CGFloat(-scale))
        bitmap.context.drawPDFPage(page)
        return Shot(
            bitmap,
            paper: white,
            width: Int((width * scale).rounded(.down)),
            height: Int((height * scale).rounded(.down))
        )
    }

    /// Dot centres straight from the spec's formulas.
    private func specCentres(
        _ style: String,
        _ width: Double,
        _ height: Double,
        side: Double,
        radius: Double
    ) -> [CGPoint] {
        var centres: [CGPoint] = []
        if style == "dotted" {
            for j in 0...Int(height / side) {
                for i in 0...Int(width / side) {
                    let x = Double(i) * side
                    let y = Double(j) * side
                    if x >= radius, x <= width - radius, y >= radius, y <= height - radius {
                        centres.append(CGPoint(x: x, y: y))
                    }
                }
            }
        } else {
            let p = side * 3.0.squareRoot() / 2
            let q = side / 2
            let n = Int(((width - 2 * side) / p).rounded(.down))
            let m = Int(((height - 2 * side) / q).rounded(.down))
            for i in 0...n {
                for j in 0...(2 * (m / 2)) where (i + j) % 2 == 1 {
                    centres.append(CGPoint(
                        x: (width - Double(n) * p) / 2 + Double(i) * p,
                        y: (height - Double(m) * q) / 2 + Double(j) * q
                    ))
                }
            }
        }
        return centres
    }

    private func checkMarginThirty(_ page: Shot) throws {
        XCTAssertEqual(page.columnRuns(200).count, 7)
        XCTAssertEqual(page.rowRuns(200).count, 7)
        for (x, y) in [(240, 140), (140, 240), (240, 660)] { assertPixel(page, x, y, grey) }
        for (x, y) in [(240, 116), (240, 690)] { assertPixel(page, x, y, white) }
    }

    private func paint(
        _ bitmap: BitmapContext,
        _ width: Double,
        _ height: Double,
        _ style: String,
        _ config: String,
        paper: Rgba,
        scale: Double,
        region: CGRect
    ) {
        let snapshot = PageSnapshot(
            width: width,
            height: height,
            background: .solid(color: paper, style: style, config: config),
            revision: 0,
            layers: []
        )
        PageRenderer.render(
            snapshot: snapshot,
            region: region,
            scale: scale,
            into: bitmap,
            cache: ImageCache(),
            assets: PdfAssetBag()
        )
    }

    private func render(
        _ width: Double,
        _ height: Double,
        _ style: String,
        _ config: String = "",
        paper: Rgba = white,
        scale: Double = 4,
        region: CGRect? = nil
    ) throws -> Shot {
        let area = region ?? CGRect(x: 0, y: 0, width: width, height: height)
        let bitmap = try XCTUnwrap(BitmapContext(
            width: Int((Double(area.width) * scale).rounded(.up)),
            height: Int((Double(area.height) * scale).rounded(.up))
        ))
        paint(bitmap, width, height, style, config, paper: paper, scale: scale, region: area)
        // A last row or column that the page covers only partly is left out of the checks.
        let wholeWidth = Int(((Double(area.width) * scale) + 1e-6).rounded(.down))
        let wholeHeight = Int(((Double(area.height) * scale) + 1e-6).rounded(.down))
        return Shot(bitmap, paper: paper, width: wholeWidth, height: wholeHeight)
    }

    private func assertPixel(
        _ page: Shot,
        _ x: Int,
        _ y: Int,
        _ color: Rgba,
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let p = page.rgba(x, y)
        let close = abs(p.0 - Int(color.r)) <= 3 && abs(p.1 - Int(color.g)) <= 3
            && abs(p.2 - Int(color.b)) <= 3 && p.3 == 255
        XCTAssertTrue(
            close,
            "\(message) pixel (\(x),\(y)) is \(p), wanted (\(color.r),\(color.g),\(color.b))",
            file: file,
            line: line
        )
    }

    private func assertRuns(
        _ runs: [(Int, Int)],
        _ expected: [(Int, Int)],
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let same = runs.count == expected.count
            && zip(runs, expected).allSatisfy { abs($0.0 - $1.0) <= 1 && abs($0.1 - $1.1) <= 1 }
        XCTAssertTrue(same, "\(message) runs \(runs), wanted \(expected)", file: file, line: line)
    }
}

/// A finished bitmap, read as bytes. `paper` is the colour that counts as no ink.
private struct Shot {
    let bytes: [UInt8]
    let width: Int
    let height: Int
    private let stride: Int
    private let paper: Rgba

    init(_ bitmap: BitmapContext, paper: Rgba, width: Int? = nil, height: Int? = nil) {
        stride = bitmap.context.bytesPerRow
        let count = stride * bitmap.height
        let data = bitmap.context.data!.assumingMemoryBound(to: UInt8.self)
        bytes = Array(UnsafeBufferPointer(start: data, count: count))
        self.width = width ?? bitmap.width
        self.height = height ?? bitmap.height
        self.paper = opaque(paper)
    }

    func rgba(_ x: Int, _ y: Int) -> (Int, Int, Int, Int) {
        let i = y * stride + x * 4
        return (Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2]), Int(bytes[i + 3]))
    }

    func isPaper(_ x: Int, _ y: Int) -> Bool {
        let i = y * stride + x * 4
        return abs(Int(bytes[i]) - Int(paper.r)) <= 2
            && abs(Int(bytes[i + 1]) - Int(paper.g)) <= 2
            && abs(Int(bytes[i + 2]) - Int(paper.b)) <= 2
    }

    var isBlank: Bool {
        for y in 0..<height {
            for x in 0..<width where !isPaper(x, y) { return false }
        }
        return true
    }

    var isOpaque: Bool {
        for y in 0..<height {
            for x in 0..<width where bytes[y * stride + x * 4 + 3] != 255 { return false }
        }
        return true
    }

    func columnRuns(_ x: Int) -> [(Int, Int)] {
        runs(length: height) { !isPaper(x, $0) }
    }

    func rowRuns(_ y: Int) -> [(Int, Int)] {
        runs(length: width) { !isPaper($0, y) }
    }

    private func runs(length: Int, inked: (Int) -> Bool) -> [(Int, Int)] {
        var found: [(Int, Int)] = []
        var start: Int?
        for i in 0..<length {
            if inked(i) {
                if start == nil { start = i }
            } else if let from = start {
                found.append((from, i - 1))
                start = nil
            }
        }
        if let from = start { found.append((from, length - 1)) }
        return found
    }

    /// Number of 8-connected groups of non-paper pixels.
    func dotCount() -> Int {
        var inked = [Bool](repeating: false, count: width * height)
        for y in 0..<height {
            for x in 0..<width { inked[y * width + x] = !isPaper(x, y) }
        }
        var groups = 0
        var queue: [Int] = []
        for seed in 0..<inked.count where inked[seed] {
            groups += 1
            inked[seed] = false
            queue.append(seed)
            while let at = queue.popLast() {
                let x = at % width
                let y = at / width
                for ny in max(0, y - 1)...min(height - 1, y + 1) {
                    for nx in max(0, x - 1)...min(width - 1, x + 1) where inked[ny * width + nx] {
                        inked[ny * width + nx] = false
                        queue.append(ny * width + nx)
                    }
                }
            }
        }
        return groups
    }
}

/// A block of pixels of the page.
private struct PixelWindow {
    let x: Int
    let y: Int
    let width: Int
    let height: Int
}

/// What a dot page should look like, worked out from the spec's formulas alone.
private struct DotOracle {
    let radius: Double
    private let isometric: Bool
    private let pitch: Double
    // dotted: first and last index each way
    private var columns = (0, -1)
    private var rows = (0, -1)
    // isometric: lattice origin, steps and last indices
    private var origin = (0.0, 0.0)
    private var step = (0.0, 0.0)
    private var last = (-1, -1)

    init(_ style: String, _ width: Double, _ height: Double, _ config: String) {
        var values: [String: Double] = ["r1": 14.17, "lw": 1.5]
        for item in config.split(separator: ",") {
            let pair = item.split(separator: "=")
            if let number = Double(pair[1]) { values[String(pair[0])] = number }
        }
        pitch = values["r1"]!
        radius = values["lw"]! / 2
        isometric = style == "isodotted"
        if isometric {
            let p = pitch * 3.0.squareRoot() / 2
            let q = pitch / 2
            let n = ((width - 2 * pitch) / p).rounded(.down)
            let m = ((height - 2 * pitch) / q).rounded(.down)
            origin = ((width - n * p) / 2, (height - m * q) / 2)
            step = (p, q)
            last = (Int(n), 2 * (Int(m) / 2))
        } else {
            let first = max(1, Int((radius / pitch).rounded(.up)))
            columns = (first, Int(((width - radius) / pitch).rounded(.down)))
            rows = (first, Int(((height - radius) / pitch).rounded(.down)))
        }
    }

    /// Distance from a point to the nearest dot centre.
    func gap(_ x: Double, _ y: Double) -> Double {
        if !isometric {
            let i = min(max(Int((x / pitch).rounded()), columns.0), columns.1)
            let j = min(max(Int((y / pitch).rounded()), rows.0), rows.1)
            let dx = x - Double(i) * pitch
            let dy = y - Double(j) * pitch
            return (dx * dx + dy * dy).squareRoot()
        }
        let i0 = min(max(Int(((x - origin.0) / step.0).rounded(.down)) - 1, 0), max(0, last.0 - 3))
        let j0 = min(max(Int(((y - origin.1) / step.1).rounded(.down)) - 1, 0), max(0, last.1 - 3))
        var best = Double.infinity
        var i = i0
        while i <= min(last.0, i0 + 3) {
            var j = j0
            while j <= min(last.1, j0 + 3) {
                if (i + j) & 1 == 1 {
                    let dx = x - origin.0 - Double(i) * step.0
                    let dy = y - origin.1 - Double(j) * step.1
                    best = min(best, dx * dx + dy * dy)
                }
                j += 1
            }
            i += 1
        }
        return best.squareRoot()
    }

    /// For each pixel: -1 wholly covered, -2 wholly bare, else the covered share in per cent.
    func map(_ window: PixelWindow, scale: Double) -> [Int8] {
        var result = [Int8](repeating: -2, count: window.width * window.height)
        let reach = 0.7072 / scale
        let margin = reach / 4
        var index = 0
        for row in 0..<window.height {
            for column in 0..<window.width {
                let left = Double(window.x + column) / scale
                let top = Double(window.y + row) / scale
                let middle = gap(left + 0.5 / scale, top + 0.5 / scale)
                if middle <= radius - reach {
                    result[index] = -1
                } else if middle < radius + reach {
                    var whole = true
                    var bare = true
                    var inside = 0
                    for a in 0...4 {
                        for b in 0...4 {
                            let d = gap(left + Double(a) / 4 / scale, top + Double(b) / 4 / scale)
                            if d > radius - margin { whole = false }
                            if d < radius + margin { bare = false }
                            if d <= radius { inside += 1 }
                        }
                    }
                    result[index] = whole ? -1 : bare ? -2 : Int8(inside * 4)
                }
                index += 1
            }
        }
        return result
    }

    struct Faults: CustomStringConvertible {
        var pale = 0 // covered ground more than 3 levels off the dot colour
        var stray = 0 // ink on bare paper
        var edge = 0 // a partly covered pixel far from its share
        var missing = 0 // a dot without ink at its centre
        var first = ""
        var total: Int { pale + stray + edge + missing }
        var description: String { "pale \(pale), stray \(stray), edge \(edge), missing \(missing); first \(first)" }
    }

    /// `shot` shows the page from pixel `shotOrigin`; nil means it is the window itself.
    func faults(
        in shot: Shot,
        window: PixelWindow,
        map: [Int8],
        scale: Double,
        dot: Rgba,
        pageWidth: Int,
        pageHeight: Int,
        shotOrigin: (Int, Int)? = nil
    ) -> Faults {
        let base = shotOrigin ?? (window.x, window.y)
        var found = Faults()
        let target = (Int(dot.r), Int(dot.g), Int(dot.b))
        func share(_ p: (Int, Int, Int, Int)) -> Double { Double(255 - p.1) / Double(255 - target.1) }
        func note(_ x: Int, _ y: Int, _ p: (Int, Int, Int, Int)) {
            if found.first.isEmpty { found.first = "pixel (\(x),\(y)) \(p)" }
        }
        var index = 0
        for row in 0..<window.height {
            let y = window.y + row
            for column in 0..<window.width {
                let x = window.x + column
                let expected = map[index]
                index += 1
                if x >= pageWidth || y >= pageHeight { continue }
                let p = shot.rgba(x - base.0, y - base.1)
                if expected == -1 {
                    if abs(p.0 - target.0) > 3 || abs(p.1 - target.1) > 3 || abs(p.2 - target.2) > 3 {
                        found.pale += 1
                        note(x, y, p)
                    }
                } else if expected == -2 {
                    if p.0 < 252 || p.1 < 252 || p.2 < 252 {
                        found.stray += 1
                        note(x, y, p)
                    }
                } else if abs(share(p) - Double(expected) / 100) > 0.5 {
                    found.edge += 1
                    note(x, y, p)
                }
            }
        }
        // Every dot whose centre is in the window.
        if radius * scale >= 1 {
            let right = min(window.x + window.width, pageWidth)
            let bottom = min(window.y + window.height, pageHeight)
            for centre in centres(
                Double(window.x) / scale..<Double(right) / scale,
                Double(window.y) / scale..<Double(bottom) / scale
            ) {
                let x = Int(Double(centre.x) * scale)
                let y = Int(Double(centre.y) * scale)
                if x >= right || y >= bottom { continue }
                let p = shot.rgba(x - base.0, y - base.1)
                if share(p) < 0.5 {
                    found.missing += 1
                    note(x, y, p)
                }
            }
        }
        return found
    }

    private func centres(_ xs: Range<Double>, _ ys: Range<Double>) -> [CGPoint] {
        var found: [CGPoint] = []
        let spacing = isometric ? step : (pitch, pitch)
        let shift = isometric ? origin : (0, 0)
        let limitX = isometric ? (0, last.0) : columns
        let limitY = isometric ? (0, last.1) : rows
        let i0 = max(limitX.0, Int(((xs.lowerBound - shift.0) / spacing.0).rounded(.down)))
        let i1 = min(limitX.1, Int(((xs.upperBound - shift.0) / spacing.0).rounded(.up)))
        let j0 = max(limitY.0, Int(((ys.lowerBound - shift.1) / spacing.1).rounded(.down)))
        let j1 = min(limitY.1, Int(((ys.upperBound - shift.1) / spacing.1).rounded(.up)))
        guard i0 <= i1, j0 <= j1 else { return [] }
        for i in i0...i1 {
            for j in j0...j1 where !isometric || (i + j) % 2 == 1 {
                let x = shift.0 + Double(i) * spacing.0
                let y = shift.1 + Double(j) * spacing.1
                if xs.contains(x) && ys.contains(y) { found.append(CGPoint(x: x, y: y)) }
            }
        }
        return found
    }
}
