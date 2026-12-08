// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec eraser.md (see CLEANROOM.md).

import Foundation
import XCTest
@testable import XoppCore

/// The acceptance tests of the behaviour spec eraser.md, section 6, numbered as there.
/// `test9x_...` after them are extra checks.
final class EraserSpecTests: XCTestCase {
    // MARK: Helpers

    private typealias XY = (Double, Double)
    private typealias XYZ = (Double, Double, Double)

    private func stroke(_ points: [XY], width: Double = 2, cap: CapStyle = .round) -> Stroke {
        Stroke(
            tool: "pen",
            color: black,
            width: width,
            points: points.map { StrokePoint(x: $0.0, y: $0.1, z: -1) },
            cap: cap
        )
    }

    private func pressured(_ points: [XYZ], width: Double = 2) -> Stroke {
        Stroke(
            tool: "pen",
            color: black,
            width: width,
            points: points.map { StrokePoint(x: $0.0, y: $0.1, z: $0.2) }
        )
    }

    private func line(width: Double = 2, cap: CapStyle = .round) -> Stroke {
        stroke([(0, 0), (100, 0)], width: width, cap: cap)
    }

    /// Standard erase with the default eraser unless told otherwise.
    private func split(_ stroke: Stroke, _ x: Double = 50, _ y: Double = 0, _ half: Double = 5) -> [Stroke]? {
        splitStroke(stroke, x, y, half)
    }

    private func hits(_ stroke: Stroke, _ x: Double = 50, _ y: Double = 0, _ half: Double = 5) -> Bool {
        strokeHitsEraser(stroke, x, y, half)
    }

    /// Point walks added by `body`.
    private func walks(_ body: () -> Void) -> Int {
        erasePointWalks = 0
        body()
        return erasePointWalks
    }

    /// Same pieces, in order, with every point within 0.01 pt. Widths are not looked at.
    private func expect(
        _ result: [Stroke]?,
        _ expected: [[XY]],
        _ message: String = "",
        dropRepeats: Bool = false,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let result else {
            XCTFail("untouched \(message)", file: file, line: line)
            return
        }
        let actual = result.map { piece -> [StrokePoint] in
            if !dropRepeats { return piece.points }
            var out: [StrokePoint] = []
            for point in piece.points {
                if let last = out.last, abs(last.x - point.x) < 0.01, abs(last.y - point.y) < 0.01 {
                    // Keep the later width: the last point of a piece has -1.
                    out[out.count - 1] = point
                } else {
                    out.append(point)
                }
            }
            return out
        }
        let described = actual.map { $0.map { "(\($0.x),\($0.y))" }.joined() }.joined(separator: " ‖ ")
        guard actual.count == expected.count, zip(actual, expected).allSatisfy({ $0.count == $1.count }) else {
            XCTFail("got \(described) \(message)", file: file, line: line)
            return
        }
        for (piece, wanted) in zip(actual, expected) {
            for (point, want) in zip(piece, wanted) {
                XCTAssertEqual(point.x, want.0, accuracy: 0.01, "\(described) \(message)", file: file, line: line)
                XCTAssertEqual(point.y, want.1, accuracy: 0.01, "\(described) \(message)", file: file, line: line)
            }
        }
    }

    /// As `expect`, with exact widths too.
    private func expectWithWidths(
        _ result: [Stroke]?,
        _ expected: [[XYZ]],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        expect(result, expected.map { $0.map { ($0.0, $0.1) } }, file: file, line: line)
        XCTAssertEqual(
            result?.map { $0.points.map(\.z) },
            expected.map { $0.map(\.2) },
            file: file,
            line: line
        )
    }

    private func expectUntouched(
        _ result: [Stroke]?,
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertNil(result.map { $0.map { $0.points } }, message, file: file, line: line)
    }

    private func expectRemoved(
        _ result: [Stroke]?,
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(result?.count, 0, message, file: file, line: line)
    }

    /// The straight default line cut at `left` and `right`.
    private func expectGap(
        _ result: [Stroke]?,
        _ left: Double,
        _ right: Double,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        expect(result, [[(0, 0), (left, 0)], [(right, 0), (100, 0)]], file: file, line: line)
    }

    // MARK: Box and counter

