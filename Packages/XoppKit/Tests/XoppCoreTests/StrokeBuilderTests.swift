import XCTest
@testable import XoppCore

/// Port of `ink/strokeInput.test.ts`. Parsing a node back (`parseStroke`) is M2a;
/// these tests check the model and the node the parser would read.
final class StrokeBuilderTests: XCTestCase {
    private let blue = Rgba(r: 51, g: 51, b: 204)

    func testFormatXoppNumberMatchesToolWidthsAndCoordinates() {
        XCTAssertEqual(formatXoppNumber(0), "0")
        XCTAssertEqual(formatXoppNumber(0.85), "0.85")
        XCTAssertEqual(formatXoppNumber(1.41), "1.41")
        XCTAssertEqual(formatXoppNumber(2.26), "2.26")
        XCTAssertEqual(formatXoppNumber(8.5), "8.5")
        XCTAssertEqual(formatXoppNumber(19.84), "19.84")
        XCTAssertEqual(formatXoppNumber(12), "12")
        XCTAssertEqual(formatXoppNumber(0.425), "0.425")
        XCTAssertEqual(formatXoppNumber(-1), "-1")
        XCTAssertEqual(formatXoppNumber(1e-5), "1e-05")
        XCTAssertEqual(formatXoppNumber(110.222815), "110.22281")
        XCTAssertEqual(formatXoppNumber(100.015625), "100.01562")
        XCTAssertEqual(formatXoppNumber(99999999.6), "1e+08")
    }

    func testExtendStrokeRejectsNonFiniteSamples() {
        let draft = beginStroke(.pen, color: blue, width: 2, sample: Sample(x: 0, y: 0, pressure: 0.4))
        XCTAssertFalse(extendStroke(draft, Sample(x: .nan, y: 1, pressure: 0.5)))
        XCTAssertFalse(extendStroke(draft, Sample(x: 1, y: .infinity, pressure: 0.5)))
        XCTAssertFalse(extendStroke(draft, Sample(x: 1, y: 1, pressure: .nan)))
        XCTAssertEqual(draft.points.count, 1)
        let plain = beginStroke(.pen, color: blue, width: 2, sample: Sample(x: 0, y: 0, pressure: nil))
        XCTAssertFalse(extendStroke(plain, Sample(x: .nan, y: 4, pressure: nil)))
        XCTAssertEqual(plain.points.count, 1)
    }

    func testCustomDashUsesADot() {
        XCTAssertEqual(formatLineStyle([6, 3]), "dash")
        XCTAssertEqual(formatLineStyle([1.5, 2.25]), "cust: 1.50 2.25")
    }

    func testIgnoresMousePressureAndSavesASingleWidth() {
        XCTAssertNil(samplePressure(pointerType: "mouse", pressure: 0.5))
        XCTAssertNil(samplePressure(pointerType: "touch", pressure: 0.4))
        XCTAssertEqual(samplePressure(pointerType: "pen", pressure: 0.4), 0.4)
        let draft = beginStroke(.pen, color: blue, width: 1.41, sample: Sample(x: 10, y: 20, pressure: nil))
        _ = extendStroke(draft, Sample(x: 40, y: 20, pressure: nil))
        _ = extendStroke(draft, Sample(x: 40.1, y: 20, pressure: nil))
        let stroke = finishStroke(draft, nil)
        XCTAssertEqual(stroke.points.map(\.z), [noPressure, noPressure])
        XCTAssertEqual(formatStrokeWidth(stroke), "1.41")
        let node = strokeToNode(stroke)
        XCTAssertEqual(node.attrs.map(\.name), ["tool", "color", "width", "capStyle"])
        XCTAssertEqual(node.value(forAttribute: "width"), "1.41")
        XCTAssertEqual(node.value(forAttribute: "color"), "#3333ccff")
        XCTAssertEqual(textOf(node), "10 20 40 20")
    }

    func testStoresPenPressureAsPerPointWidthsAndDropsTheLast() {
        let draft = beginStroke(.pen, color: blue, width: 2, sample: Sample(x: 0, y: 0, pressure: 0.4))
        XCTAssertFalse(extendStroke(draft, Sample(x: 10, y: 0, pressure: 0)))
        _ = extendStroke(draft, Sample(x: 10, y: 0, pressure: 0.5))
        _ = extendStroke(draft, Sample(x: 20, y: 0, pressure: 0.55))
        let stroke = finishStroke(draft, Sample(x: 20, y: 0, pressure: 0))
        XCTAssertEqual(stroke.points.map(\.z), [0.8, 1, noPressure])
        XCTAssertEqual(formatStrokeWidth(stroke), "2 0.8 1")
        let node = strokeToNode(stroke)
        XCTAssertEqual(node.attrs.map(\.name), ["tool", "color", "width", "capStyle"])
        XCTAssertEqual(node.value(forAttribute: "width"), "2 0.8 1")
        XCTAssertEqual(textOf(node), "0 0 10 0 20 0")
    }

