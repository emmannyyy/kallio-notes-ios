// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Acceptance tests of the behaviour spec stroke-input.md, numbered as in its section 6.

import XCTest
@testable import XoppCore

private typealias XYZ = (Double, Double, Double)
private typealias XY = (Double, Double)

private let tolerance = 1e-6

final class StrokeInputSpecTests: XCTestCase {
    // MARK: - Helpers

    private func s(_ x: Double, _ y: Double, _ p: Double? = nil) -> Sample {
        Sample(x: x, y: y, pressure: p)
    }

    private func pt(_ x: Double, _ y: Double, _ z: Double) -> StrokePoint {
        StrokePoint(x: x, y: y, z: z)
    }

    private func stabilizer(
        _ level: StabilizerLevel,
        _ input: String,
        from first: Sample,
        at time: Double? = nil
    ) -> Stabilizer {
        makeStabilizer(level, pointerType: input, first: first, firstTime: time)!
    }

    private func pressured(_ points: [XYZ], width: Double = 2) -> StrokeDraft {
        StrokeDraft(tool: .pen, color: black, width: width, hasPressure: true,
                    points: points.map { pt($0.0, $0.1, $0.2) })
    }

    private func plain(_ points: [XY], width: Double = 2) -> StrokeDraft {
        StrokeDraft(tool: .pen, color: black, width: width, hasPressure: false,
                    points: points.map { pt($0.0, $0.1, -1) })
    }

    private func expectSample(
        _ actual: Sample?, _ x: Double, _ y: Double, _ p: Double?,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        guard let actual else { return XCTFail("no sample", file: file, line: line) }
        XCTAssertEqual(actual.x, x, accuracy: tolerance, "x", file: file, line: line)
        XCTAssertEqual(actual.y, y, accuracy: tolerance, "y", file: file, line: line)
        if let p {
            guard let got = actual.pressure else { return XCTFail("no pressure", file: file, line: line) }
            XCTAssertEqual(got, p, accuracy: tolerance, "pressure", file: file, line: line)
        } else {
            XCTAssertNil(actual.pressure, "pressure", file: file, line: line)
        }
    }

    private func expectSamples(
        _ actual: [Sample], _ expected: [XY],
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(actual.count, expected.count, "count", file: file, line: line)
        for (sample, want) in zip(actual, expected) {
            expectSample(sample, want.0, want.1, nil, file: file, line: line)
        }
    }

    private func expectPoints<C: Collection>(
        _ actual: C, _ expected: [XYZ],
        file: StaticString = #filePath, line: UInt = #line
    ) where C.Element == StrokePoint {
        XCTAssertEqual(actual.count, expected.count, "count", file: file, line: line)
        for (index, (point, want)) in zip(actual, expected).enumerated() {
            XCTAssertEqual(point.x, want.0, accuracy: tolerance, "x of #\(index)", file: file, line: line)
            XCTAssertEqual(point.y, want.1, accuracy: tolerance, "y of #\(index)", file: file, line: line)
            XCTAssertEqual(point.z, want.2, accuracy: tolerance, "width of #\(index)", file: file, line: line)
        }
    }

    /// `sample` is not stored and the stroke does not change.
    private func expectUntouched(
        _ draft: StrokeDraft, _ sample: Sample,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let before = draft.points
        XCTAssertFalse(extendStroke(draft, sample), "\(sample)", file: file, line: line)
        XCTAssertEqual(draft.points, before, "\(sample)", file: file, line: line)
    }

    /// Adds `sample` to the stroke and returns the appended points.
    private func appended(
        to draft: StrokeDraft, _ sample: Sample,
        file: StaticString = #filePath, line: UInt = #line
    ) -> [StrokePoint] {
        let before = draft.points
        XCTAssertTrue(extendStroke(draft, sample), "\(sample)", file: file, line: line)
        XCTAssertEqual(Array(draft.points.prefix(before.count)), before, "earlier points", file: file, line: line)
        return Array(draft.points.dropFirst(before.count))
    }

    private func catchUp(
        a: XY? = (0, 0), b: XY = (1, 0), c: XY, pressure: Double? = nil, from: Double? = nil
    ) -> [Sample] {
        stabilizer(.light, "mouse", from: s(0, 0)).catchUp(
            a: a.map { pt($0.0, $0.1, -1) },
            b: pt(b.0, b.1, -1),
            end: s(c.0, c.1, pressure),
            fromPressure: from
        )
    }

    // MARK: - Settings

    func test01_storedValue() {
        XCTAssertEqual(storedStabilizer(""), .light)
        XCTAssertEqual(storedStabilizer("off"), .off)
        XCTAssertEqual(storedStabilizer("light"), .light)
        XCTAssertEqual(storedStabilizer("strong"), .strong)
        XCTAssertEqual(storedStabilizer("Strong"), .light)
        XCTAssertEqual(storedStabilizer("x"), .light)
    }