    func test01_pointBox() {
        let wide = pressured([(3, -2, 9), (-1, 7, -1), (5, 0, -1)], width: 50)
        XCTAssertEqual(strokePointBounds(wide), PointBounds(minX: -1, minY: -2, maxX: 5, maxY: 7))
        XCTAssertNil(strokePointBounds(stroke([])))
    }

    func test02_farEraserIsNotCounted() {
        XCTAssertEqual(walks { expectUntouched(split(line(), 50, 40)) }, 0)
        XCTAssertEqual(walks { XCTAssertFalse(hits(line(), 50, 40)) }, 0)
    }

    func test03_boxCheckOfStandardErase() {
        XCTAssertEqual(walks { expectUntouched(split(stroke([(56, -10), (56, 10)]))) }, 0)
        XCTAssertEqual(walks { expectUntouched(split(stroke([(55.8, -10), (55.8, 10)]))) }, 1)
    }

    func test04_boxCheckOfWholeTest() {
        XCTAssertEqual(walks { XCTAssertFalse(hits(line(), 50, 12.7)) }, 1)
        XCTAssertEqual(walks { XCTAssertFalse(hits(line(), 50, 12.71)) }, 0)
    }

    func test05_manyRejectedStrokesAreNeverWalked() {
        let strokes = (0..<5000).map { index -> Stroke in
            let x = Double(index % 100) * 6
            let y = Double(index / 100) * 6
            return stroke([(x, y), (x + 5, y + 5)])
        }
        let count = walks {
            for item in strokes {
                expectUntouched(split(item, 20000, 20000))
                XCTAssertFalse(hits(item, 20000, 20000))
            }
        }
        XCTAssertEqual(count, 0)
        XCTAssertEqual(walks { _ = split(line()) }, 1)
        XCTAssertEqual(walks { _ = hits(line()) }, 1)
    }

    // MARK: Whole-stroke test

    func test06_wholeAcrossTheLine() {
        XCTAssertTrue(hits(line(), 50, 0))
        XCTAssertTrue(hits(line(), 50, 5))
        XCTAssertFalse(hits(line(), 50, 5.01))
        XCTAssertFalse(hits(line(), 50, 30))
        XCTAssertFalse(hits(line(width: 2), 50, 6))
    }

    func test07_wholePastTheEnds() {
        XCTAssertTrue(hits(line(), 107, 0))
        XCTAssertFalse(hits(line(), 107.2, 0))
        XCTAssertTrue(hits(line(), -7.1, 0))
        XCTAssertFalse(hits(line(), -7.2, 0))
        XCTAssertTrue(hits(line(), 105.3, 5))
    }

    func test08_wholeJustPastAnEnd() {
        XCTAssertTrue(hits(stroke([(100, 100), (200, 100)]), 203, 101))
    }

    func test09_wholeSlantedSegments() {
        XCTAssertTrue(hits(stroke([(40, 16), (70, -14)])))
        XCTAssertFalse(hits(stroke([(40, 17.5), (70, -12.5)])))
        XCTAssertFalse(hits(stroke([(42, 0), (50, 8)])))
    }

    func test10_wholeShortSegments() {
        XCTAssertTrue(hits(stroke([(40, 0), (45, 0)]), 51, 0))
        XCTAssertFalse(hits(stroke([(40.1, 0), (45, 0)]), 51, 0))
    }

    func test11_wholePointsLaterSegmentsAndNoClosing() {
        XCTAssertTrue(hits(stroke([(53, 3)])))
        XCTAssertFalse(hits(stroke([(56, 0)])))
        XCTAssertTrue(hits(stroke([(0, 50), (0, 0), (100, 0)]), 50, 2))
        XCTAssertFalse(hits(stroke([(0, 0), (100, 0), (100, 80), (0, 80)]), 0, 40))
    }

    func test12_wholeWithZeroSize() {
        XCTAssertTrue(hits(line(), 50, 0, 0))
        XCTAssertFalse(hits(line(), 50, 0.001, 0))
        XCTAssertTrue(hits(line(), 100.09, 0, 0))
        XCTAssertFalse(hits(line(), 100.11, 0, 0))
    }

    // MARK: Standard erase: basic cuts and padding

