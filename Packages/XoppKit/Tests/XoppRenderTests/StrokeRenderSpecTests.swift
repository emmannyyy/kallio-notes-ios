// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec stroke-render.md (see CLEANROOM.md).

import CoreGraphics
import Foundation
import XCTest
import XoppCore
@testable import XoppRender

/// The acceptance tests of stroke-render.md, numbered as in the spec.
final class StrokeRenderSpecTests: XCTestCase {
    private let ink = Rgba(r: 0, g: 0, b: 0)
    private let red = Rgba(r: 255, g: 0, b: 0)
    private let yellow = Rgba(r: 255, g: 255, b: 0)
    private let paperWhite = Rgba(r: 255, g: 255, b: 255)

    // MARK: - Constant width

    func test01_caps() throws {
        let expected: [(CapStyle, ClosedRange<Int>, Double)] = [
            (.round, 32...167, 2120), (.butt, 40...159, 1920), (.square, 32...167, 2176),
        ]
        for (cap, columns, area) in expected {
            let canvas = try render(200, 80, scale: 4, [p(10, 10), p(40, 10)], width: 4, cap: cap)
            for row in 32...47 { assertInk(canvas, 100, row) }
            assertPaper(canvas, 100, 31)
            assertPaper(canvas, 100, 48)
            assertBounds(canvas, columns: columns, rows: nil)
            assertArea(canvas, area, 0.01)
            if cap == .square { assertInk(canvas, 33, 33) } else { assertPaper(canvas, 33, 33) }
        }
    }

    func test02_roundJoin() throws {
        let canvas = try render(200, 200, scale: 4, [p(10, 30), p(30, 30), p(30, 10)], width: 8, cap: .butt)
        assertInk(canvas, 130, 130)
        assertGrey(canvas, 131, 131, 207, 30)
        assertPaper(canvas, 134, 134)
    }

    func test03_antiAliasing() throws {
        let half = try render(40, 20, scale: 1, [p(5, 10.5), p(35, 10.5)], width: 1)
        assertInk(half, 20, 10)
        assertPaper(half, 20, 9)
        assertPaper(half, 20, 11)
        let whole = try render(40, 20, scale: 1, [p(5, 10), p(35, 10)], width: 1)
        assertGrey(whole, 20, 9, 128, 10)
        assertGrey(whole, 20, 10, 128, 10)
        assertPaper(whole, 20, 8)
        assertPaper(whole, 20, 11)
        let thin = try render(200, 80, scale: 4, [p(10, 10), p(40, 10)], width: 0.85)
        XCTAssertEqual(columnCoverage(thin, 100), 3.4, accuracy: 0.2)
    }

    // MARK: - Pressure outline

    func test04_wideningStep() throws {
        let canvas = try render(240, 160, scale: 4, [p(10, 20, 4), p(30, 20, 12), p(50, 20)], width: 99)
        for (column, coverage) in [(60, 16.0), (100, 28), (140, 48), (160, 48)] {
            XCTAssertEqual(columnCoverage(canvas, column), coverage, accuracy: 1, "column \(column)")
        }
        assertBounds(canvas, columns: 32...223, rows: 56...103)
        assertInk(canvas, 80, 73)
        assertPaper(canvas, 80, 71)
        assertInk(canvas, 160, 57)
        assertPaper(canvas, 160, 55)
        assertArea(canvas, 6651, 0.01)
    }

    func test05_narrowingStep() throws {
        let canvas = try render(240, 160, scale: 4, [p(10, 20, 12), p(30, 20, 4), p(50, 20)])
        for (column, coverage) in [(60, 48.0), (100, 48), (140, 25), (180, 16)] {
            XCTAssertEqual(columnCoverage(canvas, column), coverage, accuracy: 1, "column \(column)")
        }
        assertArea(canvas, 6651, 0.01)
    }

    func test06_widthChangesFasterThanDistance() throws {
        let canvas = try render(240, 160, scale: 4, [p(20, 20, 2), p(21, 20, 16), p(22, 20, 2), p(40, 20)])
        for (x, y) in [(84, 50), (84, 110), (54, 80), (120, 80)] { assertInk(canvas, x, y) }
        assertPaper(canvas, 120, 84)
        assertPaper(canvas, 120, 70)
        assertBounds(canvas, columns: 52...163, rows: 48...111)
        assertArea(canvas, 3815, 0.01)
    }

    func test07_corner() throws {
        let canvas = try render(200, 200, scale: 4, [p(10, 30, 8), p(30, 30, 8), p(30, 10)])
        assertInk(canvas, 130, 130)
        assertGrey(canvas, 131, 131, 207, 30)
        assertPaper(canvas, 134, 134)
        assertInk(canvas, 105, 105)
        assertPaper(canvas, 103, 103)
    }

    func test08_unionProperty() throws {
        let lists: [(String, [StrokePoint])] = [
            ("a", [p(10, 15, 8), p(50, 20, 8), p(12, 28)]),
            ("b", [p(10, 20, 8), p(50, 20, 4), p(25, 20)]),
            ("c", [p(10, 10, 5), p(45, 30, 5), p(45, 10, 5), p(10, 30, 5), p(10, 5)]),
            ("d", [p(5, 10, 7), p(9, 30, 2), p(13, 10, 7), p(17, 30, 2), p(21, 10, 7), p(25, 30)]),
            ("e", [p(20, 20, 10), p(20.5, 20, 10), p(21, 20.5, 10), p(21, 21, 10), p(20.5, 21.5, 10), p(25, 25)]),
            ("f", wave()),
        ]
        for (name, points) in lists {
            let canvas = try render(240, 160, scale: 4, points)
            let capsules = referenceCapsules(points, dashes: [], phase: 0, largerAtBoundary: false)
            let reference = supersample(capsules, width: 240, height: 160, scale: 4)
            var worst = 0.0
            var area = 0.0
            var referenceArea = 0.0
            for y in 0..<160 {
                for x in 0..<240 {
                    let actual = coverage(canvas, x, y)
                    let wanted = reference[y * 240 + x]
                    worst = max(worst, abs(actual - wanted))
                    area += actual
                    referenceArea += wanted
                }
            }
            XCTAssertLessThanOrEqual(worst, 0.25, "list \(name)")
            XCTAssertEqual(area, referenceArea, accuracy: referenceArea * 0.01, "list \(name)")
        }
    }

    func test09_noHeavierEdgesFromManySegments() throws {
        let points = (0...60).map { p(5 + 0.5 * Double($0), 10, 1) }
        let canvas = try render(40, 20, scale: 1, points)
        assertGrey(canvas, 15, 9, 128, 10)
        assertGrey(canvas, 15, 10, 128, 10)
        assertGrey(canvas, 25, 9, 128, 10)
        assertPaper(canvas, 15, 8)
        assertPaper(canvas, 15, 11)
    }

    func test10_coincidentPoints() throws {
        let bent = try render(240, 160, scale: 4, [p(10, 20, 4), p(30, 20, 6), p(30, 20, 6), p(40, 30, 4), p(50, 30)])
        assertInk(bent, 120, 80)
        assertArea(bent, 3576, 0.015)
        let disc = try render(240, 160, scale: 4, [p(20, 20, 6), p(20, 20, 6), p(20, 20)])
        assertArea(disc, 452, 0.02)
        assertInk(disc, 80, 80)
    }