    func testThickensTheFirstPointWhenThePenPressesHarderBeforeItMoves() {
        let draft = beginStroke(.pen, color: blue, width: 2, sample: Sample(x: 0, y: 0, pressure: 0.2))
        XCTAssertFalse(extendStroke(draft, Sample(x: 0.1, y: 0, pressure: 0.9)))
        XCTAssertEqual(draft.points.count, 1)
        expectClose(draft.points[0].z, 1.8)
    }

    func testSubdividesAPressureJump() {
        let draft = beginStroke(.pen, color: blue, width: 10, sample: Sample(x: 0, y: 0, pressure: 0.2))
        _ = extendStroke(draft, Sample(x: 10, y: 0, pressure: 0.29))
        let stroke = finishStroke(draft, nil)
        XCTAssertEqual(stroke.points.count, 4)
        expectClose(stroke.points[0].z, 2)
        expectClose(stroke.points[1].x, 10.0 / 3)
        expectClose(stroke.points[1].z, 2.6)
        expectClose(stroke.points[2].x, 20.0 / 3)
        expectClose(stroke.points[2].z, 2.9)
        XCTAssertEqual(stroke.points[3].x, 10)
        XCTAssertEqual(stroke.points[3].z, noPressure)
        let node = strokeToNode(stroke)
        XCTAssertEqual(node.attrs.map(\.name), ["tool", "color", "width", "capStyle"])
        XCTAssertTrue(node.value(forAttribute: "width")?.contains(" ") == true)
    }

    func testTapBecomesATwoPointDotAndPreviewDoesNotKeepPredictedPoints() {
        let draft = beginStroke(.pen, color: blue, width: 2, sample: Sample(x: 5, y: 6, pressure: 0.25))
        let preview = previewStroke(draft, predicted: [Sample(x: 20, y: 6, pressure: 0.5)])
        XCTAssertGreaterThan(preview.points.count, 1)
        XCTAssertEqual(draft.points.count, 1)
        let dot = finishStroke(draft, Sample(x: 5, y: 6, pressure: 0.25))
        XCTAssertEqual(
            dot.points,
            [
                StrokePoint(x: 5, y: 6, z: 0.5),
                StrokePoint(x: 5, y: 6, z: noPressure),
            ]
        )
    }

    func testHighlighterIsNotPressureScaled() {
        let yellow = Rgba(r: 255, g: 255, b: 0)
        let draft = beginStroke(.highlighter, color: yellow, width: 8.5, sample: Sample(x: 0, y: 0, pressure: 0.9))
        _ = extendStroke(draft, Sample(x: 30, y: 4, pressure: 0.1))
        let stroke = finishStroke(draft, nil)
        XCTAssertTrue(stroke.points.allSatisfy { $0.z == noPressure })
        XCTAssertEqual(stroke.color.a, 0x7f)
        let node = strokeToNode(stroke)
        XCTAssertEqual(node.value(forAttribute: "color"), "#ffff007f")
        XCTAssertEqual(node.value(forAttribute: "width"), "8.5")
    }

    func testSampleTimeGivesStrictlyIncreasingTimes() {
        let batch = [1000.0, 1004.2, 1004.2, 1008.4]
        var last = 999.0
        var times: [Double] = []
        for stamp in batch {
            last = sampleTime(timeStamp: stamp, previous: last, now: { 5000 })
            times.append(last)
        }
        for index in 1..<times.count {
            XCTAssertGreaterThan(times[index], times[index - 1])
        }
        XCTAssertEqual(times[0], 1000)
        XCTAssertEqual(times[3], 1008.4)
    }

    func testSampleTimeFallsBackToTheClock() {
        XCTAssertEqual(sampleTime(timeStamp: nil, previous: 10, now: { 42 }), 42)
        XCTAssertEqual(sampleTime(timeStamp: 0, previous: 10, now: { 42 }), 42)
        XCTAssertEqual(sampleTime(timeStamp: .nan, previous: 50, now: { 42 }), 50.001)
    }

    func testSampleTimeDefaultIsSystemUptime() {
        let before = ProcessInfo.processInfo.systemUptime * 1000
        let sampled = sampleTime(timeStamp: nil, previous: 0)
        let after = ProcessInfo.processInfo.systemUptime * 1000
        XCTAssertGreaterThanOrEqual(sampled, before)
        XCTAssertLessThanOrEqual(sampled, after + 1)
    }