    func test13_straightCut() {
        expectWithWidths(
            split(line()),
            [[(0, 0, -1), (44.2, 0, -1)], [(55.8, 0, -1), (100, 0, -1)]]
        )
    }

    func test14_capPadding() {
        expectGap(split(line(cap: .butt)), 44.98, 55.02)
        expectGap(split(line(cap: .square)), 44, 56)
    }

    func test15_widePadding() {
        expectGap(split(line(width: 10), 50, 0, 3), 43, 57)
        expectGap(split(line(width: 10, cap: .square), 50, 0, 3), 42, 58)
    }

    func test16_zeroWidth() {
        expectGap(split(line(width: 0)), 45, 55)
    }

    func test17_diagonalCut() {
        expect(
            split(stroke([(0, -50), (100, 50)])),
            [[(0, -50), (44.2, -5.8)], [(55.8, 5.8), (100, 50)]]
        )
    }

    func test18_slopedCut() {
        expect(
            split(stroke([(10, 20), (90, 80)], width: 3), 50, 50, 4),
            [[(10, 20), (44.8, 46.1)], [(55.2, 53.9), (90, 80)]]
        )
    }

    func test19_cutAroundACorner() {
        expect(
            split(stroke([(0, 0), (52, 0), (52, 100)])),
            [[(0, 0), (44.2, 0)], [(52, 5.8), (52, 100)]]
        )
    }

    func test20_veeTips() {
        expect(
            split(stroke([(40, 20), (50, 4), (60, 20)])),
            [[(40, 20), (48.875, 5.8)], [(51.125, 5.8), (60, 20)]]
        )
        expect(
            split(stroke([(40, 20), (50, 5), (60, 20)])),
            [[(40, 20), (49.47, 5.8)], [(50.53, 5.8), (60, 20)]]
        )
        expectUntouched(split(stroke([(40, 20), (50, 5.5), (60, 20)])))
    }

    func test21_fullyRemoved() {
        expectRemoved(split(stroke([(48, 0), (52, 0)])))
        expectRemoved(split(line(width: 1000)))
    }

    func test22_missesAndSides() {
        expectUntouched(split(line(), 50, 40))
        expectUntouched(split(stroke([(0, 5.5), (100, 5.5)])))
        expect(
            split(stroke([(0, 4.9), (100, 4.9)])),
            [[(0, 4.9), (44.2, 4.9)], [(55.8, 4.9), (100, 4.9)]]
        )
        expectUntouched(split(stroke([(0, 5), (100, 5)])))
        XCTAssertTrue(hits(stroke([(0, 5), (100, 5)])))
        expectUntouched(split(stroke([(0, 5.8), (100, 5.8)])))
    }

    func test23_wideButtStrokeInPadding() {
        expectUntouched(split(stroke([(0, 5.1), (100, 5.1)], width: 20, cap: .butt)))
    }

    func test24_diagonalsNearTheCorner() {
        expectUntouched(split(stroke([(45.5, 15), (75.5, -15)])))
        let entering = stroke([(44.5, 15), (74.5, -15)])
        expect(split(entering), [[(44.5, 15), (53.7, 5.8)], [(55.8, 3.7), (74.5, -15)]])
        XCTAssertFalse(hits(entering))
    }

    func test25_throughCorners() {
        expectUntouched(split(stroke([(-4, 12), (12, -4)], width: 5), 0, 0, 4))
        expect(
            split(stroke([(-4, 11.9), (11.9, -4)], width: 5), 0, 0, 4),
            [[(-4, 11.9), (1.9, 6)], [(6, 1.9), (11.9, -4)]]
        )
        expectUntouched(split(stroke([(-4, 16), (16, -4)], width: 5), 0, 0, 4))
    }

    // MARK: Several passes

    func test26_paddingPassStays() {
        expect(
            split(stroke([(0, 0), (100, 0), (100, 5.5), (0, 5.5)])),
            [[(0, 0), (44.2, 0)], [(55.8, 0), (100, 0), (100, 5.5), (0, 5.5)]]
        )
    }

    func test27_twoReachingPasses() {
        expect(
            split(stroke([(0, 0), (100, 0), (100, 3), (0, 3)])),
            [
                [(0, 0), (44.2, 0)],
                [(55.8, 0), (100, 0), (100, 3), (55.8, 3)],
                [(44.2, 3), (0, 3)],
            ]
        )
    }