    func test11_capIgnoredOnPressure() throws {
        let canvas = try render(240, 160, scale: 4, [p(10, 20, 8), p(50, 20)], cap: .butt)
        assertBounds(canvas, columns: 24...215, rows: 64...95)
    }

    func test12_lastZIgnored() throws {
        let images = try [-1.0, 0, 50].map { last in
            bytes(try render(240, 160, scale: 4, [p(10, 20, 4), p(30, 20, 12), p(50, 20, last)]))
        }
        XCTAssertEqual(images[0], images[1])
        XCTAssertEqual(images[0], images[2])
    }

    // MARK: - Gaps

    func test13_gapValues() throws {
        for gap in [0.0, -2, -1, .nan] {
            let points = [p(10, 10, 4), p(20, 10, 4), p(30, 10, gap), p(40, 10, 4), p(50, 10)]
            let canvas = try render(240, 80, scale: 4, points)
            assertRuns(rowRuns(canvas, 40), [32...127, 152...207], "gap \(gap)")
        }
    }

    func test14_leadingTrailingAndAllGaps() throws {
        let leading = try render(240, 80, scale: 4, [p(10, 10, 0), p(20, 10, 4), p(30, 10, 4), p(40, 10)], width: 6)
        assertRuns(rowRuns(leading, 40), [72...167])
        let trailing = try render(240, 80, scale: 4, [p(10, 10, 4), p(20, 10, 4), p(30, 10, 0), p(40, 10)], width: 6)
        assertRuns(rowRuns(trailing, 40), [32...127])
        assertBlank(try render(240, 80, scale: 4, [p(10, 10, 0), p(20, 10, 0), p(30, 10)], width: 6))
        assertBlank(try render(240, 80, scale: 4, [p(10, 10), p(20, 10), p(30, 10, 5)], width: 6))
    }

    // MARK: - Dashes

    private var line: [StrokePoint] { [p(10, 10), p(50, 10)] }

    private func dashed(
        _ dashes: [Double], cap: CapStyle = .butt, phase: Double = 0, points: [StrokePoint]? = nil
    ) throws -> BitmapContext {
        try render(240, 80, scale: 4, points ?? line, width: 2, cap: cap, dashes: dashes, phase: phase)
    }

    func test15_dashButtRuns() throws {
        assertRuns(rowRuns(try dashed([6, 3]), 40), [40...63, 76...99, 112...135, 148...171, 184...199])
        assertRuns(rowRuns(try dashed([5]), 40), [40...59, 80...99, 120...139, 160...179])
        assertRuns(
            rowRuns(try dashed([4, 2, 1]), 40),
            [40...55, 64...67, 84...91, 96...111, 120...123, 140...147, 152...167, 176...179, 196...199]
        )
    }

    func test16_dashRoundAndSquare() throws {
        let runs = [36...67, 72...103, 108...139, 144...175, 180...203]
        assertRuns(rowRuns(try dashed([6, 3], cap: .round), 40), runs)
        assertRuns(rowRuns(try dashed([6, 3], cap: .square), 40), runs)
        assertArea(try dashed([6, 3]), 896, 0.015)
        assertArea(try dashed([6, 3], cap: .round), 1146, 0.015)
        assertArea(try dashed([6, 3], cap: .square), 1216, 0.015)

        let dots = rowRuns(try dashed([0, 5], cap: .round), 40).filter { $0.lowerBound < 190 }
        assertRuns(dots, stride(from: 36, through: 176, by: 20).map { $0...($0 + 7) })
        assertBlank(try dashed([0, 5]))
    }

    func test17_dashPhase() throws {
        let shifted = [40...55, 68...91, 104...127, 140...163, 176...199]
        for phase in [2.0, 11, 20] {
            assertRuns(rowRuns(try dashed([6, 3], phase: phase), 40), shifted, "phase \(phase)")
        }
        assertRuns(Array(rowRuns(try dashed([6, 3], phase: 4.5), 40).prefix(2)), [40...45, 58...81])
        let unshifted = bytes(try dashed([6, 3]))
        for phase in [9.0, -3, .nan, .infinity] {
            XCTAssertEqual(bytes(try dashed([6, 3], phase: phase)), unshifted, "phase \(phase)")
        }
        assertRuns(rowRuns(try dashed([5], phase: 7), 40), [52...71, 92...111, 132...151, 172...191])
        XCTAssertEqual(bytes(try dashed([5], phase: 10)), bytes(try dashed([5])))
        assertRuns(Array(rowRuns(try dashed([5], phase: 12), 40).prefix(2)), [40...51, 72...91])
    }

    func test18_dashAroundCorner() throws {
        let points = [p(10, 10), p(20, 10), p(20, 40)]
        let canvas = try render(200, 200, scale: 4, points, width: 2, cap: .butt, dashes: [8, 4])
        assertRuns(rowRuns(canvas, 40).prefix(1).map { $0 }, [40...71])
        assertRuns(columnRuns(canvas, 80), [48...79, 96...127, 144...159])
    }

    func test19_dashedPressure() throws {
        let points = [p(10, 10, 2), p(30, 10, 2), p(50, 10)]
        let round = try dashed([6, 3], cap: .round, points: points)
        assertRuns(rowRuns(round, 40), [36...67, 72...103, 108...139, 144...175, 180...203])
        XCTAssertEqual(bytes(round), bytes(try dashed([6, 3], cap: .butt, points: points)))
        let phased = try dashed([6, 3], cap: .round, phase: 3, points: points)
        assertRuns(rowRuns(phased, 40), [36...55, 60...91, 96...127, 132...163, 168...199])
    }

    func test20_roundDashEndsOnPressure() throws {
        let canvas = try dashed([6, 6], points: [p(10, 10, 4), p(30, 10, 4), p(50, 10)])
        assertRuns(rowRuns(canvas, 40), [32...71, 80...119, 128...167, 176...207])
        assertRuns(rowRuns(canvas, 33), [35...68, 83...116, 131...164, 179...204])
    }

    func test21_patternCrossesGaps() throws {
        let middle = try dashed([6, 3], points: [p(10, 10, 2), p(20, 10, 0), p(27, 10, 2), p(50, 10)])
        assertRuns(rowRuns(middle, 40), [36...67, 72...83, 108...139, 144...175, 180...203])
        let leading = try dashed([6, 3], points: [p(10, 10, 0), p(17, 10, 2), p(50, 10)])
        assertRuns(rowRuns(leading, 40), [72...103, 108...139, 144...175, 180...203])
    }

