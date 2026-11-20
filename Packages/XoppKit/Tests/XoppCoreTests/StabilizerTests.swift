import XCTest
@testable import XoppCore

/// Port of `ink/stabilizer.test.ts`, including the scratch-out that calls `isSquiggle`.
final class StabilizerTests: XCTestCase {
    private let blue = Rgba(r: 0, g: 0, b: 255)

    func testStoredSettingDefaultsToLight() {
        XCTAssertEqual(storedStabilizer(""), .light)
        XCTAssertEqual(storedStabilizer("off"), .off)
        XCTAssertEqual(storedStabilizer("strong"), .strong)
        XCTAssertEqual(storedStabilizer("nonsense"), .light)
        XCTAssertNil(stabilizerConfig(.off, pointerType: "pen"))
        XCTAssertEqual(stabilizerConfig(.light, pointerType: "pen")?.buffer, 3)
        XCTAssertEqual(stabilizerConfig(.light, pointerType: "mouse")?.buffer, 5)
    }

    func testOnlyAppends() {
        for level in [StabilizerLevel.light, .strong] {
            let samples = (0..<80).map { i in
                Sample(
                    x: 10 + Double(i) * 1.5,
                    y: 50 + sin(Double(i) / 5) * 20,
                    pressure: 0.3 + Double(i % 7) * 0.08
                )
            }
            let drawn = draw(level, pointerType: "pen", samples: samples)
            for snap in drawn.snapshots {
                for index in 1..<snap.count {
                    XCTAssertEqual(drawn.draft.points[index], snap[index])
                }
            }
        }
    }

    func testSmoothsZigzagNoiseOnAStraightLine() {
        let stroke = draw(.light, pointerType: "mouse", samples: noisyLine(60)).stroke
        let inner = stroke.points.dropFirst(6).dropLast(6)
        let worst = inner.map { abs($0.y - 50) }.max() ?? 0
        XCTAssertLessThanOrEqual(worst, 0.15)
        let raw = draw(.off, pointerType: "mouse", samples: noisyLine(60)).stroke.points.dropFirst(6).dropLast(6)
        expectClose(raw.map { abs($0.y - 50) }.max() ?? 0, 0.4, digits: 5)
    }

    func testConvergesToTheReleasePoint() {
        for level in [StabilizerLevel.light, .strong] {
            let samples = noisyLine(40, step: 2).map { Sample(x: $0.x, y: $0.y, pressure: 0.5) }
            let release = Sample(x: 95.25, y: 61.5, pressure: 0)
            let stroke = draw(level, pointerType: "pen", samples: samples, release: release).stroke
            let last = stroke.points[stroke.points.count - 1]
            XCTAssertEqual(last.x, release.x)
            XCTAssertEqual(last.y, release.y)
        }
    }

    func testLandsOnTheReleasePointUnderTheMotionThreshold() {
        let samples = noisyLine(20)
        let tail = samples[samples.count - 1]
        let stroke = draw(
            .light,
            pointerType: "mouse",
            samples: samples,
            release: Sample(x: tail.x + 0.1, y: tail.y, pressure: nil)
        ).stroke
        expectClose(stroke.points[stroke.points.count - 1].x, tail.x + 0.1, digits: 9)
    }

    func testKeepsOneSampleTimePerStoredPoint() {
        for level in [StabilizerLevel.off, .light, .strong] {
            let samples = noisyLine(50).enumerated().map { index, sample in
                Sample(x: sample.x, y: sample.y, pressure: index % 2 == 1 ? 0.2 : 0.9)
            }
            let drawn = draw(level, pointerType: "pen", samples: samples)
            XCTAssertEqual(drawn.times.count, drawn.stroke.points.count)
            for index in 1..<drawn.times.count {
                XCTAssertGreaterThan(drawn.times[index], drawn.times[index - 1])
            }
        }
    }