    func test28_wholePassGoes() {
        expect(
            split(stroke([(40, 5.5), (48, 5.5), (50, 0), (52, 5.5), (60, 5.5)])),
            [[(40, 5.5), (44.2, 5.5)], [(55.8, 5.5), (60, 5.5)]]
        )
        expectUntouched(split(stroke([(40, 5.5), (50, 5.4), (60, 5.5)])))
    }

    func test29_longWanderInPadding() {
        expect(
            split(stroke([(0, 0), (50, 0), (53, 5.5), (47, 5.5), (44, 3), (0, 3)])),
            [[(0, 0), (44.2, 0)], [(44.2, 3.17), (44, 3), (0, 3)]]
        )
    }

    func test30_zigzag() {
        expect(
            split(stroke([(40, -20), (45, 20), (50, -20), (55, 20), (60, -20)])),
            [
                [(40, -20), (45, 20), (46.775, 5.8)],
                [(48.225, -5.8), (50, -20), (51.775, -5.8)],
                [(53.225, 5.8), (55, 20), (60, -20)],
            ]
        )
    }

    // MARK: Stroke ends

    func test31_endsInsideOrNearTheEraser() {
        expect(split(stroke([(0, 0), (50, 0)])), [[(0, 0), (44.2, 0)]])
        expect(split(stroke([(50, 0), (100, 0)])), [[(55.8, 0), (100, 0)]])
        expect(split(stroke([(0, 0), (44.5, 0)])), [[(0, 0), (44.2, 0)]])
        expect(split(stroke([(0, 0), (45, 0)])), [[(0, 0), (44.2, 0)]])
        expect(split(stroke([(55, 0), (100, 0)])), [[(55.8, 0), (100, 0)]])
    }

    func test32_stopsShortOfTheOuterSquare() {
        XCTAssertEqual(walks { expectUntouched(split(stroke([(0, 0), (44, 0)]))) }, 0)
    }

    func test33_endInPaddingAimedThroughTheCore() {
        expect(split(stroke([(55.5, 0), (100, 0)])), [[(55.8, 0), (100, 0)]])
        expect(split(stroke([(100, 0), (55.5, 0)])), [[(100, 0), (55.8, 0)]])
        expect(split(stroke([(55.4, 5.4), (100, 50)])), [[(55.8, 5.8), (100, 50)]])
        expect(split(stroke([(100, 50), (55.4, 5.4)])), [[(100, 50), (55.8, 5.8)]])
    }

    func test34_endInPaddingNotAimedThroughTheCore() {
        expectUntouched(split(stroke([(55.5, 0), (55.5, 30)])))
        expectUntouched(split(stroke([(55.5, 30), (55.5, 0)])))
        expectUntouched(split(stroke([(55.4, 5.4), (60, 1), (100, 1)])))
        expectUntouched(split(stroke([(55.5, 0), (55.2, 0), (55.5, 20)])))
        expectUntouched(split(stroke([(0, 5.5), (55.5, 5.5), (55.5, 3)])))
    }

    func test35_whollyInPadding() {
        expectRemoved(split(stroke([(55.2, 0), (55.6, 0)])))
        expectUntouched(split(stroke([(55.5, -1), (55.5, 1)])))
    }

    func test36_repeatedEndPointCancelsTheEndRule() {
        expectUntouched(split(stroke([(55.5, 0), (55.5, 0), (100, 0)])))
        expectUntouched(split(stroke([(100, 0), (55.5, 0), (55.5, 0)])))
    }

    // MARK: Single and repeated points

    func test37_singlePoints() {
        expectRemoved(split(stroke([(12, 14)]), 12, 14, 3))
        expectRemoved(split(stroke([(15, 17)]), 12, 14, 3))
        expectUntouched(split(stroke([(15.5, 14)]), 12, 14, 3))
        XCTAssertEqual(walks { expectUntouched(split(stroke([(30, 14)]), 12, 14, 3)) }, 0)
    }

