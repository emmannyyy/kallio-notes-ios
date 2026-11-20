import CoreGraphics
import XCTest
import XoppCore
@testable import XoppRender

/// Line spacing and the margin colour, one small page per style. Not a pixel match.
final class PaperStyleTests: XCTestCase {
    func testLinedSpacingAndMarginColour() throws {
        let page = try render(style: "lined", config: "", width: 200, height: 220)
        let first = try XCTUnwrap(bluestRow(page, x: 40, from: 70, to: 90))
        let second = try XCTUnwrap(bluestRow(page, x: 40, from: 96, to: 112))
        XCTAssertLessThanOrEqual(abs(first - 80), 1, "header line at \(first)")
        XCTAssertLessThanOrEqual(abs((second - first) - 24), 1, "spacing \(second - first)")
        let margin = try XCTUnwrap(pinkestColumn(page, y: 20, from: 64, to: 80))
        XCTAssertLessThanOrEqual(abs(margin - 72), 1, "margin at \(margin)")
        let pink = page.pixel(x: margin, y: 20)
        let beside = page.pixel(x: margin + 8, y: 20)
        XCTAssertGreaterThan(Int(pink.r) - Int(pink.g), Int(beside.r) - Int(beside.g) + 40)
    }

    func testNegativeMarginSitsInFromTheRight() throws {
        let page = try render(style: "lined", config: "m1=-72", width: 200, height: 220)
        let margin = try XCTUnwrap(pinkestColumn(page, y: 20, from: 110, to: 150))
        XCTAssertLessThanOrEqual(abs(margin - (200 - 72)), 1, "margin at \(margin)")
    }

    func testRuledHasNoMarginLine() throws {
        let page = try render(style: "ruled", config: "", width: 200, height: 220)
        let first = try XCTUnwrap(bluestRow(page, x: 40, from: 70, to: 90))
        XCTAssertLessThanOrEqual(abs(first - 80), 1, "ruled line at \(first)")
        let atMargin = page.pixel(x: 72, y: 20)
        XCTAssertGreaterThan(Int(atMargin.r), 240)
        XCTAssertGreaterThan(Int(atMargin.g), 240)
        XCTAssertGreaterThan(Int(atMargin.b), 240)
    }

    func testGraphSpacing() throws {
        let page = try render(style: "graph", config: "", width: 80, height: 80)
        let columns = darkColumns(page, y: 40, from: 8, to: 70)
        XCTAssertGreaterThanOrEqual(columns.count, 4, "columns \(columns)")
        let gaps = zip(columns, columns.dropFirst()).map { $1 - $0 }
        XCTAssertTrue(gaps.allSatisfy { (13...15).contains($0) }, "columns \(columns)")
    }

    func testDottedHasDotsOnTheGridAndNotBetween() throws {
        let page = try render(style: "dotted", config: "", width: 60, height: 60)
        let on = page.pixel(x: 14, y: 14)
        let off = page.pixel(x: 7, y: 7)
        XCTAssertLessThan(Int(on.r), 220)
        XCTAssertGreaterThan(Int(off.r), 240)
    }

    func testStavesAreFiveLinesApart() throws {
        let page = try render(style: "staves", config: "", width: 160, height: 200)
        var starts: [Int] = []
        var previous = false
        for y in 70..<120 {
            let dark = Int(page.pixel(x: 80, y: y).r) < 230
            if dark, !previous { starts.append(y) }
            previous = dark
        }
        XCTAssertGreaterThanOrEqual(starts.count, 5, "starts \(starts)")
        let gaps = zip(starts, starts.dropFirst()).map { $1 - $0 }
        XCTAssertTrue(gaps.prefix(4).allSatisfy { $0 == 5 }, "starts \(starts)")
    }

    func testBadConfigFallsBackToPlainPaper() throws {
        let styles = ["plain", "lined", "ruled", "graph", "dotted", "staves", "isograph", "isodotted"]
        let configs = ["r1=0", "r1=1e-320", "r1=0.01", "bli=1e30", "lw=1e308", "r1=", "lw=nan"]
        for style in styles {
            for config in configs {
                let started = Date()
                let page = try render(style: style, config: config, width: 400, height: 400)
                let elapsed = Date().timeIntervalSince(started)
                XCTAssertLessThan(elapsed, 0.1, "\(style) \(config) took \(elapsed)")
                XCTAssertEqual(Int(page.pixel(x: 8, y: 8).a), 255, "\(style) \(config)")
            }
        }
    }

    func testIsometricDotsAreNotABlankPage() throws {
        let dotted = try render(style: "isodotted", config: "", width: 80, height: 80)
        let graph = try render(style: "isograph", config: "", width: 80, height: 80)
        XCTAssertGreaterThan(darkCount(dotted), 10)
        XCTAssertGreaterThan(darkCount(graph), 10)
        let same = PixelCompare.mismatchFraction(
            dotted,
            graph,
            in: CGRect(x: 0, y: 0, width: 80, height: 80),
            channelThreshold: 8
        )
        XCTAssertGreaterThan(same, 0.01)
    }

    private func render(style: String, config: String, width: Double, height: Double) throws -> BitmapContext {
        let page = Page(
            width: width,
            height: height,
            background: .solid(color: white, style: style, config: config),
            layers: [],
            node: XmlElement(name: "page")
        )
        let bitmap = try XCTUnwrap(BitmapContext(width: Int(width), height: Int(height)))
        PageRenderer.render(
            snapshot: PageSnapshot(page: page),
            region: CGRect(x: 0, y: 0, width: width, height: height),
            scale: 1,
            into: bitmap,
            cache: ImageCache(),
            assets: PdfAssetBag()
        )
        return bitmap
    }

    private func bluestRow(_ bitmap: BitmapContext, x: Int, from: Int, to: Int) -> Int? {
        var best: (y: Int, score: Int)?
        for y in from...to {
            let pixel = bitmap.pixel(x: x, y: y)
            let score = Int(pixel.b) - Int(pixel.r)
            if best == nil || score > best!.score { best = (y, score) }
        }
        guard let best, best.score > 20 else { return nil }
        return best.y
    }

    private func pinkestColumn(_ bitmap: BitmapContext, y: Int, from: Int, to: Int) -> Int? {
        var best: (x: Int, score: Int)?
        for x in from...to {
            let pixel = bitmap.pixel(x: x, y: y)
            let score = Int(pixel.r) - Int(pixel.g)
            if best == nil || score > best!.score { best = (x, score) }
        }
        guard let best, best.score > 40 else { return nil }
        return best.x
    }

    private func darkColumns(_ bitmap: BitmapContext, y: Int, from: Int, to: Int) -> [Int] {
        var columns: [Int] = []
        var previous = false
        for x in from...to {
            let pixel = bitmap.pixel(x: x, y: y)
            let dark = Int(pixel.r) < 245 && Int(pixel.g) < 245
            if dark, !previous { columns.append(x) }
            previous = dark
        }
        return columns
    }

    private func darkCount(_ bitmap: BitmapContext) -> Int {
        var count = 0
        for y in 0..<bitmap.height {
            for x in 0..<bitmap.width where bitmap.pixel(x: x, y: y).r < 200 {
                count += 1
            }
        }
        return count
    }
}
