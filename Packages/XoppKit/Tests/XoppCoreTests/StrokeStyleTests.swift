import Foundation
import XCTest
@testable import XoppCore

/// Line styles (issue #13, web #29). Ports `ink/lineStyle.test.ts`.
final class StrokeStyleTests: XCTestCase {
    private let black = Rgba(r: 0, g: 0, b: 0)
    private let blue = Rgba(r: 51, g: 51, b: 204)
    private let yellow = Rgba(r: 255, g: 255, b: 0)
    // Web `PEN_THICKNESS` fine / medium / thick and `HIGHLIGHTER_THICKNESS.medium`.
    private let fine = 0.85
    private let medium = 1.41
    private let thick = 2.26
    private let highlighterMedium = 8.5

    // MARK: dashesFor

    func testKeepsXournalppNamedPatternsForFineAndMediumPens() {
        for width in [0.2, fine, medium, namedLineStyleUpTo] {
            XCTAssertEqual(dashesFor(.dot, width: width), [0.5, 3])
            XCTAssertEqual(dashesFor(.dash, width: width), [6, 3])
            XCTAssertEqual(dashesFor(.dashdot, width: width), [6, 3, 0.5, 3])
            XCTAssertEqual(formatLineStyle(dashesFor(.dot, width: width)), "dot")
            XCTAssertEqual(formatLineStyle(dashesFor(.dash, width: width)), "dash")
            XCTAssertEqual(formatLineStyle(dashesFor(.dashdot, width: width)), "dashdot")
        }
    }

    func testSolidIsEmptyAndHasNoStyleAttribute() {
        XCTAssertEqual(dashesFor(.solid, width: 2), [])
        XCTAssertNil(formatLineStyle(dashesFor(.solid, width: 2)))
    }

    func testLooksDottedAtEveryWidth() {
        let widths = [0.2, 0.85, 1.41, 1.5, 2.26, 3, 5, 8.5, 12, 19.84, 40]
        for style in [LineStyle.dot, .dash, .dashdot] {
            for width in widths {
                let dashes = dashesFor(style, width: width)
                // The gap a viewer sees: the pattern's gap minus the two round caps.
                for (index, gap) in dashes.enumerated() where index % 2 == 1 {
                    XCTAssertGreaterThanOrEqual(gap - width, min(width, 1.5) - 0.01, "\(style) @ \(width)")
                }
                // Dots stay round: their "on" part never grows with the width.
                if style != .dash { XCTAssertTrue(dashes.contains(0.5), "\(style) @ \(width)") }
            }
        }
    }

    func testThickStrokesScaleWithTwoDecimalsThatCustKeepsExactly() throws {
        let dashes = dashesFor(.dot, width: thick)
        XCTAssertEqual(dashes, [0.5, 4.52])
        XCTAssertEqual(formatLineStyle(dashes), "cust: 0.50 4.52")
        XCTAssertEqual(parseLineStyle(try XCTUnwrap(formatLineStyle(dashes))), dashes)
        let highlighter = dashesFor(.dashdot, width: highlighterMedium)
        XCTAssertEqual(parseLineStyle(try XCTUnwrap(formatLineStyle(highlighter))), highlighter)
    }

    // MARK: lineStyleOf

    func testNamesEveryPatternDashesForMakesAtEveryWidth() {
        for style in LineStyle.allCases {
            for width in [0.5, 1.41, 2.26, 7, 19.84, 40] {
                XCTAssertEqual(lineStyleOf(dashesFor(style, width: width)), style, "\(style) @ \(width)")
            }
        }
    }

    func testReadsXournalppNamesAndCallsAnythingElseCustom() {
        XCTAssertEqual(lineStyleOf(parseLineStyle("dot")), .dot)
        XCTAssertEqual(lineStyleOf(parseLineStyle("dash")), .dash)
        XCTAssertEqual(lineStyleOf(parseLineStyle("dashdot")), .dashdot)
        XCTAssertNil(lineStyleOf(parseLineStyle("cust: 1 2 3")))
        XCTAssertEqual(lineStyleOf([]), .solid)
    }

    func testStoredLineStyleFallsBackToSolid() {
        XCTAssertEqual(storedLineStyle(""), .solid)
        XCTAssertEqual(storedLineStyle("wavy"), .solid)
        XCTAssertEqual(storedLineStyle("solid"), .solid)
        XCTAssertEqual(storedLineStyle("dot"), .dot)
        XCTAssertEqual(storedLineStyle("dash"), .dash)
        XCTAssertEqual(storedLineStyle("dashdot"), .dashdot)
        XCTAssertEqual(prefPenLineStyle, "xournal-pen-line-style")
        XCTAssertEqual(prefHighlighterLineStyle, "xournal-highlighter-line-style")
    }

    // MARK: .xopp round trip