    func test38_repeatedPoints() {
        expectRemoved(split(stroke([(50, 0), (50, 0)])))
        expectUntouched(split(stroke([(55.5, 0), (55.5, 0)])))
        expect(
            split(stroke([(0, 0), (50, 0), (50, 0), (100, 0)])),
            [[(0, 0), (44.2, 0)], [(55.8, 0), (100, 0)]]
        )
    }

    // MARK: Widths and style

    func test39_widthsOfPieces() {
        expectWithWidths(
            split(pressured([(0, 0, 1.2), (50, 0, 1.8), (100, 0, 1.4)])),
            [[(0, 0, 1.2), (44.2, 0, -1)], [(55.8, 0, 1.8), (100, 0, -1)]]
        )
    }

    func test40_widthsOfInteriorPoints() {
        expectWithWidths(
            split(pressured([(0, 0, 1), (20, 0, 2), (40, 0, 3), (60, 0, 4), (80, 0, 5), (100, 0, 6)])),
            [
                [(0, 0, 1), (20, 0, 2), (40, 0, 3), (44.2, 0, -1)],
                [(55.8, 0, 3), (60, 0, 4), (80, 0, 5), (100, 0, -1)],
            ]
        )
        expectWithWidths(
            split(pressured([(50, 0, 1.5), (100, 0, 2.5)])),
            [[(55.8, 0, 1.5), (100, 0, -1)]]
        )
    }

    func test41_styleIsKeptAndPiecesSaveCleanly() throws {
        func make() -> Stroke {
            Stroke(
                tool: "highlighter",
                color: Rgba(r: 1, g: 2, b: 3),
                width: 2,
                points: [StrokePoint(x: 0, y: 0, z: -1), StrokePoint(x: 100, y: 0, z: -1)],
                fill: 128,
                cap: .butt,
                dashes: [6, 3],
                fn: "a.m4a",
                ts: "42",
                kshape: "line"
            )
        }
        let original = make()
        let pieces = try XCTUnwrap(split(original))
        expectGap(pieces, 44.98, 55.02)
        for piece in pieces {
            XCTAssertEqual(piece.tool, original.tool)
            XCTAssertEqual(piece.color, original.color)
            XCTAssertEqual(piece.width, original.width)
            XCTAssertEqual(piece.fill, original.fill)
            XCTAssertEqual(piece.cap, original.cap)
            XCTAssertEqual(piece.dashes, original.dashes)
            XCTAssertEqual(piece.fn, original.fn)
            XCTAssertEqual(piece.ts, original.ts)
            XCTAssertNil(piece.kshape)
        }
        XCTAssertEqual(original, make())

        let document = blankDocument()
        _ = try insertElements(document, pageIndex: 0, elements: pieces.map { Element.stroke($0) })
        let reopened = try read(data: write(document))
        let saved = reopened.pages[0].layers.flatMap(\.elements).compactMap(\.stroke)
        XCTAssertEqual(saved.count, 2)
        for piece in saved {
            XCTAssertGreaterThanOrEqual(piece.points.count, 2)
            XCTAssertEqual(piece.points.last?.z, -1)
        }
    }

    // MARK: Closed strokes

    /// The spec's S: closed with a small gap.
    private var shapeS: Stroke { stroke([(0, 0), (100, 0), (100, 80), (0, 80), (0.1, 0.05)]) }
    /// The spec's R: closed exactly.
    private var shapeR: Stroke { stroke([(0, 0), (100, 0), (100, 80), (0, 80), (0, 0)]) }

    func test42_closedStrokeOnePieceAcrossSeam() {
        expect(
            split(shapeS, 0, 40, 6),
            [[(0.06, 33.2), (0, 0), (100, 0), (100, 80), (0, 80), (0.04, 46.8)]]
        )
    }

    func test43_closedStrokeCutNearTheSeam() {
        expect(
            split(shapeS),
            [[(55.8, 0), (100, 0), (100, 80), (0, 80), (0, 0), (44.2, 0)]]
        )
        expect(
            split(shapeS, 3, 0, 2),
            [[(5.8, 0), (100, 0), (100, 80), (0, 80), (0, 0), (0.2, 0)]]
        )
    }

    func test44_closedStrokeTwoCuts() {
        expect(
            split(shapeR, 50, 40, 45),
            [
                [(4.2, 80), (0, 80), (0, 0), (4.2, 0)],
                [(95.8, 0), (100, 0), (100, 80), (95.8, 80)],
            ]
        )
    }