    func test02_settingsTable() {
        let inertia = Inertia(drag: 0.4, mass: 3)
        for input in ["pen", "mouse", "touch", ""] {
            let pen = input == "pen"
            XCTAssertEqual(
                stabilizerConfig(.light, pointerType: input),
                pen ? StabilizerConfig(buffer: 3, windowMs: 10) : StabilizerConfig(buffer: 5)
            )
            XCTAssertEqual(
                stabilizerConfig(.strong, pointerType: input),
                StabilizerConfig(buffer: pen ? 5 : 8, inertia: inertia)
            )
            XCTAssertNil(stabilizerConfig(.off, pointerType: input))
            XCTAssertNil(makeStabilizer(.off, pointerType: input, first: s(0, 0)))
        }
        XCTAssertEqual(stabilizerLevels.map(\.id), [.off, .light, .strong])
        XCTAssertEqual(stabilizerLevels.map(\.id.rawValue), ["off", "light", "strong"])
        XCTAssertEqual(stabilizerLevels.map(\.label), ["Off", "Light", "Strong"])
    }

    // MARK: - Averaging

    func test03_lightMouse() {
        let stab = stabilizer(.light, "mouse", from: s(0, 0))
        expectSample(stab.raw, 0, 0, nil)
        expectSample(stab.last, 0, 0, nil)
        let inputs: [XY] = [(10, 0), (20, 5), (30, 5), (40, 0), (50, 0), (60, 10)]
        let outputs: [XY] = [(2, 0), (6, 1), (12, 2), (20, 2), (30, 2), (40, 4)]
        for (input, output) in zip(inputs, outputs) {
            expectSample(stab.push(s(input.0, input.1)), output.0, output.1, nil)
        }
        expectSample(stab.raw, 60, 10, nil)
        expectSample(stab.last, 40, 4, nil)
    }

    func test04_noWindowIgnoresTime() {
        let mouse = stabilizer(.light, "mouse", from: s(0, 0), at: 0)
        expectSample(mouse.push(s(5, 0), time: 1000), 1, 0, nil)
        expectSample(mouse.push(s(10, 0), time: 2000), 3, 0, nil)
        let touch = stabilizer(.light, "touch", from: s(0, 0), at: 0)
        expectSample(touch.push(s(10, 0), time: 100), 2, 0, nil)
    }

    func test05_lightPenCapacityLimit() {
        let stab = stabilizer(.light, "pen", from: s(0, 0, 0.2), at: 1000)
        expectSample(stab.push(s(3, 0, 0.4), time: 1002), 1, 0, 0.266666667)
        expectSample(stab.push(s(6, 3, 0.6), time: 1004), 3, 1, 0.4)
        expectSample(stab.push(s(9, 3, 0.8), time: 1006), 6, 2, 0.6)
        expectSample(stab.push(s(12, 0, 1.0), time: 1008), 9, 2, 0.8)
    }

    func test06_windowLimitIsInclusive() {
        let stab = stabilizer(.light, "pen", from: s(0, 0, 0.2), at: 1000)
        expectSample(stab.push(s(6, 0, 0.4), time: 1005), 2, 0, 0.266666667)
        expectSample(stab.push(s(12, 0, 0.9), time: 1010), 6, 0, 0.5)
    }

    func test07_outsideTheWindow() {
        let stab = stabilizer(.light, "pen", from: s(0, 0, 0.5), at: 1000)
        expectSample(stab.push(s(6, 0, 0.5), time: 1010), 2, 0, 0.5)
        XCTAssertEqual(stab.push(s(12, 0, 0.7), time: 1020.5), s(12, 0, 0.7))
        expectSample(stab.push(s(18, 0, 0.9), time: 1024), 15, 0, 0.8)
    }

    private func zigzag(_ i: Int, step: Double) -> Sample {
        s(10 + step * Double(i), i % 2 == 0 ? 50.4 : 49.6, 0.5)
    }

    func test08_slowPenIsUnsmoothed() {
        let stab = stabilizer(.light, "pen", from: zigzag(0, step: 3), at: 1000)
        for i in 1...20 {
            let input = zigzag(i, step: 3)
            expectSample(stab.push(input, time: 1000 + 16.7 * Double(i)), input.x, input.y, 0.5)
        }
    }

    func test09_240HzPen() {
        let stab = stabilizer(.light, "pen", from: zigzag(0, step: 3), at: 1000)
        for i in 1...20 {
            let output = stab.push(zigzag(i, step: 3), time: 1000 + 4.17 * Double(i))
            guard i >= 2 else { continue }
            let three = (i - 2...i).map { zigzag($0, step: 3) }
            expectSample(output, three.map(\.x).reduce(0, +) / 3, three.map(\.y).reduce(0, +) / 3, 0.5)
        }
    }

    func test10_noTimes() {
        let stab = stabilizer(.light, "pen", from: s(0, 0, 0.5))
        expectSample(stab.push(s(3, 0, 0.5)), 1, 0, 0.5)
        expectSample(stab.push(s(6, 0, 0.5)), 3, 0, 0.5)
    }

    func test11_firstSampleUntimedLaterTimed() {
        let stab = stabilizer(.light, "pen", from: s(0, 0, 0.5))
        expectSample(stab.push(s(3, 0, 0.5), time: 100), 3, 0, 0.5)
        expectSample(stab.push(s(6, 0, 0.5), time: 104), 4.5, 0, 0.5)
    }