    /// A stroke drawn the way the app does: begin with the style's dashes, extend, finish.
    private func drawn(_ style: LineStyle, _ width: Double, pressure: Double? = nil, tool: DrawingTool = .pen) -> Stroke {
        let draft = beginStroke(
            tool,
            color: black,
            width: width,
            sample: Sample(x: 50, y: 100, pressure: pressure),
            options: BeginOptions(pressure: pressure != nil, dashes: dashesFor(style, width: width))
        )
        for index in 1...20 {
            _ = extendStroke(draft, Sample(x: 50 + Double(index) * 10, y: 100 + Double(index % 3), pressure: pressure))
        }
        return finishStroke(draft, nil)
    }

    func testSavesXournalppStyleAttributeAndReopensUnchanged() throws {
        let strokes = [
            drawn(.solid, fine),
            drawn(.dot, fine),
            drawn(.dash, medium),
            drawn(.dashdot, fine),
            drawn(.dot, thick),
            drawn(.dot, fine, pressure: 0.6),
            drawn(.dash, highlighterMedium, tool: .highlighter),
        ]
        let doc = blankLinedDocument()
        for stroke in strokes { _ = try insertStroke(doc, pageIndex: 0, stroke: stroke) }
        let data = try write(doc)

        // The attribute exactly as Xournal++'s SaveHandler writes it; none for solid.
        let xml = String(decoding: try decodeXopp(data), as: UTF8.self)
        let tags = xml.components(separatedBy: "<stroke ").dropFirst().map { $0.prefix { $0 != ">" } }
        let styles: [String?] = tags.map { tag in
            guard let range = tag.range(of: "style=\"") else { return nil }
            return String(tag[range.upperBound...].prefix { $0 != "\"" })
        }
        XCTAssertEqual(styles, [nil, "dot", "dash", "dashdot", "cust: 0.50 4.52", "dot", "cust: 34.00 17.00"])
        XCTAssertFalse(xml.contains("style=\"plain\""))
        XCTAssertFalse(xml.contains("style=\"solid\""))

        let reopened = try read(data: data).pages[0].layers[0].elements.compactMap(\.stroke)
        XCTAssertEqual(reopened.map(\.dashes), strokes.map(\.dashes))
        XCTAssertEqual(reopened.map { lineStyleOf($0.dashes) }, [.solid, .dot, .dash, .dashdot, .dot, .dot, .dash])
        XCTAssertTrue(reopened.allSatisfy { $0.cap == .round })
        XCTAssertEqual(reopened.map(\.tool), ["pen", "pen", "pen", "pen", "pen", "pen", "highlighter"])
        // A fountain stroke keeps its widths alongside the style.
        XCTAssertTrue(strokeHasPressure(reopened[5]))
    }

    func testReadsAFileXournalppWroteWithEveryNamedStyle() throws {
        let xml = """
        <?xml version="1.0" standalone="no"?>
        <xournal creator="xournalpp 1.2.7" fileversion="4">
        <page width="595" height="842"><background type="solid" color="#ffffffff" style="plain"/><layer>
        <stroke tool="pen" color="#000000ff" width="1.41" capStyle="round" style="dot">10 10 100 10</stroke>
        <stroke tool="pen" color="#000000ff" width="1.41" capStyle="round" style="dash">10 20 100 20</stroke>
        <stroke tool="pen" color="#000000ff" width="1.41" capStyle="round" style="dashdot">10 30 100 30</stroke>
        <stroke tool="pen" color="#000000ff" width="1.41" capStyle="round">10 40 100 40</stroke>
        </layer></page></xournal>
        """
        let strokes = try read(data: Data(xml.utf8)).pages[0].layers[0].elements.compactMap(\.stroke)
        XCTAssertEqual(strokes.map(\.dashes), [[0.5, 3], [6, 3], [6, 3, 0.5, 3], []])
        XCTAssertEqual(strokes.map { lineStyleOf($0.dashes) }, [.dot, .dash, .dashdot, .solid])
    }