    func test45_closedStrokeOnTheSeamAndMisses() {
        expect(
            split(shapeS, 0, 0),
            [[(5.8, 0), (100, 0), (100, 80), (0, 80), (0.09, 5.8)]]
        )
        expectUntouched(split(shapeR, 50, 40))
        expectUntouched(split(shapeR, -5.5, 40))
    }

    func test46_closingGapThreshold() {
        func cut(_ gap: Double) -> [Stroke]? {
            split(stroke([(0, 0), (100, 0), (100, 80), (0, 80), (gap, 0)]), 50, 80)
        }
        expect(cut(0.29), [[(44.2, 80), (0, 80), (0, 0), (100, 0), (100, 80), (55.8, 80)]])
        for gap in [0.30, 0.31] {
            expect(
                cut(gap),
                [
                    [(0, 0), (100, 0), (100, 80), (55.8, 80)],
                    [(44.2, 80), (0, 80), (gap, 0)],
                ],
                "gap \(gap)"
            )
        }
    }

    func test47_closedStrokeWidths() {
        expectWithWidths(
            split(pressured([(0, 0, 1), (100, 0, 2), (100, 80, 3), (0, 80, 4), (0, 0, -1)]), 50, 80),
            [[(44.2, 80, 3), (0, 80, 4), (0, 0, 1), (100, 0, 2), (100, 80, 3), (55.8, 80, -1)]]
        )
    }

    func test48_closedThereAndBack() {
        expect(
            split(stroke([(0, 0), (100, 0), (0, 0)])),
            [
                [(44.2, 0), (0, 0), (44.2, 0)],
                [(55.8, 0), (100, 0), (55.8, 0)],
            ]
        )
    }

    // MARK: Boundary coincidences (E (0,0), h 4, width 5, so H = 6)

    private func boundary(_ points: [XY]) -> [Stroke]? {
        split(stroke(points, width: 5), 0, 0, 4)
    }

    func test49_alongTheSides() {
        expectUntouched(boundary([(-20, 6), (20, 6)]))
        expectUntouched(boundary([(6, -20), (6, 20)]))
        expectUntouched(boundary([(-20, 4), (20, 4)]))
    }

    func test50_touchFromOutside() {
        expectUntouched(boundary([(-8, -20), (0, -6), (8, -20)]))
    }

    func test51_verticesOnTheOuterSide() {
        let wanted: [[XY]] = [[(-20, 0), (-6, 0)], [(6, 0), (20, 0)]]
        expect(boundary([(-20, 0), (-6, 0), (0, 0), (20, 0)]), wanted, dropRepeats: true)
        expect(boundary([(-20, 0), (0, 0), (6, 0), (20, 0)]), wanted, dropRepeats: true)
    }

    func test52_alongTheOuterSideMidPass() {
        expect(
            boundary([(-20, 0), (0, 0), (0, 6), (2, 6), (2, 0), (20, 0)]),
            [[(-20, 0), (-6, 0)], [(6, 0), (20, 0)]]
        )
    }

    func test53_endsOnTheOuterSide() {
        expect(boundary([(-20, 0), (6, 0)]), [[(-20, 0), (-6, 0)]])
    }

    func test54_ambiguousTouchesAreUntouchedOrCorrect() {
        // Either answer is allowed; this implementation makes the cut.
        if let result = boundary([(-8, -20), (0, -6), (8, -20), (20, 0), (-20, 0)]) {
            expect(
                result,
                [[(-8, -20), (0, -6), (8, -20), (20, 0), (6, 0)], [(-6, 0), (-20, 0)]]
            )
        }
        if let result = boundary([(3, -6), (-6, -7), (6, 7)]) {
            expect(
                result,
                [[(3, -6), (-6, -7), (-5.143, -6)], [(5.143, 6), (6, 7)]]
            )
        }
    }

    // MARK: Degenerate and non-finite

    func test55_zeroAndNegativeSize() {
        expectUntouched(split(line(), 50, 0, 0))
        expectUntouched(split(line(), 50, 0, -1))
    }