    func test12_missingOrNaNTimeMidStroke() {
        let stab = stabilizer(.light, "pen", from: s(0, 0, 0.5), at: 0)
        expectSample(stab.push(s(3, 0, 0.5), time: 100), 3, 0, 0.5)
        expectSample(stab.push(s(6, 0, 0.5)), 3, 0, 0.5)
        expectSample(stab.push(s(9, 0, 0.5), time: .nan), 6, 0, 0.5)
        expectSample(stab.push(s(12, 0, 0.5), time: 101), 12, 0, 0.5)
    }

    func test13_runIsUnbroken() {
        let stab = stabilizer(.light, "pen", from: s(0, 0, 0.5), at: 100)
        expectSample(stab.push(s(3, 0, 0.5), time: 50), 1, 0, 0.5)
        expectSample(stab.push(s(6, 0, 0.5), time: 105), 6, 0, 0.5)
    }

    func test14_laterTimesPass() {
        let stab = stabilizer(.light, "pen", from: s(0, 0, 0.5), at: 100)
        expectSample(stab.push(s(3, 0, 0.5), time: 200), 3, 0, 0.5)
        expectSample(stab.push(s(6, 0, 0.5), time: 150), 4.5, 0, 0.5)
    }

    func test15_missingPressures() {
        let stab = stabilizer(.light, "pen", from: s(0, 0), at: 0)
        expectSample(stab.push(s(3, 0, 0.6), time: 1), 1, 0, 0.6)
        expectSample(stab.push(s(6, 0), time: 2), 3, 0, nil)
        expectSample(stab.push(s(9, 0, 0.9), time: 3), 6, 0, 0.75)
    }

    func test16_firstPressureZeroCounts() {
        let stab = stabilizer(.light, "pen", from: s(0, 0, 0), at: 0)
        expectSample(stab.push(s(3, 0, 0.9), time: 1), 1, 0, 0.3)
    }

    func test17_zeroPressureIgnored() {
        let stab = stabilizer(.light, "mouse", from: s(0, 0, 0.5))
        expectSample(stab.push(s(10, 0, 0.5)), 2, 0, 0.5)
        XCTAssertNil(stab.push(s(99, 99, 0)))
        expectSample(stab.raw, 10, 0, 0.5)
        expectSample(stab.last, 2, 0, 0.5)
        expectSample(stab.push(s(20, 0, 0.5)), 6, 0, 0.5)
        XCTAssertNil(stab.push(s(10, 0, -0.0)))
    }

    func test18_zeroPressureDoesNotAdvanceInertia() {
        let stab = stabilizer(.strong, "pen", from: s(0, 0, 0.5))
        XCTAssertNil(stab.push(s(9, 0, 0)))
        expectSample(stab.push(s(10, 0, 0.5)), 0.666666667, 0, 0.5)
    }

    func test19_zigzagIsFlattened() {
        func input(_ i: Int) -> Sample { s(10 + 1.2 * Double(i), i % 2 == 0 ? 50.4 : 49.6) }
        let stab = stabilizer(.light, "mouse", from: input(0))
        for i in 1...59 {
            let output = stab.push(input(i))
            guard i >= 4 else { continue }
            expectSample(output, 10 + 1.2 * Double(i - 2), i % 2 == 0 ? 50.08 : 49.92, nil)
        }
    }

    // MARK: - Inertia

    func test20_strongPenStep() {
        let stab = stabilizer(.strong, "pen", from: s(0, 0, 0.5))
        let outputs = (1...50).map { _ in stab.push(s(10, 0, 0.5))! }
        let firstTwelve = [
            0.666666667, 1.82222222, 3.34518519, 5.15298765, 7.1899786, 8.75247846,
            9.90528919, 10.7044205, 11.1951626, 11.4121229, 11.3801907, 11.2047357,
        ]
        for (output, x) in zip(outputs, firstTwelve) {
            expectSample(output, x, 0, 0.5)
        }
        XCTAssertEqual(outputs.map(\.x).max()!, 11.4121229, accuracy: tolerance)
        XCTAssertEqual(outputs[9].x, outputs.map(\.x).max()!)
        expectSample(outputs[29], 10.0280464, 0, 0.5)
        expectSample(outputs[49], 10.00056, 0, 0.5)
    }

    func test21_strongMouseStep() {
        let stab = stabilizer(.strong, "mouse", from: s(0, 0))
        let outputs = (1...200).map { _ in stab.push(s(10, 0))! }
        let firstSix = [0.416666667, 1.11805556, 2.01747685, 3.0580652, 4.20261288, 5.426871]
        for (output, x) in zip(outputs, firstSix) {
            expectSample(output, x, 0, nil)
        }
        expectSample(outputs[19], 10.3557716, 0, nil)
        expectSample(outputs[49], 10.0007668, 0, nil)
        XCTAssertEqual(outputs.map(\.x).max()!, 10.8940897, accuracy: tolerance)
    }