    func testIgnoresZeroPressureSamples() throws {
        let stab = try XCTUnwrap(makeStabilizer(.light, pointerType: "pen", first: Sample(x: 0, y: 0, pressure: 0.5)))
        XCTAssertNil(stab.push(Sample(x: 5, y: 0, pressure: 0)))
        XCTAssertEqual(stab.raw, Sample(x: 0, y: 0, pressure: 0.5))
    }

    func testOffStoresExactlyTheRawSamples() {
        let samples = noisyLine(30)
        let off = draw(.off, pointerType: "mouse", samples: samples).stroke
        let plain = beginStroke(.pen, color: blue, width: 1.41, sample: samples[0])
        for sample in samples.dropFirst() { _ = extendStroke(plain, sample) }
        XCTAssertEqual(off, finishStroke(plain, samples[samples.count - 1]))
    }

    func testTrailsThePenWhileDrawing() throws {
        let stab = try XCTUnwrap(makeStabilizer(.light, pointerType: "mouse", first: Sample(x: 0, y: 0, pressure: nil)))
        var out: Sample?
        for i in 1...10 {
            out = stab.push(Sample(x: Double(i) * 2, y: 0, pressure: nil))
        }
        XCTAssertLessThan(try XCTUnwrap(out).x, 20)
        XCTAssertEqual(stab.raw.x, 20)
    }

    func testLightOnAStylusAveragesAboutTenMilliseconds() throws {
        XCTAssertEqual(stabilizerConfig(.light, pointerType: "pen")?.windowMs, 10)
        func line(_ i: Int) -> Sample {
            Sample(x: 10 + Double(i) * 3, y: 50 + (i % 2 == 0 ? 0.4 : -0.4), pressure: 0.5)
        }
        let slow = try XCTUnwrap(makeStabilizer(.light, pointerType: "pen", first: line(0), firstTime: 1000))
        for i in 1...20 {
            XCTAssertEqual(slow.push(line(i), time: 1000 + Double(i) * 16.7), line(i))
        }
        let fast = try XCTUnwrap(makeStabilizer(.light, pointerType: "pen", first: line(0), firstTime: 1000))
        for i in 1...20 {
            let out = try XCTUnwrap(fast.push(line(i), time: 1000 + Double(i) * 4.17))
            if i >= 3 {
                expectClose(out.x, line(i - 1).x)
                XCTAssertLessThan(abs(out.y - 50), 0.15)
            }
        }
        let mid = try XCTUnwrap(makeStabilizer(.light, pointerType: "pen", first: line(0), firstTime: 1000))
        _ = mid.push(line(1), time: 1008.3)
        let out = try XCTUnwrap(mid.push(line(2), time: 1016.6))
        expectClose(out.x, (line(1).x + line(2).x) / 2)
        let untimed = try XCTUnwrap(makeStabilizer(.light, pointerType: "pen", first: line(0)))
        _ = untimed.push(line(1))
        expectClose(try XCTUnwrap(untimed.push(line(2))).x, (line(0).x + line(1).x + line(2).x) / 3)
    }

    func testTimeWindowOnlyAppends() throws {
        var t = 0.0
        let samples = (0..<80).map { i in
            Sample(
                x: 10 + Double(i) * 1.5,
                y: 50 + sin(Double(i) / 5) * 20,
                pressure: 0.3 + Double(i % 7) * 0.08
            )
        }
        let draft = beginStroke(.pen, color: blue, width: 1.41, sample: samples[0])
        let stab = try XCTUnwrap(makeStabilizer(.light, pointerType: "pen", first: samples[0], firstTime: 0))
        var snapshots: [[StrokePoint]] = []
        for (index, sample) in samples.dropFirst().enumerated() {
            t += index % 10 < 5 ? 4.17 : 16.7
            guard let out = stab.push(sample, time: t) else { continue }
            snapshots.append(draft.points)
            _ = extendStroke(draft, out)
        }
        _ = stabilizeEnd(draft, stab, samples[samples.count - 1])
        for snap in snapshots {
            for index in 1..<snap.count {
                XCTAssertEqual(draft.points[index], snap[index])
            }
        }
        XCTAssertEqual(draft.points[draft.points.count - 1].x, samples[samples.count - 1].x)
    }