    func testStrokeBoundsAndIdentity() {
        let points = [
            StrokePoint(x: 1, y: 2, z: -1),
            StrokePoint(x: 4, y: -3, z: -1),
        ]
        let stroke = Stroke(tool: "pen", color: black, width: 1, points: points)
        let bounds = stroke.bounds
        XCTAssertEqual(bounds?.minX, 1)
        XCTAssertEqual(bounds?.minY, -3)
        XCTAssertEqual(bounds?.maxX, 4)
        XCTAssertEqual(bounds?.maxY, 2)
        XCTAssertEqual(bounds?.maxWidth, 1)
        let pressured = Stroke(
            tool: "pen",
            color: black,
            width: 1.5,
            points: [
                StrokePoint(x: 0, y: 0, z: 0.4),
                StrokePoint(x: 2, y: 1, z: 4.25),
                StrokePoint(x: 3, y: 1, z: -1),
            ]
        )
        XCTAssertEqual(pressured.bounds?.maxWidth, 4.25)
        XCTAssertEqual(stroke, stroke)
        let copy = Stroke(tool: "pen", color: black, width: 1, points: points)
        XCTAssertEqual(stroke, copy)
        XCTAssertFalse(stroke === copy)
        XCTAssertNil(Stroke(tool: "pen", color: black, width: 1, points: []).bounds)
    }

    func testFountainCurve() {
        XCTAssertEqual(fountainPressure(0), 0)
        XCTAssertEqual(fountainPressure(-1), 0)
        XCTAssertEqual(fountainPressure(.nan), 0)
        expectClose(fountainPressure(0.5), 0.45 + 0.9 * pow(0.5, 0.7), digits: 12)
        XCTAssertEqual(fountainPressure(1), 1.35)
        XCTAssertEqual(fountainPressure(5), 1.35)
        expectClose(fountainPressure(0.001), 0.45, digits: 1)
        var p = 0.01
        while p <= 1 {
            XCTAssertGreaterThanOrEqual(fountainPressure(p), fountainMin)
            XCTAssertLessThanOrEqual(fountainPressure(p), fountainMax)
            XCTAssertGreaterThanOrEqual(fountainPressure(p + 0.01), fountainPressure(p))
            p += 0.01
        }
    }

    func testSamplePressureAppliesTheCurveForAStylusOnly() throws {
        let curved = samplePressure(pointerType: "pen", pressure: 0.5, curve: .fountain)
        expectClose(try XCTUnwrap(curved), fountainPressure(0.5), digits: 12)
        XCTAssertEqual(samplePressure(pointerType: "pen", pressure: 0.5), 0.5)
        XCTAssertNil(samplePressure(pointerType: "mouse", pressure: 0.5, curve: .fountain))
        XCTAssertNil(samplePressure(pointerType: "touch", pressure: 0.5, curve: .fountain))
    }

    func testFountainStrokesSerialiseAWidthListInsideTheClamp() {
        let width = 2.0
        let draft = beginStroke(
            .pen,
            color: blue,
            width: width,
            sample: Sample(x: 0, y: 0, pressure: samplePressure(pointerType: "pen", pressure: 0.1, curve: .fountain))
        )
        for (index, pressure) in [0.2, 0.5, 0.8, 1.0].enumerated() {
            _ = extendStroke(
                draft,
                Sample(
                    x: Double(index + 1) * 10,
                    y: 0,
                    pressure: samplePressure(pointerType: "pen", pressure: pressure, curve: .fountain)
                )
            )
        }
        let stroke = finishStroke(draft, nil)
        let widths = stroke.points.dropLast().map(\.z)
        XCTAssertGreaterThan(Set(widths).count, 2)
        for value in widths {
            XCTAssertGreaterThanOrEqual(value, fountainMin * width - 1e-9)
            XCTAssertLessThanOrEqual(value, fountainMax * width + 1e-9)
        }
        XCTAssertTrue(formatStrokeWidth(stroke).contains(" "))
    }

    func testBallPenIgnoresStylusPressure() {
        let draft = beginStroke(
            .pen,
            color: blue,
            width: 1.41,
            sample: Sample(x: 0, y: 0, pressure: 0.3),
            options: BeginOptions(pressure: false)
        )
        XCTAssertFalse(draft.hasPressure)
        _ = extendStroke(draft, Sample(x: 10, y: 0, pressure: 0.9))
        _ = extendStroke(draft, Sample(x: 20, y: 0, pressure: 0))
        let stroke = finishStroke(draft, Sample(x: 20, y: 0, pressure: 0))
        XCTAssertTrue(stroke.points.allSatisfy { $0.z == noPressure })
        XCTAssertEqual(stroke.points.count, 3)
        XCTAssertEqual(formatStrokeWidth(stroke), "1.41")
    }
}

private func textOf(_ element: XmlElement) -> String {
    element.children.compactMap { node -> String? in
        if case .text(let text) = node { return text.text }
        return nil
    }.joined()
}