    func test22_strongPen2DTimesIrrelevant() {
        let stab = stabilizer(.strong, "pen", from: s(100, 200, 0.2), at: 0)
        let inputs: [(Double, Double, Double, Double)] = [
            (106, 200, 0.4, 1000), (112, 209, 0.6, 5000), (112, 221, 0.8, 5001),
            (103, 227, 1.0, 5002), (94, 227, 0.5, 5003), (94, 227, 0.5, 5004),
        ]
        let outputs: [XYZ] = [
            (100.4, 200, 0.24), (101.493333, 200.6, 0.32), (103.100444, 202.44, 0.44),
            (104.498904, 205.597333, 0.6), (105.16578, 209.745244, 0.66), (104.914808, 214.661677, 0.68),
        ]
        for (input, output) in zip(inputs, outputs) {
            expectSample(stab.push(s(input.0, input.1, input.2), time: input.3), output.0, output.1, output.2)
        }
    }

    func test23_nonFiniteRawInput() {
        for level in [StabilizerLevel.light, .strong] {
            let stab = stabilizer(level, "mouse", from: s(0, 0))
            let draft = plain([(0, 0)])
            var lastOutput: Sample?
            for x in [Double.nan, 5, 10, 15, 20, 25, 30] {
                lastOutput = stab.push(s(x, 0))
                if let lastOutput { _ = extendStroke(draft, lastOutput) }
            }
            if level == .light {
                XCTAssertEqual(lastOutput?.x.isFinite, true)
                XCTAssertEqual(lastOutput?.y.isFinite, true)
            }
            XCTAssertTrue(draft.points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
            _ = stabilizeEnd(draft, stab, nil)
            XCTAssertTrue(draft.points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        }
    }

    // MARK: - Catch-up curve

    func test24_straightOn() {
        expectSamples(catchUp(c: (4, 0)), [(1.75, 0), (2.5, 0), (3.25, 0), (4, 0)])
    }

    func test25_rightAngle() {
        expectSamples(catchUp(c: (1, 3)), [(2.125, 0.1875), (2.5, 0.75), (2.125, 1.6875), (1, 3)])
    }

    func test26_gentleTurn() {
        let expected: [XY] = [
            (1.84693878, 0.0612244898), (2.60204082, 0.244897959), (3.26530612, 0.551020408),
            (3.83673469, 0.979591837), (4.31632653, 1.53061224), (4.70408163, 2.20408163), (5, 3),
        ]
        expectSamples(catchUp(c: (5, 3)), expected)
        expectSamples(catchUp(a: (-99, 0), c: (5, 3)), expected)
    }

    func test27_doublingBackAtAnAngle() {
        expectSamples(catchUp(c: (-3, 3)), [
            (1.68367347, 0.0612244898), (1.94897959, 0.244897959), (1.79591837, 0.551020408),
            (1.2244898, 0.979591837), (0.234693878, 1.53061224), (-1.17346939, 2.20408163), (-3, 3),
        ])
    }

    func test28_straightBack() {
        expectSamples(catchUp(b: (2, 0), c: (0, 0)), [(2.22222222, 0), (1.55555556, 0), (0, 0)])
    }

    func test29_cappedControlDistanceAndDiagonalDirection() {
        expectSamples(catchUp(c: (2, 3)), [
            (2.05192885, 0.12), (2.67789328, 0.48), (2.87789328, 1.08), (2.65192885, 1.92), (2, 3),
        ])
        expectSamples(catchUp(b: (3, 4), c: (3, 7)), [
            (3.421875, 4.75), (3.5625, 5.5), (3.421875, 6.25), (3, 7),
        ])
    }

    func test30_sampleCount() {
        XCTAssertEqual(catchUp(c: (1.5, 0)).count, 1)
        XCTAssertEqual(catchUp(c: (1.75, 0)).count, 1)
        expectSamples(catchUp(c: (1.76, 0)), [(1.38, 0), (1.76, 0)])
        expectSamples(catchUp(c: (12.25, 0)), (1...15).map { (1 + 0.75 * Double($0), 0) })
        expectSamples(catchUp(c: (101, 0)), (1...16).map { (1 + 6.25 * Double($0), 0) })
    }

    func test31_degenerateDirection() {
        let directions: [XY?] = [nil, (1, 0), (1 - 1e-10, 0)]
        for a in directions {
            expectSamples(catchUp(a: a, c: (5, 3)), [(5, 3)])
        }
        let withPressure = catchUp(a: nil, c: (5, 3), pressure: 0.9, from: 0.1)
        XCTAssertEqual(withPressure.count, 1)
        expectSample(withPressure.first, 5, 3, 0.9)
        XCTAssertEqual(catchUp(b: (1e-8, 0), c: (0, 3)).count, 4)
    }

    func test32_degenerateChord() {
        let directions: [XY?] = [nil, (0, 0)]
        for a in directions {
            XCTAssertTrue(catchUp(a: a, c: (1, 0)).isEmpty)
            XCTAssertTrue(catchUp(a: a, c: (1 + 1e-10, 0)).isEmpty)
            XCTAssertTrue(catchUp(a: a, c: (.nan, 2)).isEmpty)
            XCTAssertTrue(catchUp(a: a, c: (.infinity, 0)).isEmpty)
            XCTAssertTrue(catchUp(a: a, b: (.nan, 0), c: (4, 0)).isEmpty)
        }
    }

    func test33_pressure() {
        func expectPressures(_ samples: [Sample], _ expected: [Double],
                             file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(samples.count, expected.count, file: file, line: line)
            for (sample, want) in zip(samples, expected) {
                XCTAssertEqual(sample.pressure ?? .nan, want, accuracy: tolerance, file: file, line: line)
            }
        }
        expectPressures(catchUp(c: (4, 0), pressure: 1.0, from: 0.2), [0.4, 0.6, 0.8, 1.0])
        expectPressures(catchUp(c: (4, 0), pressure: 0.7), [0.7, 0.7, 0.7, 0.7])
        let none = catchUp(c: (4, 0), from: 0.7)
        XCTAssertEqual(none.count, 4)
        XCTAssertTrue(none.allSatisfy { $0.pressure == nil })
        expectPressures(catchUp(c: (21, 0), pressure: 0.9, from: 0.1), (1...16).map { 0.1 + 0.05 * Double($0) })
    }

    // MARK: - Adding a sample

    func test34_rejectsNonFinite() {
        let pen = pressured([(0, 0, 0.8)])
        for sample in [s(.nan, 1, 0.5), s(1, .infinity, 0.5), s(-.infinity, 1, 0.5),
                       s(1, 1, .nan), s(1, 1, .infinity)] {
            expectUntouched(pen, sample)
        }
        let mouse = plain([(0, 0)])
        for sample in [s(.nan, 4), s(4, 4, .nan), s(4, 4, .infinity)] {
            expectUntouched(mouse, sample)
        }
    }

    func test35_pressureRules() {
        let pen = pressured([(0, 0, 0.8)])
        for sample in [s(10, 0), s(10, 0, 0), s(10, 0, -0.0), s(0.1, 0)] {
            expectUntouched(pen, sample)
        }
        let mouse = plain([(0, 0)])
        expectPoints(appended(to: mouse, s(10, 0)), [(10, 0, -1)])
        expectPoints(appended(to: mouse, s(20, 0, 0)), [(20, 0, -1)])
        expectPoints(appended(to: mouse, s(30, 0, 0.9)), [(30, 0, -1)])
        expectPoints(appended(to: plain([(0, 0)]), s(100, 0, 0.9)), [(100, 0, -1)])
    }

    func test36_minimumMotion() {
        let draft = plain([(0, 0)])
        for sample in [s(0, 0), s(0.29, 0), s(0.2, 0.2)] {
            expectUntouched(draft, sample)
        }
        XCTAssertTrue(extendStroke(draft, s(0.3, 0)))
        XCTAssertTrue(extendStroke(plain([(0, 0)]), s(0.22, 0.22)))
        XCTAssertTrue(extendStroke(plain([(10, 0)]), s(10.3, 0)))
    }

    func test37_distanceFromLastStoredPoint() {
        let draft = plain([(0, 0)])
        let results = [0.2, 0.4, 0.6, 0.8].map { extendStroke(draft, s($0, 0)) }
        XCTAssertEqual(results, [false, true, false, true])
        expectPoints(draft.points, [(0, 0, -1), (0.4, 0, -1), (0.8, 0, -1)])
    }

    func test38_firstPointThickens() {
        let draft = pressured([(0, 0, 0.4)])
        let steps: [(Sample, Double)] = [
            (s(0.1, 0, 0.9), 1.8), (s(0, 0, 0.5), 1.8), (s(0.2, 0, 0.95), 1.9),
            (s(0, 0.29, 0.3), 1.9), (s(0, 0, 1), 2),
        ]
        for (sample, width) in steps {
            XCTAssertFalse(extendStroke(draft, sample))
            expectPoints(draft.points, [(0, 0, width)])
        }
    }

    func test39_noThickeningOtherwise() {
        expectUntouched(pressured([(0, 0, 0.4), (5, 0, 0.4)]), s(5.1, 0, 0.9))
        expectUntouched(plain([(0, 0)]), s(0.1, 0, 0.9))
    }

    func test40_emptyStroke() {
        let pen = pressured([])
        XCTAssertTrue(extendStroke(pen, s(3, 4, 0.5)))
        expectPoints(pen.points, [(3, 4, 1)])
        let mouse = plain([])
        XCTAssertTrue(extendStroke(mouse, s(3, 4)))
        expectPoints(mouse.points, [(3, 4, -1)])
    }

    func test41_thresholdOfTheWidthJump() {
        func from(_ width: Double) -> StrokeDraft { pressured([(0, 0, width)], width: 1) }
        XCTAssertEqual(appended(to: from(0.3), s(5, 0, 0.59)).count, 1)
        XCTAssertEqual(appended(to: from(0.3), s(5, 0, 0.6)).count, 1)
        expectPoints(appended(to: from(0.3), s(5, 0, 0.61)), [(2.5, 0, 0.61), (5, 0, 0.61)])
        expectPoints(appended(to: from(0.61), s(5, 0, 0.3)), [(2.5, 0, 0.3), (5, 0, 0.3)])
    }

    func test42_widthsRunOneStepAhead() {
        let draft = pressured([(0, 0, 2)], width: 10)
        expectPoints(appended(to: draft, s(10, 0, 0.29)), [
            (3.33333333, 0, 2.6), (6.66666667, 0, 2.9), (10, 0, 2.9),
        ])
    }

    func test43_fallingWidth2D() {
        expectPoints(appended(to: pressured([(0, 0, 1.6)]), s(8, 4, 0.45)), [
            (2.66666667, 1.33333333, 1.13333333), (5.33333333, 2.66666667, 0.9), (8, 4, 0.9),
        ])
        let draft = pressured([(0, 0, 0.4), (4, 0, 0.4)])
        expectPoints(appended(to: draft, s(4, 8, 0.55)), [
            (4, 2.66666667, 0.866666667), (4, 5.33333333, 1.1), (4, 8, 1.1),
        ])
        expectPoints(draft.points.prefix(2), [(0, 0, 0.4), (4, 0, 0.4)])
    }

    func test44_lengthBound() {
        func thin() -> StrokeDraft { pressured([(0, 0, 1)], width: 10) }
        expectPoints(appended(to: thin(), s(1, 0, 0.5)), [
            (0.333333333, 0, 3.66666667), (0.666666667, 0, 5), (1, 0, 5),
        ])
        expectPoints(appended(to: thin(), s(0.65, 0, 0.5)), [(0.325, 0, 5), (0.65, 0, 5)])
        expectPoints(appended(to: thin(), s(0.5, 0, 0.5)), [(0.5, 0, 5)])
        expectPoints(appended(to: pressured([(0, 0, 5)], width: 10), s(0, 1.3, 0.1)), [
            (0, 0.325, 3), (0, 0.65, 2), (0, 0.975, 1), (0, 1.3, 1),
        ])
    }

    func test45_noOtherCap() {
        let long = pressured([(0, 0, 1)], width: 100)
        XCTAssertTrue(extendStroke(long, s(1000, 0, 1)))
        XCTAssertEqual(long.points.count, 331)
        expectPoints([long.points[1]], [(3.03030303, 0, 1.6)])
        expectPoints([long.points[long.points.count - 2]], [(996.969697, 0, 100)])
        expectPoints(appended(to: pressured([(0, 0, 1)], width: 10), s(1_000_000, 0, 0.195)), [
            (250_000, 0, 1.475), (500_000, 0, 1.7125), (750_000, 0, 1.95), (1_000_000, 0, 1.95),
        ])
    }

    func test46_pressureAboveOneAndZeroWidth() {
        expectPoints(appended(to: pressured([(0, 0, 2.6)]), s(10, 0, 1.35)), [(10, 0, 2.7)])
        expectPoints(appended(to: pressured([(0, 0, 0)], width: 0), s(10, 0, 0.5)), [(10, 0, 0)])
    }

    // MARK: - Finishing step

    private func freshLight() -> Stabilizer { stabilizer(.light, "mouse", from: s(0, 0)) }

    /// Runs the finishing step and checks the return value and the points gained.
    private func expectFinish(
        _ draft: StrokeDraft, _ stab: Stabilizer, _ release: Sample?, adds expected: [XYZ],
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let before = draft.points.count
        XCTAssertEqual(stabilizeEnd(draft, stab, release), expected.count, "return", file: file, line: line)
        expectPoints(draft.points.dropFirst(before), expected, file: file, line: line)
    }

    private func fed(_ input: String, from first: Sample, _ sample: Sample) -> Stabilizer {
        let stab = stabilizer(.light, input, from: first)
        _ = stab.push(sample)
        return stab
    }

    func test47_landsUnderTheMinimumMotion() {
        let draft = pressured([(0, 0, 0.8), (5, 0, 0.8)])
        let stab = fed("mouse", from: s(0, 0, 0.4), s(5, 0, 0.4))
        expectFinish(draft, stab, s(5.1, 0, 0.5), adds: [(5.1, 0, 1)])
        XCTAssertEqual(draft.points.last?.x, 5.1)
    }

    func test48_alreadyThere() {
        let draft = pressured([(0, 0, 0.8), (5, 0, 0.8)])
        let before = draft.points
        XCTAssertEqual(stabilizeEnd(draft, freshLight(), s(5, 0, 0.9)), 0)
        XCTAssertEqual(draft.points, before)
        expectFinish(draft, freshLight(), s(5 + 1e-10, 0, 0.9), adds: [(5.0000000001, 0, 1.8)])
        XCTAssertEqual(draft.points.last?.x, 5 + 1e-10)
    }

    func test49_emptyStroke() {
        let draft = pressured([])
        XCTAssertEqual(stabilizeEnd(draft, freshLight(), s(5, 0, 0.5)), 0)
        XCTAssertTrue(draft.points.isEmpty)
    }

    func test50_lonePoint() {
        let thick = pressured([(0, 0, 0.4)])
        XCTAssertEqual(stabilizeEnd(thick, stabilizer(.light, "pen", from: s(0, 0, 0.2)), s(0.1, 0, 0.9)), 1)
        expectPoints(thick.points, [(0, 0, 1.8), (0.1, 0, 1.8)])
        let moved = pressured([(0, 0, 0.4)])
        _ = stabilizeEnd(moved, stabilizer(.light, "pen", from: s(0, 0, 0.2)), s(10, 0, 0.2))
        expectPoints(moved.points, [(0, 0, 0.4), (10, 0, 0.4)])
    }

    func test51_zeroReleasePressure() {
        let draft = pressured([(0, 0, 0.8), (2, 0, 0.8)])
        let stab = fed("mouse", from: s(0, 0, 0.4), s(8, 0, 0.5))
        expectFinish(draft, stab, s(5, 0, 0), adds: [
            (2.75, 0, 0.88), (3.5, 0, 0.92), (4.25, 0, 0.96), (5, 0, 1),
        ])
    }

    func test52_noReleaseSample() {
        let draft = pressured([(0, 0, 0.8), (2, 0, 0.8)])
        let stab = fed("mouse", from: s(0, 0, 0.4), s(5, 0, 0.4))
        expectFinish(draft, stab, nil, adds: [(2.75, 0, 0.8), (3.5, 0, 0.8), (4.25, 0, 0.8), (5, 0, 0.8)])
    }

    func test53_releaseWithoutPressureOnAPressureStroke() {
        let draft = pressured([(0, 0, 0.8), (5, 0, 0.8)])
        expectFinish(draft, freshLight(), s(9, 0), adds: [(9, 0, 0.8)])
    }

    func test54_plainStroke() {
        let draft = plain([(0, 0), (2, 0)])
        expectFinish(draft, freshLight(), s(5, 0, 0.9), adds: [
            (2.75, 0, -1), (3.5, 0, -1), (4.25, 0, -1), (5, 0, -1),
        ])
    }

    func test55_catchUpPointSwallowedByTheMinimumMotion() {
        expectFinish(plain([(0, 0), (2, 0)]), freshLight(), s(1, 0), adds: [(1, 0, -1)])
    }

    func test56_allPressuresZero() {
        let draft = pressured([(0, 0, 0)])
        let stab = stabilizer(.light, "pen", from: s(0, 0, 0))
        expectFinish(draft, stab, s(5, 0, 0), adds: [(5, 0, 0)])
    }

    func test57_widthJumpRuleAppliesDuringCatchUp() {
        let draft = pressured([(0, 0, 4), (4, 0, 4)], width: 10)
        let stab = stabilizer(.light, "pen", from: s(0, 0, 0.4))
        expectFinish(draft, stab, s(4.7, 0, 1.0), adds: [(4.35, 0, 10), (4.7, 0, 10)])
    }

    // MARK: - Whole strokes

    private struct WholeStroke {
        var outputs: [Sample]
        var stored: [StrokePoint]
        var added: [StrokePoint]
        var returned: Int
    }

    private func wholeStroke(_ level: StabilizerLevel, pen: Bool) -> WholeStroke {
        let positions: [XY] = [(13, 10), (16, 10), (19, 11), (21, 13), (22, 16)]
        let pressures = [0.5, 0.6, 0.6, 0.7, 0.7]
        let first = s(10, 10, pen ? 0.5 : nil)
        let draft = beginStroke(.pen, color: black, width: 2, sample: first)
        XCTAssertEqual(draft.hasPressure, pen)
        let stab = stabilizer(level, pen ? "pen" : "mouse", from: first, at: 0)
        var outputs: [Sample] = []
        for (index, position) in positions.enumerated() {
            let raw = s(position.0, position.1, pen ? pressures[index] : nil)
            guard let output = stab.push(raw, time: 4 * Double(index + 1)) else {
                XCTFail("sample skipped")
                continue
            }
            outputs.append(output)
            _ = extendStroke(draft, output)
        }
        let stored = draft.points
        let returned = stabilizeEnd(draft, stab, s(22, 17, pen ? 0 : nil))
        XCTAssertEqual(Array(draft.points.prefix(stored.count)), stored)
        return WholeStroke(outputs: outputs, stored: stored,
                           added: Array(draft.points.dropFirst(stored.count)), returned: returned)
    }

    func test58_wholeStrokeLightPen() {
        let result = wholeStroke(.light, pen: true)
        let smoothed: [XYZ] = [
            (11, 10, 0.5), (13, 10, 0.533333333), (16, 10.3333333, 0.566666667),
            (18.6666667, 11.3333333, 0.633333333), (20.6666667, 13.3333333, 0.666666667),
        ]
        XCTAssertEqual(result.outputs.count, smoothed.count)
        for (output, want) in zip(result.outputs, smoothed) {
            expectSample(output, want.0, want.1, want.2)
        }
        expectPoints(result.stored, [
            (10, 10, 1), (11, 10, 1), (13, 10, 1.06666667), (16, 10.3333333, 1.13333333),
            (18.6666667, 11.3333333, 1.26666667), (20.6666667, 13.3333333, 1.33333333),
        ])
        XCTAssertEqual(result.returned, 6)
        expectPoints(result.added, [
            (21.1265432, 13.8580247, 1.34444444), (21.491358, 14.417284, 1.35555556),
            (21.7611111, 15.0111111, 1.36666667), (21.9358025, 15.6395062, 1.37777778),
            (22.0154321, 16.3024691, 1.38888889), (22, 17, 1.4),
        ])
    }

    func test59_wholeStrokeStrongPen() {
        let result = wholeStroke(.strong, pen: true)
        expectSample(result.outputs.first, 10.2, 10, 0.5)
        expectPoints(result.stored, [
            (10, 10, 1), (10.7466667, 10, 1.04), (11.7502222, 10.0666667, 1.08),
            (13.2294519, 10.3155556, 1.16), (15.1375565, 10.898963, 1.24),
        ])
        XCTAssertEqual(result.returned, 13)
        guard result.added.count == 13 else { return XCTFail("added \(result.added.count)") }
        expectPoints([result.added[0], result.added[6], result.added[11], result.added[12]], [
            (15.8641186, 11.1447964, 1.25230769), (19.5281046, 13.4019667, 1.32615385),
            (21.6708015, 16.3072123, 1.38769231), (22, 17, 1.4),
        ])
    }

    func test60_wholeStrokeStrongMouse() {
        let result = wholeStroke(.strong, pen: false)
        expectPoints(result.stored, [
            (10, 10, -1), (10.4604167, 10, -1), (11.0656597, 10.0416667, -1),
            (11.9414126, 10.1951389, -1), (13.0487243, 10.5503588, -1),
        ])
        XCTAssertEqual(result.returned, 15)
        guard let first = result.added.first, let last = result.added.last else { return XCTFail("nothing added") }
        expectPoints([first], [(13.7757755, 10.7994959, -1)])
        XCTAssertEqual(last.x, 22)
        XCTAssertEqual(last.y, 17)
    }

    func test61_appendOnlyProperty() {
        func raw(_ i: Int) -> Sample {
            s(10 + 1.5 * Double(i), 50 + 20 * sin(Double(i) / 5), 0.3 + 0.08 * Double(i % 7))
        }
        func expectKept(_ before: [StrokePoint], _ after: [StrokePoint],
                        file: StaticString = #filePath, line: UInt = #line) {
            guard after.count >= before.count else { return XCTFail("points removed", file: file, line: line) }
            if before.count == 1 {
                XCTAssertEqual(after[0].x, before[0].x, file: file, line: line)
                XCTAssertEqual(after[0].y, before[0].y, file: file, line: line)
            } else {
                XCTAssertEqual(Array(after.prefix(before.count)), before, file: file, line: line)
            }
        }
        let release = s(131.25, 44.5, 0)
        for level in [StabilizerLevel.light, .strong] {
            let draft = beginStroke(.pen, color: black, width: 2, sample: raw(0))
            var time = 1000.0
            let stab = stabilizer(level, "pen", from: raw(0), at: time)
            for i in 1..<80 {
                time += (i / 9) % 2 == 0 ? 4.17 : 16.7
                let output = stab.push(raw(i), time: time)!
                let before = draft.points
                let stored = extendStroke(draft, output)
                XCTAssertEqual(stored, draft.points.count > before.count)
                expectKept(before, draft.points)
            }
            let before = draft.points
            let returned = stabilizeEnd(draft, stab, release)
            XCTAssertEqual(returned, draft.points.count - before.count)
            expectKept(before, draft.points)
            XCTAssertEqual(draft.points.last?.x, release.x)
            XCTAssertEqual(draft.points.last?.y, release.y)
        }
    }

    // MARK: - Further edge cases (spec section 5)

    func testEdge_capacityBelowOneActsAsOne() {
        let stab = Stabilizer(config: StabilizerConfig(buffer: 0), first: s(0, 0))
        expectSample(stab.push(s(4, 2)), 4, 2, nil)
    }

    func testEdge_hugeFiniteDistanceDoesNotOverflow() {
        let draft = pressured([(0, 0, 1)], width: 10)
        XCTAssertTrue(extendStroke(draft, s(1e300, 0, 0.5)))
        XCTAssertEqual(draft.points.count, 15) // ceil(4 / 0.3) = 14 new points
        XCTAssertEqual(draft.points.last?.x, 1e300)
    }

    func testEdge_overflowedDistanceStoresOnlyFinitePoints() {
        let draft = pressured([(-1e308, 0, 1)], width: 10)
        XCTAssertTrue(extendStroke(draft, s(1e308, 0, 0.5)))
        XCTAssertEqual(draft.points.count, 2)
        XCTAssertTrue(draft.points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    }

    func testEdge_rampEndsExactlyOnTheSample() {
        let draft = pressured([(0.1, 0.7, 1)], width: 10)
        XCTAssertTrue(extendStroke(draft, s(7.3, 9.9, 0.55)))
        XCTAssertEqual(draft.points.last, pt(7.3, 9.9, 0.55 * 10))
    }
}