    func test22_dashedUnionProperty() throws {
        let patterns: [[Double]] = [[6, 3], [0.5, 3], [6, 3, 0.5, 3], [5], [4, 2, 1], [0, 5]]
        let corner = [p(10, 20, 4), p(25, 20, 4), p(25, 35, 8), p(55, 35)]
        var cases: [(String, [StrokePoint], [Double], Double)] = []
        for pattern in patterns {
            cases.append(("wave \(pattern)", wave(), pattern, 0))
            cases.append(("wave phased \(pattern)", wave(), pattern, 7.3))
            cases.append(("corner \(pattern)", corner, pattern, 0))
        }
        for (name, points, pattern, phase) in cases {
            let canvas = try render(240, 160, scale: 4, points, dashes: pattern, phase: phase)
            // At a boundary on a stroke point either radius is allowed, so there are two references.
            let small = supersample(
                referenceCapsules(points, dashes: pattern, phase: phase, largerAtBoundary: false),
                width: 240, height: 160, scale: 4
            )
            let large = supersample(
                referenceCapsules(points, dashes: pattern, phase: phase, largerAtBoundary: true),
                width: 240, height: 160, scale: 4
            )
            let actual = area(canvas)
            XCTAssertGreaterThanOrEqual(actual, small.reduce(0, +) * 0.985, name)
            XCTAssertLessThanOrEqual(actual, large.reduce(0, +) * 1.015, name)
            var missing = 0
            for y in 0..<160 {
                for x in 0..<240 where small[y * 240 + x] == 1 && canvas.pixel(x: x, y: y).r >= 253 {
                    missing += 1
                }
            }
            XCTAssertEqual(missing, 0, name)
        }
    }

    /// The number in the last sentence of spec test 22.
    func test22_statedAreaForFiveOnCorner() throws {
        let corner = [p(10, 20, 4), p(25, 20, 4), p(25, 35, 8), p(55, 35)]
        assertArea(try render(240, 160, scale: 4, corner, dashes: [5]), 5442, 0.015)
    }

    func test23_invalidListsAreSolid() throws {
        let lists: [[Double]] = [[0, 0], [0], [-2, 4], [.nan, 4], [.infinity, 4], [4, -0.5], [1e-7]]
        for points in [line, [p(10, 10, 2), p(50, 10)]] {
            let solid = bytes(try dashed([], cap: .round, points: points))
            for list in lists {
                XCTAssertEqual(bytes(try dashed(list, cap: .round, points: points)), solid, "\(list)")
            }
        }
    }

    func test24_hugePhase() throws {
        for points in [[p(2, 10), p(18, 10)], [p(2, 10, 2), p(18, 10)]] {
            let canvas = try render(80, 80, scale: 4, points, width: 2, dashes: [6, 3], phase: 1e15)
            assertRuns(rowRuns(canvas, 40), [4...31, 36...67])
        }
    }

    // MARK: - Dots

    private var dot: [StrokePoint] { [p(10, 10), p(10, 10)] }

    func test25_constantDots() throws {
        let round = try render(80, 80, scale: 4, dot, width: 6)
        assertBounds(round, columns: 28...51, rows: 28...51)
        assertArea(round, 452, 0.02)
        let ignored = try render(80, 80, scale: 4, dot, width: 6, dashes: [0.5, 3], phase: 2)
        XCTAssertEqual(bytes(ignored), bytes(round))

        assertBlank(try render(80, 80, scale: 4, dot, width: 6, cap: .butt))

        let square = try render(80, 80, scale: 4, dot, width: 6, cap: .square)
        assertArea(square, 576, 0.02)
        for (x, y) in [(40, 40), (40, 25), (25, 40), (54, 40), (40, 54)] { assertInk(square, x, y) }
        for (x, y) in [(29, 29), (50, 50), (40, 22)] { assertPaper(square, x, y) }

        assertArea(try render(80, 80, scale: 4, [p(10, 10), p(10, 10), p(10, 10)], width: 6), 452, 0.02)
        assertBlank(try render(80, 80, scale: 4, [p(10, 10), p(10, 10), p(10, 10)], width: 6, cap: .butt))
    }

    func test26_pressureDots() throws {
        for cap in [CapStyle.round, .butt, .square] {
            for dashes in [[], [0.5, 3]] as [[Double]] {
                let canvas = try render(
                    80, 80, scale: 4, [p(10, 10, 8), p(10, 10)], width: 2, cap: cap, dashes: dashes, phase: 2
                )
                assertBounds(canvas, columns: 24...55, rows: 24...55)
                assertArea(canvas, 804, 0.02)
            }
        }
        for z in [0.0, -3, .nan] {
            assertBlank(try render(80, 80, scale: 4, [p(10, 10, z), p(10, 10)], width: 2))
        }
    }

    func test27_tooFewPoints() throws {
        for points in [[], [p(10, 10)], [p(10, 10, 5)]] as [[StrokePoint]] {
            assertBlank(try render(80, 80, scale: 4, points, width: 6))
        }
    }

    // MARK: - Range

    func test28_range() throws {
        let points = [p(10, 10), p(20, 10), p(30, 10), p(40, 10)]
        func ranged(_ range: Range<Int>) throws -> BitmapContext {
            try render(200, 80, scale: 4, points, width: 2, range: range)
        }
        assertRuns(rowRuns(try ranged(1..<3), 40), [76...123])
        assertRuns(rowRuns(try ranged(2..<4), 40), [116...163])
        assertRuns(rowRuns(try ranged(0..<4), 40), [36...163])
        assertBlank(try ranged(0..<0))
        assertBlank(try ranged(1..<2))
    }

    func test29_rangeOfPressure() throws {
        let points = [p(10, 10, 2), p(20, 10, 6), p(30, 10, 10), p(40, 10)]
        let canvas = try render(200, 80, scale: 4, points, range: 1..<3)
        assertBounds(canvas, columns: 68...131, rows: 28...51)
    }