    func test56_nonFiniteInputs() {
        expectUntouched(split(line(), .nan, 0))
        expectUntouched(split(line(), 50, .nan))
        expectUntouched(split(line(), 50, 0, .nan))
        expectUntouched(split(line(width: .nan)))
        expectUntouched(split(line(), 50, 0, .infinity))
        XCTAssertFalse(hits(line(), .nan, 0))
        XCTAssertTrue(hits(line(width: .nan)))
        XCTAssertTrue(hits(line(), 50, 0, .infinity))
    }

    func test57_nanPointsAndNegativeWidth() {
        for item in [stroke([(0, 0), (.nan, 0), (100, 0)]), stroke([(.nan, 0), (100, 0)])] {
            expectUntouched(split(item))
            XCTAssertFalse(hits(item))
        }
        _ = split(line(width: -2))
        _ = hits(line(width: -2))
    }

    func test58_veryLongSegment() {
        expect(
            split(stroke([(-1e7, 0), (1e7, 0)])),
            [[(-1e7, 0), (44.2, 0)], [(55.8, 0), (1e7, 0)]]
        )
    }

    // MARK: Extra checks

    func test90_noPointsIsNeverCounted() {
        let count = walks {
            expectUntouched(split(stroke([])))
            XCTAssertFalse(hits(stroke([])))
        }
        XCTAssertEqual(count, 0)
    }

    /// Cutting again at the same place leaves the pieces alone: their ends only touch the outer square.
    func test91_piecesSurviveTheSameSampleAgain() throws {
        for original in [line(), stroke([(10, 20), (90, -17)], width: 3.7), shapeS] {
            for piece in try XCTUnwrap(split(original)) {
                expectUntouched(split(piece))
            }
        }
    }