    func testStrongStabiliserRoundsAScratchOut() throws {
        let rawSamples = (0..<60).map { i -> Sample in
            let forward = (i / 4) % 2 == 0
            let along = forward ? i % 4 : 4 - (i % 4)
            return Sample(x: 100 + Double(along) * 3, y: 100 + Double(i) * 0.15, pressure: nil)
        }
        let raw = rawSamples.map { SquigglePoint(x: $0.x, y: $0.y) }
        let stab = try XCTUnwrap(makeStabilizer(.strong, pointerType: "mouse", first: rawSamples[0]))
        let draft = beginStroke(.pen, color: blue, width: 1, sample: rawSamples[0])
        for sample in rawSamples.dropFirst() {
            _ = extendStroke(draft, try XCTUnwrap(stab.push(sample)))
        }
        XCTAssertTrue(isSquiggle(raw))
        XCTAssertFalse(isSquiggle(draft.points.map { SquigglePoint(x: $0.x, y: $0.y) }))
    }

    func testCatchUpIgnoresANonFiniteRelease() {
        let stab = Stabilizer(config: StabilizerConfig(buffer: 3), first: Sample(x: 0, y: 0, pressure: nil))
        let samples = stab.catchUp(
            a: StrokePoint(x: 0, y: 0, z: -1),
            b: StrokePoint(x: 1, y: 0, z: -1),
            end: Sample(x: .nan, y: 2, pressure: nil),
            fromPressure: nil
        )
        XCTAssertTrue(samples.isEmpty)
        let infinite = stab.catchUp(
            a: nil,
            b: StrokePoint(x: 1, y: 0, z: -1),
            end: Sample(x: .infinity, y: 0, pressure: nil),
            fromPressure: nil
        )
        XCTAssertTrue(infinite.isEmpty)
    }

    private struct Drawn {
        var draft: StrokeDraft
        var stroke: Stroke
        var times: [Double]
        var snapshots: [[StrokePoint]]
    }

    private func draw(
        _ level: StabilizerLevel,
        pointerType: String,
        samples: [Sample],
        release: Sample? = nil
    ) -> Drawn {
        let release = release ?? samples[samples.count - 1]
        let first = samples[0]
        let draft = beginStroke(.pen, color: blue, width: 1.41, sample: first)
        let stab = makeStabilizer(level, pointerType: pointerType, first: first)
        var times = [0.0]
        var snapshots: [[StrokePoint]] = []
        var t = 0.0
        for sample in samples.dropFirst() {
            t += 8
            let smoothed: Sample?
            if let stab {
                smoothed = stab.push(sample)
            } else {
                smoothed = sample
            }
            guard let smoothed else { continue }
            let before = draft.points.count
            snapshots.append(draft.points)
            _ = extendStroke(draft, smoothed)
            if draft.points.count > before {
                for index in before..<draft.points.count {
                    times.append(t + Double(index) * 0.001)
                }
            }
        }
        let added = stab.map { stabilizeEnd(draft, $0, release) } ?? 0
        for index in 0..<added {
            times.append(t + 100 + Double(index))
        }
        let stroke = finishStroke(draft, release)
        while times.count < stroke.points.count {
            times.append(t + 200 + Double(times.count))
        }
        return Drawn(draft: draft, stroke: stroke, times: times, snapshots: snapshots)
    }

    private func noisyLine(_ count: Int, step: Double = 1.2) -> [Sample] {
        (0..<count).map { i in
            Sample(x: 10 + Double(i) * step, y: 50 + (i % 2 == 0 ? 0.4 : -0.4), pressure: nil)
        }
    }
}