    /// Cross-app (web PR #32): a file xournal-web wrote with every style, `cust:` ones included
    /// (`Fixtures/public/line-styles-web`, see its SOURCE.md). iOS reads it and writes it back byte
    /// for byte, through gzip too, and drawing the same strokes here gives the same file.
    func testWebFileRoundTripsByteIdentically() throws {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "doc", withExtension: "xml", subdirectory: "Fixtures/public/line-styles-web")
        )
        let web = try Data(contentsOf: url)
        let doc = try read(data: web)
        XCTAssertEqual(String(decoding: doc.saver.xml(doc), as: UTF8.self), String(decoding: web, as: UTF8.self))
        let reopened = try read(data: try write(doc))
        XCTAssertEqual(reopened.saver.xml(reopened), web)

        let strokes = doc.pages[0].layers[0].elements.compactMap(\.stroke)
        XCTAssertEqual(strokes.map { formatLineStyle($0.dashes) }, [
            nil, "dot", "dash", "dashdot", "cust: 0.50 4.52", "cust: 9.04 4.52 0.50 4.52", "dash", "cust: 0.50 17.00",
        ])
        XCTAssertEqual(strokes.map { lineStyleOf($0.dashes) }, [.solid, .dot, .dash, .dashdot, .dot, .dashdot, .dash, .dot])

        // The same inputs drawn on iOS (the web generator's `add` calls) make the same bytes.
        let header = """
        <?xml version="1.0" standalone="no"?>
        <xournal creator="xournal-web" fileversion="4">
        <title>Line styles from the web</title>
        <page width="595.27559100" height="841.88976400">
        <background type="solid" color="#ffffffff" style="plain"/>
        <layer/>
        </page>
        </xournal>
        """
        let mine = try read(data: Data(header.utf8))
        var y = 60.0
        func add(_ style: LineStyle, _ width: Double, _ pressure: Double?, _ tool: DrawingTool, _ color: Rgba) throws {
            let draft = beginStroke(
                tool,
                color: color,
                width: width,
                sample: Sample(x: 50, y: y, pressure: pressure),
                options: BeginOptions(pressure: pressure != nil, dashes: dashesFor(style, width: width))
            )
            for index in 1...12 {
                _ = extendStroke(draft, Sample(x: 50 + Double(index) * 37.5, y: y + Double(index % 3) * 1.25, pressure: pressure))
            }
            _ = try insertStroke(mine, pageIndex: 0, stroke: finishStroke(draft, nil))
            y += 40
        }
        try add(.solid, 0.85, nil, .pen, blue)
        try add(.dot, 0.85, nil, .pen, blue)
        try add(.dash, 1.41, nil, .pen, blue)
        try add(.dashdot, 0.85, nil, .pen, blue)
        try add(.dot, 2.26, nil, .pen, blue)
        try add(.dashdot, 2.26, nil, .pen, blue)
        try add(.dash, 1.41, 0.6, .pen, blue)
        try add(.dot, 8.5, nil, .highlighter, yellow)
        XCTAssertEqual(String(decoding: mine.saver.xml(mine), as: UTF8.self), String(decoding: web, as: UTF8.self))
    }

    func testSolidStrokeXmlIsByteIdenticalToBefore() {
        let draft = beginStroke(
            .pen,
            color: blue,
            width: 1.41,
            sample: Sample(x: 10, y: 20, pressure: nil),
            options: BeginOptions(pressure: false, dashes: dashesFor(.solid, width: 1.41))
        )
        _ = extendStroke(draft, Sample(x: 80, y: 20, pressure: nil))
        let stroke = finishStroke(draft, nil)
        XCTAssertNil(strokeToNode(stroke).value(forAttribute: "style"))
        XCTAssertEqual(
            strokeXML(stroke),
            "<stroke tool=\"pen\" color=\"#3333ccff\" width=\"1.41\" capStyle=\"round\">10 20 80 20</stroke>"
        )
    }

    func testDraftsPreviewsAndShapesCarryTheDashes() {
        let dashdot = dashesFor(.dashdot, width: 2)
        let draft = beginStroke(
            .pen,
            color: blue,
            width: 2,
            sample: Sample(x: 10, y: 10, pressure: nil),
            options: BeginOptions(pressure: false, dashes: dashdot)
        )
        XCTAssertEqual(cloneDraft(draft).dashes, dashdot)
        XCTAssertEqual(previewStroke(draft, predicted: [Sample(x: 50, y: 10, pressure: nil)]).dashes, dashdot)

        let dot = dashesFor(.dot, width: 2)
        XCTAssertEqual(pathStroke(.pen, [Pt(x: 0, y: 0), Pt(x: 100, y: 0)], blue, 2, dashes: dot).dashes, dot)
        XCTAssertEqual(shapeStroke(.arrow, Pt(x: 0, y: 0), Pt(x: 80, y: 40), blue, 2, dashes: dot).dashes, dot)
        XCTAssertEqual(
            splineStroke([Pt(x: 0, y: 0), Pt(x: 40, y: 20), Pt(x: 80, y: 0)], blue, 2, dashes: dot).dashes,
            dot
        )
        XCTAssertEqual(highlightStroke(.line, Pt(x: 0, y: 0), Pt(x: 80, y: 0), yellow, 8.5, dashes: dot).dashes, dot)
        // The highlight box is a filled area with a hairline edge: it stays solid.
        XCTAssertEqual(highlightStroke(.rect, Pt(x: 0, y: 0), Pt(x: 80, y: 40), yellow, 8.5, dashes: dot).dashes, [])
    }
}