    /// Random strokes on a coarse grid, so that points often lie exactly on the squares' sides.
    /// Every piece is well formed, and every new end lies on the outer square's boundary.
    func test92_randomGridStrokes() {
        var seed: UInt64 = 0x5eed
        func next(_ bound: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(bound))
        }
        // E (0,0), h 4, width 5: H = 6.
        for _ in 0..<20000 {
            var points: [XY] = (0..<(2 + next(6))).map { _ in
                (Double(next(11) - 5) * 2, Double(next(11) - 5) * 2)
            }
            if next(4) == 0 { points.append(points[0]) }
            let original = stroke(points, width: 5)
            guard let pieces = split(original, 0, 0, 4) else { continue }
            for piece in pieces {
                XCTAssertGreaterThanOrEqual(piece.points.count, 2, "\(points)")
                XCTAssertEqual(piece.points.last?.z, -1)
                for end in [piece.points[0], piece.points[piece.points.count - 1]] {
                    let reach = max(abs(end.x), abs(end.y))
                    let isOriginalEnd = [points[0], points[points.count - 1]].contains {
                        $0.0 == end.x && $0.1 == end.y
                    }
                    XCTAssertTrue(isOriginalEnd || abs(reach - 6) < 1e-12, "\(points) -> \(end)")
                }
            }
        }
    }

    // MARK: Verification round 1

    /// Same pieces with every coordinate within 1e-12.
    private func expectExact(
        _ result: [Stroke]?,
        _ expected: [[XY]],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let actual = result?.map(\.points) ?? []
        XCTAssertEqual(actual.map(\.count), expected.map(\.count), "\(actual)", file: file, line: line)
        for (piece, wanted) in zip(actual, expected) {
            for (point, want) in zip(piece, wanted) {
                XCTAssertEqual(point.x, want.0, accuracy: 1e-12, file: file, line: line)
                XCTAssertEqual(point.y, want.1, accuracy: 1e-12, file: file, line: line)
            }
        }
    }

    func test93_cutPositionsAreExact() {
        // Spec tests 13, 17, 18 and 24.
        expectExact(split(line()), [[(0, 0), (44.2, 0)], [(55.8, 0), (100, 0)]])
        expectExact(
            split(stroke([(0, -50), (100, 50)])),
            [[(0, -50), (44.2, -5.8)], [(55.8, 5.8), (100, 50)]]
        )
        expectExact(
            split(stroke([(10, 20), (90, 80)], width: 3), 50, 50, 4),
            [[(10, 20), (44.8, 46.1)], [(55.2, 53.9), (90, 80)]]
        )
        expectExact(
            split(stroke([(44.5, 15), (74.5, -15)])),
            [[(44.5, 15), (53.7, 5.8)], [(55.8, 3.7), (74.5, -15)]]
        )
        expectExact(split(stroke([(-1e7, 0), (1e7, 0)])), [[(-1e7, 0), (44.2, 0)], [(55.8, 0), (1e7, 0)]])
    }

    /// A stroke point very near the outer square's side must not pull the cut onto itself.
    func test94_nearbyPointsDoNotMoveCuts() {
        for offset in [5e-9, 5e-10, 1e-11] {
            // Just inside the side: the cut is on the segment before it.
            expectExact(
                split(stroke([(0, 0), (44.2 + offset, 0), (100, 0)])),
                [[(0, 0), (44.2, 0)], [(55.8, 0), (100, 0)]]
            )
            // Just outside the side: the point stays and the cut is on the segment after it.
            expectExact(
                split(stroke([(0, 0), (44.2 - offset, 0), (100, 0)])),
                [[(0, 0), (44.2 - offset, 0), (44.2, 0)], [(55.8, 0), (100, 0)]]
            )
        }
    }

    /// Random strokes with real coordinates: each new end is on the outer boundary and on the stroke.
    func test95_randomCutsLieOnBoundaryAndStroke() {
        var seed: UInt64 = 0xc17
        func next(_ low: Double, _ high: Double) -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return low + (high - low) * Double(seed >> 11) / Double(UInt64(1) << 53)
        }
        var cutEnds = 0
        for _ in 0..<5000 {
            let x = next(0, 600)
            let y = next(0, 800)
            let half = next(1, 20)
            let width = next(0.2, 10)
            let outer = half + 0.4 * width
            let points: [XY] = (0..<4).map { _ in (x + next(-60, 60), y + next(-60, 60)) }
            guard let pieces = split(stroke(points, width: width), x, y, half) else { continue }
            for piece in pieces {
                for end in [piece.points[0], piece.points[piece.points.count - 1]] {
                    if points.contains(where: { $0.0 == end.x && $0.1 == end.y }) { continue }
                    cutEnds += 1
                    XCTAssertEqual(max(abs(end.x - x), abs(end.y - y)), outer, accuracy: 1e-12)
                    let offLine = zip(points, points.dropFirst()).map { a, b -> Double in
                        let dx = b.0 - a.0
                        let dy = b.1 - a.1
                        let t = max(0, min(1, ((end.x - a.0) * dx + (end.y - a.1) * dy) / (dx * dx + dy * dy)))
                        return hypot(end.x - a.0 - t * dx, end.y - a.1 - t * dy)
                    }.min() ?? .infinity
                    XCTAssertLessThan(offLine, 1e-9)
                }
            }
        }
        XCTAssertGreaterThan(cutEnds, 1000)
    }

    func test96_infiniteSizeFindsAnyFinitePoint() {
        XCTAssertTrue(hits(stroke([(.nan, 0), (100, 0)]), 50, 0, .infinity))
        XCTAssertTrue(hits(stroke([(0, .nan), (100, 0)]), 50, 0, .infinity))
        XCTAssertFalse(hits(stroke([(.nan, 0), (0, .nan)]), 50, 0, .infinity))
        XCTAssertFalse(hits(stroke([]), 50, 0, .infinity))
        XCTAssertFalse(hits(line(), .nan, 0, .infinity))
    }

    func test97_negativeSizeIsCountedPastTheBoxCheck() {
        // h = -0.5 and width 2: H = 0.3 and the box check passes.
        XCTAssertEqual(walks { expectUntouched(split(line(), 50, 0, -0.5)) }, 1)
        XCTAssertEqual(walks { expectUntouched(split(line(), 50, 40, -0.5)) }, 0)
        // H below zero: an empty square.
        XCTAssertEqual(walks { expectUntouched(split(line(), 50, 0, -1)) }, 0)
        // The whole test's margin is 2.5 h + 0.2.
        XCTAssertEqual(walks { XCTAssertFalse(hits(line(), 50, 0, -0.01)) }, 1)
        XCTAssertEqual(walks { XCTAssertFalse(hits(line(), 50, 0, -1)) }, 0)
    }
}