    func test30_seamConsistency() throws {
        let pressures = wave()
        let flat = pressures.map { p($0.x, $0.y) }
        for points in [flat, pressures] {
            var travelled = 0.0
            for i in 1...30 { travelled += hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y) }
            for dashes in [[], [6, 3], [0.5, 3]] as [[Double]] {
                let full = try render(240, 160, scale: 4, points, width: 2, dashes: dashes)
                let split = try canvas(240, 160, scale: 4)
                paint(split, points, width: 2, range: 0..<31, dashes: dashes)
                paint(split, points, width: 2, range: 30..<61, dashes: dashes, phase: travelled)
                let rect = CGRect(x: 0, y: 0, width: 240, height: 160)
                XCTAssertLessThan(PixelCompare.mismatchFraction(full, split, in: rect, channelThreshold: 12), 0.005)
                XCTAssertEqual(PixelCompare.mismatchFraction(full, split, in: rect, channelThreshold: 96), 0)
            }
        }
    }

    // MARK: - Highlighter

    private var markerLine: [StrokePoint] { [p(5, 10), p(35, 10)] }

    private func highlight(
        _ points: [StrokePoint], width: Double = 8, color: Rgba? = nil, fill: Int = -1,
        background: Rgba? = nil, size: (Int, Int) = (40, 20), dashes: [Double] = []
    ) throws -> BitmapContext {
        try render(
            size.0, size.1, scale: 1, points, width: width, tool: "highlighter", color: color ?? yellow,
            fill: fill, dashes: dashes, background: background
        )
    }

    func test31_highlighterOverBackdrops() throws {
        let cases: [(Rgba, (Int, Int, Int))] = [
            (paperWhite, (255, 255, 135)),
            (Rgba(r: 128, g: 128, b: 128), (128, 128, 68)),
            (ink, (0, 0, 0)),
            (red, (255, 0, 0)),
            (Rgba(r: 0, g: 0, b: 255), (0, 0, 135)),
        ]
        for (backdrop, wanted) in cases {
            assertColor(try highlight(markerLine, background: backdrop), 20, 10, wanted)
        }
        assertColor(try highlight(markerLine, color: ink), 20, 10, (135, 135, 135))
        let faint = Rgba(r: 255, g: 255, b: 0, a: 10)
        XCTAssertEqual(bytes(try highlight(markerLine, color: faint)), bytes(try highlight(markerLine)))
        assertColor(try highlight([p(20, 10), p(20, 10)]), 20, 10, (255, 255, 135))
    }

    func test32_highlighterFillValues() throws {
        let cases: [(Int, (Int, Int, Int))] = [
            (0, (255, 255, 255)), (64, (255, 255, 191)), (128, (255, 255, 127)), (255, (255, 255, 0)),
        ]
        for (fill, wanted) in cases {
            assertColor(try highlight(markerLine, fill: fill), 20, 10, wanted)
        }
    }

    func test33_highlighterIgnoresZ() throws {
        let canvas = try highlight([p(5, 10, 18), p(35, 10)], width: 4)
        for row in 9...11 { assertColor(canvas, 20, row, (255, 255, 135)) }
        assertColor(canvas, 20, 6, (255, 255, 255))
        assertColor(canvas, 20, 14, (255, 255, 255))
    }

    func test34_selfOverlapAndTwoStrokes() throws {
        let one = try highlight([p(10, 30), p(50, 30), p(50, 50), p(30, 50), p(30, 10)], size: (60, 60))
        for (x, y) in [(30, 30), (20, 30), (30, 18)] { assertColor(one, x, y, (255, 255, 135)) }
        let two = try canvas(60, 60, scale: 1)
        paint(two, [p(10, 30), p(50, 30)], width: 8, tool: "highlighter", color: yellow)
        paint(two, [p(30, 10), p(30, 50)], width: 8, tool: "highlighter", color: yellow)
        assertColor(two, 30, 30, (255, 255, 71))
    }

    private var square: [StrokePoint] { [p(10, 10), p(50, 10), p(50, 50), p(10, 50), p(10, 10)] }

    func test35_filledSquare() throws {
        for (fill, blue) in [(128, 127), (64, 191), (255, 0)] {
            let canvas = try highlight(square, fill: fill, size: (60, 60))
            for (x, y) in [(30, 30), (30, 10), (30, 8), (30, 12)] { assertColor(canvas, x, y, (255, 255, blue)) }
            assertColor(canvas, 30, 3, (255, 255, 255))
        }
        let unfilled = try highlight(square, size: (60, 60))
        assertColor(unfilled, 30, 30, (255, 255, 255))
        assertColor(unfilled, 30, 10, (255, 255, 135))
        let dashedFill = try highlight(square, width: 4, fill: 128, size: (60, 60), dashes: [6, 6])
        for (x, y) in [(30, 30), (13, 10), (19, 10), (13, 8)] { assertColor(dashedFill, x, y, (255, 255, 127)) }
        assertColor(dashedFill, 19, 8, (255, 255, 255))
    }

    func test36_overlayEquivalence() throws {
        let layer = try XCTUnwrap(BitmapContext(width: 40, height: 20))
        layer.setPageTransform(scaleX: 1, scaleY: 1)
        paint(layer, markerLine, width: 7.5, tool: "pen", color: yellow)
        let image = try XCTUnwrap(layer.makeImage())

        let composited = try canvas(40, 20, scale: 1)
        composited.context.saveGState()
        composited.context.concatenate(composited.context.ctm.inverted())
        composited.context.setBlendMode(.multiply)
        composited.context.setAlpha(CGFloat(StrokePainter.highlighterAlpha))
        composited.context.draw(image, in: CGRect(x: 0, y: 0, width: 40, height: 20))
        composited.context.restoreGState()

        let direct = try highlight(markerLine, width: 7.5)
        let rect = CGRect(x: 0, y: 0, width: 40, height: 20)
        XCTAssertEqual(PixelCompare.mismatchFraction(composited, direct, in: rect, channelThreshold: 2), 0)
    }

    func test37_pdfStaysVector() throws {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 60, height: 60)
        let consumer = try XCTUnwrap(CGDataConsumer(data: data as CFMutableData))
        let pdf = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &box, nil))
        pdf.beginPDFPage(nil)
        pdf.translateBy(x: 0, y: 60)
        pdf.scaleBy(x: 1, y: -1)
        pdf.setFillColor(CGColor(srgbRed: 128 / 255, green: 128 / 255, blue: 128 / 255, alpha: 1))
        pdf.fill(box)
        StrokePainter.draw(in: pdf, tool: "highlighter", color: yellow, width: 8, points: square, fill: 128)
        StrokePainter.draw(in: pdf, tool: "highlighter", color: yellow, width: 4, points: [p(2, 55), p(58, 55)])
        pdf.endPDFPage()
        pdf.closePDF()

        let provider = try XCTUnwrap(CGDataProvider(data: data as CFData))
        let document = try XCTUnwrap(CGPDFDocument(provider))
        let page = try XCTUnwrap(document.page(at: 1))
        let raster = try XCTUnwrap(BitmapContext(width: 60, height: 60))
        raster.context.concatenate(raster.context.ctm.inverted())
        raster.context.drawPDFPage(page)
        for (x, y) in [(30, 30), (30, 10), (30, 12)] { assertColor(raster, x, y, (128, 127, 64)) }
        assertColor(raster, 30, 55, (128, 128, 68))
        assertColor(raster, 30, 2, (128, 128, 128))

        XCTAssertFalse(containsImage(data as Data))
        // Positive control: the same search does find an image when there is one.
        let withImage = NSMutableData()
        let imageConsumer = try XCTUnwrap(CGDataConsumer(data: withImage as CFMutableData))
        let imagePdf = try XCTUnwrap(CGContext(consumer: imageConsumer, mediaBox: &box, nil))
        imagePdf.beginPDFPage(nil)
        imagePdf.draw(try XCTUnwrap(raster.makeImage()), in: box)
        imagePdf.endPDFPage()
        imagePdf.closePDF()
        XCTAssertTrue(containsImage(withImage as Data))
    }

    private func containsImage(_ pdf: Data) -> Bool {
        // Object dictionaries are written uncompressed, so image objects show up as plain text.
        String(decoding: pdf, as: UTF8.self).range(of: "/Subtype\\s*/Image", options: .regularExpression) != nil
    }

    // MARK: - Pen colour and fill

    private func filled(
        _ points: [StrokePoint], fill: Int, width: Double = 4
    ) throws -> BitmapContext {
        try render(60, 60, scale: 1, points, width: width, color: red, fill: fill)
    }

    func test38_penFillValues() throws {
        let cases: [(Int, (Int, Int, Int))] = [
            (0, (255, 255, 255)), (64, (255, 191, 191)), (128, (255, 127, 127)),
            (255, (255, 0, 0)), (-5, (255, 255, 255)), (300, (255, 0, 0)),
        ]
        for (fill, wanted) in cases {
            let canvas = try filled(square, fill: fill)
            assertColor(canvas, 30, 30, wanted)
            for row in [8, 10, 11] { assertColor(canvas, 30, row, (255, 0, 0)) }
        }
        let pressure = try filled(square.map { p($0.x, $0.y, 4) }, fill: 64)
        assertColor(pressure, 30, 30, (255, 191, 191))
        assertColor(pressure, 30, 13, (255, 191, 191))
        assertColor(pressure, 30, 10, (255, 0, 0))
    }

    func test39_implicitCloseAndStar() throws {
        let open = try filled([p(10, 10), p(50, 10), p(50, 50)], fill: 255, width: 2)
        assertColor(open, 40, 20, (255, 0, 0))
        assertColor(open, 20, 40, (255, 255, 255))
        let star = [0, 2, 4, 1, 3, 0].map { index -> StrokePoint in
            let angle = -Double.pi / 2 + Double(index) * 2 * Double.pi / 5
            return p(30 + 25 * cos(angle), 30 + 25 * sin(angle))
        }
        assertColor(try filled(star, fill: 255, width: 2), 30, 30, (255, 0, 0))
    }

    func test40_colourAlphaAndOtherTools() throws {
        let teal = try render(60, 60, scale: 1, [p(10, 30), p(50, 30)], width: 8, color: Rgba(r: 12, g: 200, b: 99, a: 10))
        assertColor(teal, 30, 30, (12, 200, 99))
        let eraser = try render(60, 60, scale: 1, [p(10, 30), p(50, 30)], width: 8, tool: "eraser", color: red)
        assertColor(eraser, 30, 30, (255, 0, 0))
    }

    // MARK: - Context behaviour and robustness

    func test41_ambientStateIsIgnoredAndKept() throws {
        for cap in [CapStyle.round, .butt] {
            let clean = try canvas(240, 80, scale: 4)
            paint(clean, line, width: 2, cap: cap)
            clean.context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
            clean.context.fill(CGRect(x: 0, y: 0, width: 3, height: 3))

            let dirty = try canvas(240, 80, scale: 4)
            dirty.context.setLineDash(phase: 0, lengths: [1, 1])
            dirty.context.setLineWidth(20)
            dirty.context.setLineCap(.butt)
            dirty.context.setLineJoin(.bevel)
            dirty.context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
            dirty.context.move(to: CGPoint(x: 0, y: 0))
            dirty.context.addLine(to: CGPoint(x: 40, y: 18))
            dirty.context.addLine(to: CGPoint(x: 0, y: 18))
            paint(dirty, line, width: 2, cap: cap)
            dirty.context.fill(CGRect(x: 0, y: 0, width: 3, height: 3))
            XCTAssertEqual(bytes(dirty), bytes(clean))
            assertColor(dirty, 5, 5, (255, 0, 0))
        }
    }

    func test42_deviceGray() throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 40,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        context.translateBy(x: 0, y: 20)
        context.scaleBy(x: 1, y: -1)
        StrokePainter.draw(in: context, tool: "pen", color: ink, width: 4, points: [p(5, 5), p(35, 5)])
        let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        XCTAssertEqual(data[5 * 40 + 20], 0)
        XCTAssertEqual(data[15 * 40 + 20], 255)
    }

    func test43_nonFiniteCoordinates() throws {
        for bad in [Double.nan, .infinity] {
            for z in [-1.0, 4] {
                let points = [p(5, 10, z), p(15, 10, z), p(bad, 10, z), p(30, 10, z), p(40, 10)]
                let canvas = try render(200, 80, scale: 4, points, width: 4)
                assertInk(canvas, 40, 40)
                assertInk(canvas, 140, 40)
            }
            let points = [p(5, 10, 4), p(15, 10, 4), p(bad, 10, 4), p(30, 10, 4), p(40, 10)]
            let started = Date()
            _ = try render(200, 80, scale: 4, points, width: 4, dashes: [6, 3])
            XCTAssertLessThan(Date().timeIntervalSince(started), 5)
        }
    }

    func test44_extremeWidths() throws {
        let points = [p(2, 10), p(18, 10)]
        for width in [0.0, -3, .nan, .infinity] {
            assertBlank(try render(80, 80, scale: 4, points, width: width))
        }
        let huge = try render(80, 80, scale: 4, points, width: 1e6)
        XCTAssertEqual(area(huge), 6400, accuracy: 1)
    }

    func test45_speed() throws {
        // Twenty thousand points of wavy lines down an A4 page, about 1 pt apart.
        let points = (0..<20_000).map { i -> StrokePoint in
            let row = i / 500
            let column = Double(i % 500)
            let x = 40 + (row % 2 == 0 ? column : 499 - column)
            let y = 30 + Double(row) * 19 + 5 * sin(column / 4)
            return p(x, y, i == 19_999 ? -1 : 1.5 + sin(Double(i) / 20))
        }
        let page = try canvas(1200, 1700, scale: 2)
        for (name, dashes, fill) in [("solid", [], -1), ("dashed", [6, 3], -1), ("filled", [], 128)] as [(String, [Double], Int)] {
            var started = Date()
            paint(page, points, fill: fill, dashes: dashes)
            page.context.flush()
            let whole = Date().timeIntervalSince(started)
            XCTAssertLessThan(whole, 0.08, "whole stroke \(name)")

            started = Date()
            for i in 0..<1000 {
                let first = (i * 19) % 19_000
                paint(page, points, range: first..<(first + 10), fill: fill, dashes: dashes)
            }
            page.context.flush()
            let ranges = Date().timeIntervalSince(started)
            XCTAssertLessThan(ranges, 0.2, "1000 ranges \(name)")
            print("test45 \(name): whole \(whole) s, 1000 ranges \(ranges) s")
        }
    }

    /// Verification round 1: a short wide pen stroke with many dashes, dots among them.
    func testExtraWideDashedSpeed() throws {
        var random = SeededRandom(seed: 5)
        let points = (0..<178).map { i -> StrokePoint in
            p(random.next(in: 40...560), random.next(in: 40...800), i == 177 ? -1 : 19.6)
        }
        let page = try canvas(1200, 1700, scale: 2)
        let started = Date()
        paint(page, points, width: 19.6, dashes: [0, 7.07, 0])
        page.context.flush()
        let taken = Date().timeIntervalSince(started)
        XCTAssertLessThan(taken, 0.15)
        print("wide dashed: \(taken) s")
    }

    // MARK: - Further edge cases (spec section 5)

    func testExtraHugeAndInfiniteValuesReturn() throws {
        let started = Date()
        let far = [p(2, 10, 4), p(1e12, 10, 4), p(18, 1e300, 4), p(18, 10)]
        for points in [far, far.map { p($0.x, $0.y) }] {
            _ = try render(80, 80, scale: 4, points, width: 2, fill: 100, dashes: [6, 3])
        }
        _ = try render(80, 80, scale: 4, [p(2, 10, .infinity), p(18, 10, 1e12), p(30, 10)], width: 1e12)
        _ = try render(80, 80, scale: 4, [p(2, 10), p(18, 10)], width: 2, dashes: [2e-6])
        _ = try render(80, 80, scale: 4, [p(2, 10, 2), p(5e8, 10)], width: 2, dashes: [0.5, 3])
        // Enormous widths at many joints, and an enormous zoom: chord counts must stay bounded.
        for z in [1e6, 1e12] {
            let zigzag = (0..<200).map { p(Double($0), Double($0 % 2) * 5, z - Double($0 % 3)) }
            _ = try render(80, 80, scale: 4, zigzag)
        }
        _ = try render(80, 80, scale: 1e9, [p(0, 0, 1e8), p(1, 0, 1e8), p(1, 1, 2e8), p(2, 1)])
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
    }

    func testExtraLongStrokeMatchesUnion() throws {
        // More than 2000 points, which is where small round ends may be drawn as chords.
        let points = (0...2400).map { i -> StrokePoint in
            let t = Double(i) / 40
            return p(5 + 0.8 * t, 20 + 10 * sin(t / 7), i == 2400 ? -1 : 2 + 1.5 * sin(t / 5))
        }
        for dashes in [[], [6, 3]] as [[Double]] {
            let canvas = try render(240, 160, scale: 4, points, dashes: dashes)
            let reference = supersample(
                referenceCapsules(points, dashes: dashes, phase: 0, largerAtBoundary: false),
                width: 240, height: 160, scale: 4
            )
            var worst = 0.0
            for y in 0..<160 {
                for x in 0..<240 { worst = max(worst, abs(coverage(canvas, x, y) - reference[y * 240 + x])) }
            }
            XCTAssertLessThanOrEqual(worst, 0.25, "\(dashes)")
            let total = reference.reduce(0, +)
            XCTAssertEqual(area(canvas), total, accuracy: total * 0.015, "\(dashes)")
        }
    }

    // MARK: - PDF contexts

    /// Paints into a PDF page, rasterises the PDF at `scale` and returns ink coverage per pixel.
    private func pdfCoverage(
        _ points: [StrokePoint], dashes: [Double], width: Int, height: Int, origin: CGPoint, scale: Int
    ) throws -> BitmapContext {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: width, height: height)
        let consumer = try XCTUnwrap(CGDataConsumer(data: data as CFMutableData))
        let pdf = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &box, nil))
        pdf.beginPDFPage(nil)
        pdf.translateBy(x: 0, y: CGFloat(height))
        pdf.scaleBy(x: 1, y: -1)
        pdf.translateBy(x: -origin.x, y: -origin.y)
        StrokePainter.draw(in: pdf, tool: "pen", color: ink, width: 2, points: points, dashes: dashes)
        pdf.endPDFPage()
        pdf.closePDF()

        let document = try XCTUnwrap(CGPDFDocument(try XCTUnwrap(CGDataProvider(data: data as CFData))))
        let page = try XCTUnwrap(document.page(at: 1))
        let raster = try XCTUnwrap(BitmapContext(width: width * scale, height: height * scale))
        raster.fill(paperWhite)
        raster.context.concatenate(raster.context.ctm.inverted())
        raster.context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        raster.context.drawPDFPage(page)
        return raster
    }

    /// PDF raster against the exact union: total area, and ink lying clearly outside the shape.
    private func assertPdfMatchesUnion(
        _ points: [StrokePoint], dashes: [Double], _ name: String,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let scale = 32
        let widest = points.map(\.z).max()!
        let minX = floor(points.map(\.x).min()! - widest), minY = floor(points.map(\.y).min()! - widest)
        let width = Int(ceil(points.map(\.x).max()! + widest - minX))
        let height = Int(ceil(points.map(\.y).max()! + widest - minY))
        let raster = try pdfCoverage(
            points, dashes: dashes, width: width, height: height, origin: CGPoint(x: minX, y: minY), scale: scale
        )
        let shifted = points.map { p($0.x - minX, $0.y - minY, $0.z) }
        let columns = width * scale, rows = height * scale
        let small = supersample(
            referenceCapsules(shifted, dashes: dashes, phase: 0, largerAtBoundary: false),
            width: columns, height: rows, scale: Double(scale), samples: 4
        )
        let large = supersample(
            referenceCapsules(shifted, dashes: dashes, phase: 0, largerAtBoundary: true),
            width: columns, height: rows, scale: Double(scale), samples: 4
        )
        // Capsules grown by 0.01 pt bound where ink may be at all.
        let grown = supersample(
            referenceCapsules(shifted, dashes: dashes, phase: 0, largerAtBoundary: true).map {
                var c = $0
                c.radius += 0.01
                return c
            },
            width: columns, height: rows, scale: Double(scale), samples: 4
        )
        var actual = 0.0
        var outside = 0
        var missing = 0
        for y in 0..<rows {
            for x in 0..<columns {
                let c = coverage(raster, x, y)
                actual += c
                if grown[y * columns + x] == 0 && c > 0.5 { outside += 1 }
                if small[y * columns + x] == 1 && c < 0.5 { missing += 1 }
            }
        }
        XCTAssertEqual(outside, 0, "ink outside, \(name)", file: file, line: line)
        XCTAssertEqual(missing, 0, "ink missing, \(name)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(actual, small.reduce(0, +) * 0.99, "area, \(name)", file: file, line: line)
        XCTAssertLessThanOrEqual(actual, large.reduce(0, +) * 1.01, "area, \(name)", file: file, line: line)
    }

    private var reported: [StrokePoint] {
        [
            p(23.331156, 32.728621, 1.537094), p(23.108101, 32.551285, 1.641155),
            p(23.094318, 32.534893, 1.554598), p(23.083302, 32.466875, 1.44185),
        ]
    }

    func testExtraPdfReportedStroke() throws {
        var closed = reported
        closed[3].z = -1
        try assertPdfMatchesUnion(closed, dashes: [], "reported")
        try assertPdfMatchesUnion(reported + [p(23.2, 32.2)], dashes: [], "reported, one more segment")
    }

    func testExtraPdfDensePressureStrokes() throws {
        for seed in 1...4 as ClosedRange<UInt64> {
            let points = randomStroke(seed: seed, count: 60, step: 0.02...0.4, turn: 0.6, widthStep: 0.15)
            for dashes in [[], [0.5, 3], [6, 3, 0.5, 3]] as [[Double]] {
                try assertPdfMatchesUnion(points, dashes: dashes, "seed \(seed) \(dashes)")
            }
        }
    }

    // MARK: - Random strokes against the reference

    /// A wandering pressure stroke starting near (20, 20).
    private func randomStroke(
        seed: UInt64, count: Int, step: ClosedRange<Double>, turn: Double, widthStep: Double
    ) -> [StrokePoint] {
        var random = SeededRandom(seed: seed)
        var x = 20.0, y = 20.0, heading = 0.0, width = 2.0
        return (0..<count).map { i in
            let point = p(x, y, i == count - 1 ? -1 : width)
            heading += random.next(in: -turn...turn)
            if random.next(in: 0...1) < 0.05 { heading += 2.8 }
            let length = random.next(in: step)
            x += length * cos(heading)
            y += length * sin(heading)
            width = min(5, max(0.4, width + random.next(in: -widthStep...widthStep)))
            return point
        }
    }

    func testExtraRandomStrokesMatchUnion() throws {
        // Step length, turn per point (radians) and width change per point.
        let styles: [(ClosedRange<Double>, Double, Double)] = [
            (0.5...3, 0.4, 0.1), (0.5...3, 3.1, 1.5), (0.05...0.5, 0.3, 0.02), (0.05...0.5, 1.5, 0.4),
            (0...6, 2.0, 4), (1...4, 0.8, 0.004),
        ]
        for (style, (step, turn, widthStep)) in styles.enumerated() {
            for seed in 1...6 as ClosedRange<UInt64> {
                let raw = randomStroke(seed: seed &* 31 &+ UInt64(style), count: 40, step: step, turn: turn, widthStep: widthStep)
                // Centre it on a 60 x 40 pt page.
                let midX = (raw.map(\.x).min()! + raw.map(\.x).max()!) / 2
                let midY = (raw.map(\.y).min()! + raw.map(\.y).max()!) / 2
                let points = raw.map { p($0.x - midX + 30, $0.y - midY + 20, $0.z) }
                for dashes in [[], [3, 2], [0, 4]] as [[Double]] {
                    let canvas = try render(240, 160, scale: 4, points, dashes: dashes)
                    let small = supersample(
                        referenceCapsules(points, dashes: dashes, phase: 0, largerAtBoundary: false),
                        width: 240, height: 160, scale: 4
                    )
                    let large = supersample(
                        referenceCapsules(points, dashes: dashes, phase: 0, largerAtBoundary: true),
                        width: 240, height: 160, scale: 4
                    )
                    var over = 0.0, under = 0.0
                    for y in 0..<160 {
                        for x in 0..<240 {
                            let c = coverage(canvas, x, y)
                            over = max(over, c - large[y * 240 + x])
                            under = max(under, small[y * 240 + x] - c)
                        }
                    }
                    let name = "style \(style) seed \(seed) \(dashes)"
                    XCTAssertLessThanOrEqual(over, 0.25, "over, " + name)
                    XCTAssertLessThanOrEqual(under, 0.25, "under, " + name)
                    XCTAssertGreaterThanOrEqual(area(canvas), small.reduce(0, +) * 0.99, name)
                    XCTAssertLessThanOrEqual(area(canvas), large.reduce(0, +) * 1.01, name)
                }
            }
        }
    }

    func testExtraFillSurvivesInvalidWidth() throws {
        for width in [0.0, .nan] {
            let canvas = try filled(square, fill: 255, width: width)
            assertColor(canvas, 30, 30, (255, 0, 0))
            assertColor(canvas, 30, 8, (255, 255, 255))
        }
    }

    // MARK: - Drawing helpers

    private func p(_ x: Double, _ y: Double, _ z: Double = -1) -> StrokePoint {
        StrokePoint(x: x, y: y, z: z)
    }

    private func wave() -> [StrokePoint] {
        (0...60).map { i in
            let t = Double(i)
            return p(5 + 0.8 * t, 20 + 10 * sin(t / 7), i == 60 ? -1 : 2 + 1.5 * sin(t / 5))
        }
    }

    private func canvas(_ width: Int, _ height: Int, scale: Double, background: Rgba? = nil) throws -> BitmapContext {
        let bitmap = try XCTUnwrap(BitmapContext(width: width, height: height))
        bitmap.fill(background ?? paperWhite)
        bitmap.setPageTransform(scaleX: scale, scaleY: scale)
        return bitmap
    }

    private func paint(
        _ bitmap: BitmapContext, _ points: [StrokePoint], width: Double = 2, tool: String = "pen",
        color: Rgba? = nil, range: Range<Int>? = nil, fill: Int = -1, cap: CapStyle = .round,
        dashes: [Double] = [], phase: Double = 0
    ) {
        StrokePainter.draw(
            in: bitmap.context, tool: tool, color: color ?? ink, width: width, points: points,
            range: range, fill: fill, cap: cap, dashes: dashes, dashPhase: phase
        )
    }

    private func render(
        _ width: Int, _ height: Int, scale: Double, _ points: [StrokePoint], width strokeWidth: Double = 2,
        tool: String = "pen", color: Rgba? = nil, range: Range<Int>? = nil, fill: Int = -1,
        cap: CapStyle = .round, dashes: [Double] = [], phase: Double = 0, background: Rgba? = nil
    ) throws -> BitmapContext {
        let bitmap = try canvas(width, height, scale: scale, background: background)
        paint(
            bitmap, points, width: strokeWidth, tool: tool, color: color, range: range, fill: fill,
            cap: cap, dashes: dashes, phase: phase
        )
        return bitmap
    }

    // MARK: - Measuring helpers

    private func bytes(_ bitmap: BitmapContext) -> Data {
        Data(bytes: bitmap.context.data!, count: bitmap.context.bytesPerRow * bitmap.height)
    }

    private func coverage(_ bitmap: BitmapContext, _ x: Int, _ y: Int) -> Double {
        Double(255 - Int(bitmap.pixel(x: x, y: y).r)) / 255
    }

    private func columnCoverage(_ bitmap: BitmapContext, _ x: Int) -> Double {
        (0..<bitmap.height).reduce(0) { $0 + coverage(bitmap, x, $1) }
    }

    private func area(_ bitmap: BitmapContext) -> Double {
        (0..<bitmap.width).reduce(0) { $0 + columnCoverage(bitmap, $1) }
    }

    private func runs(_ count: Int, _ inked: (Int) -> Bool) -> [ClosedRange<Int>] {
        var found: [ClosedRange<Int>] = []
        var start: Int?
        for i in 0...count {
            if i < count && inked(i) {
                if start == nil { start = i }
            } else if let first = start {
                found.append(first...(i - 1))
                start = nil
            }
        }
        return found
    }

    private func rowRuns(_ bitmap: BitmapContext, _ y: Int) -> [ClosedRange<Int>] {
        runs(bitmap.width) { bitmap.pixel(x: $0, y: y).r < 128 }
    }

    private func columnRuns(_ bitmap: BitmapContext, _ x: Int) -> [ClosedRange<Int>] {
        runs(bitmap.height) { bitmap.pixel(x: x, y: $0).r < 128 }
    }

    private func assertRuns(
        _ actual: [ClosedRange<Int>], _ wanted: [ClosedRange<Int>], _ message: String = "",
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let close = actual.count == wanted.count && zip(actual, wanted).allSatisfy {
            abs($0.lowerBound - $1.lowerBound) <= 1 && abs($0.upperBound - $1.upperBound) <= 1
        }
        XCTAssertTrue(close, "runs \(actual) != \(wanted) \(message)", file: file, line: line)
    }

    private func assertBounds(
        _ bitmap: BitmapContext, columns: ClosedRange<Int>, rows: ClosedRange<Int>?,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        var minX = Int.max, maxX = -1, minY = Int.max, maxY = -1
        for y in 0..<bitmap.height {
            for x in 0..<bitmap.width where bitmap.pixel(x: x, y: y).r < 128 {
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return XCTFail("no ink", file: file, line: line) }
        assertRuns([minX...maxX], [columns], "columns", file: file, line: line)
        if let rows { assertRuns([minY...maxY], [rows], "rows", file: file, line: line) }
    }

    private func assertArea(
        _ bitmap: BitmapContext, _ wanted: Double, _ tolerance: Double,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(area(bitmap), wanted, accuracy: wanted * tolerance, "area", file: file, line: line)
    }

    private func assertColor(
        _ bitmap: BitmapContext, _ x: Int, _ y: Int, _ wanted: (Int, Int, Int), tolerance: Int = 3,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let got = bitmap.pixel(x: x, y: y)
        let close = abs(Int(got.r) - wanted.0) <= tolerance
            && abs(Int(got.g) - wanted.1) <= tolerance
            && abs(Int(got.b) - wanted.2) <= tolerance
        XCTAssertTrue(close, "(\(x),\(y)) is (\(got.r),\(got.g),\(got.b)), wanted \(wanted)", file: file, line: line)
    }

    private func assertInk(
        _ bitmap: BitmapContext, _ x: Int, _ y: Int, file: StaticString = #filePath, line: UInt = #line
    ) {
        assertColor(bitmap, x, y, (0, 0, 0), tolerance: 8, file: file, line: line)
    }

    private func assertPaper(
        _ bitmap: BitmapContext, _ x: Int, _ y: Int, file: StaticString = #filePath, line: UInt = #line
    ) {
        assertColor(bitmap, x, y, (255, 255, 255), tolerance: 2, file: file, line: line)
    }

    private func assertGrey(
        _ bitmap: BitmapContext, _ x: Int, _ y: Int, _ value: Int, _ tolerance: Int,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        assertColor(bitmap, x, y, (value, value, value), tolerance: tolerance, file: file, line: line)
    }

    private func assertBlank(_ bitmap: BitmapContext, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(bytes(bitmap).allSatisfy { $0 == 255 }, "not all white", file: file, line: line)
    }

    // MARK: - Independent reference rasteriser

    private struct Capsule {
        var ax, ay, bx, by, radius: Double
    }

    /// Repeatable pseudo-random numbers (a 64-bit linear congruential generator).
    private struct SeededRandom {
        var seed: UInt64

        mutating func next(in range: ClosedRange<Double>) -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let unit = Double(seed >> 11) / Double(UInt64(1) << 53)
            return range.lowerBound + unit * (range.upperBound - range.lowerBound)
        }
    }

    /// The capsules of spec 3.2 / 3.4, built from "on" intervals laid out along the whole arc length.
    private func referenceCapsules(
        _ points: [StrokePoint], dashes: [Double], phase: Double, largerAtBoundary: Bool
    ) -> [Capsule] {
        var starts = [0.0]
        for i in 1..<points.count {
            starts.append(starts[i - 1] + hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y))
        }
        var on: [(Double, Double)] = []
        if dashes.isEmpty {
            on = [(0, starts.last!)]
        } else {
            let list = dashes.count % 2 == 0 ? dashes : dashes + dashes
            var at = -phase.truncatingRemainder(dividingBy: list.reduce(0, +))
            while at <= starts.last! {
                for (i, length) in list.enumerated() {
                    if i % 2 == 0 { on.append((at, at + length)) }
                    at += length
                }
            }
        }

        let epsilon = 1e-7
        var capsules: [Capsule] = []
        func add(_ segment: Int, _ from: Double, _ to: Double) {
            let a = points[segment], b = points[segment + 1]
            let length = starts[segment + 1] - starts[segment]
            let t0 = length > 0 ? (from - starts[segment]) / length : 0
            let t1 = length > 0 ? (to - starts[segment]) / length : 0
            capsules.append(Capsule(
                ax: a.x + (b.x - a.x) * t0, ay: a.y + (b.y - a.y) * t0,
                bx: a.x + (b.x - a.x) * t1, by: a.y + (b.y - a.y) * t1,
                radius: a.z / 2
            ))
        }
        for (begin, end) in on {
            // Segments the interval overlaps by a positive length, and those it only touches.
            var proper: [Int] = []
            var touching: [Int] = []
            for i in 0..<(points.count - 1) where points[i].z > 0 {
                let low = max(begin, starts[i]), high = min(end, starts[i + 1])
                if high - low > epsilon {
                    proper.append(i)
                } else if high - low > -epsilon {
                    touching.append(i)
                }
            }
            for i in proper { add(i, max(begin, starts[i]), min(end, starts[i + 1])) }
            if end - begin <= epsilon {
                // A dot. On a stroke point there are two candidate radii.
                let sorted = touching.sorted { points[$0].z < points[$1].z }
                if let i = largerAtBoundary ? sorted.last : sorted.first {
                    let at = min(max(begin, starts[i]), starts[i + 1])
                    add(i, at, at)
                }
            } else if largerAtBoundary {
                for i in touching {
                    let at = min(max(begin, starts[i]), starts[i + 1])
                    add(i, at, at)
                }
            }
        }
        return capsules
    }

    /// Coverage per pixel from 8×8 point samples, each tested by its distance to the segments.
    private func supersample(
        _ capsules: [Capsule], width: Int, height: Int, scale: Double, samples n: Int = 8
    ) -> [Double] {
        let columns = width * n
        let rows = height * n
        var hit = [Bool](repeating: false, count: columns * rows)
        let step = 1 / (Double(n) * scale)
        for c in capsules {
            let x0 = max(0, Int((min(c.ax, c.bx) - c.radius) / step) - 1)
            let x1 = min(columns - 1, Int((max(c.ax, c.bx) + c.radius) / step) + 1)
            let y0 = max(0, Int((min(c.ay, c.by) - c.radius) / step) - 1)
            let y1 = min(rows - 1, Int((max(c.ay, c.by) + c.radius) / step) + 1)
            guard x0 <= x1, y0 <= y1 else { continue }
            let dx = c.bx - c.ax, dy = c.by - c.ay
            let squared = dx * dx + dy * dy
            for row in y0...y1 {
                let py = (Double(row) + 0.5) * step
                for column in x0...x1 where !hit[row * columns + column] {
                    let px = (Double(column) + 0.5) * step
                    let t = squared > 0 ? min(1, max(0, ((px - c.ax) * dx + (py - c.ay) * dy) / squared)) : 0
                    let ex = px - c.ax - t * dx, ey = py - c.ay - t * dy
                    if ex * ex + ey * ey <= c.radius * c.radius { hit[row * columns + column] = true }
                }
            }
        }
        var result = [Double](repeating: 0, count: width * height)
        for row in 0..<rows {
            for column in 0..<columns where hit[row * columns + column] {
                result[(row / n) * width + column / n] += 1 / Double(n * n)
            }
        }
        return result
    }
}
