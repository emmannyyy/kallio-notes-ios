import XCTest
@testable import XoppCore

/// Web outputs committed by `scripts/gen-goldens.sh`. Numbers must match within 1e-9.
final class GoldenTests: XCTestCase {
    func testNumbersMatchTheWeb() throws {
        let golden = try loadGolden()
        XCTAssertGreaterThanOrEqual(golden.numbers.count, 200)
        let outputs = Dictionary(uniqueKeysWithValues: golden.numbers.map { ($0.name, $0.output) })
        XCTAssertEqual(formatXoppNumber(0), outputs["0"])
        XCTAssertEqual(formatXoppNumber(-0.0), outputs["-0"])
        XCTAssertEqual(formatXoppNumber(1e-5), outputs["1e-5"])
        XCTAssertEqual(formatXoppNumber(12345678.9), outputs["12345678.9"])
        XCTAssertEqual(formatXoppNumber(0.1 + 0.2), outputs["0.1+0.2"])
        XCTAssertEqual(formatXoppNumber(595.275591), outputs["595.275591"])
        for entry in golden.numbers {
            let value = entry.name == "-0" ? -0.0 : entry.input
            XCTAssertEqual(formatXoppNumber(value), entry.output, entry.name)
        }
    }

    func testStrokesMatchTheWeb() throws {
        let golden = try loadGolden()
        let names = Set(golden.strokes.map(\.name))
        XCTAssertTrue(names.isSuperset(of: ["width-jumps", "dot", "zero-pressure-tail", "highlighter", "ball-pen", "no-pressure"]))
        for spec in golden.strokes {
            let stroke = replayStroke(spec)
            assertPoints(stroke.points, spec.points)
            let node = strokeToNode(stroke)
            XCTAssertEqual(node.attrs.map(\.name), spec.attributeOrder, spec.name)
            XCTAssertEqual(node.value(forAttribute: "width"), spec.widthAttribute, spec.name)
            XCTAssertEqual(node.value(forAttribute: "color"), spec.colorAttribute, spec.name)
            XCTAssertEqual(textOf(node), spec.pointText, spec.name)
        }
        let plain = try XCTUnwrap(golden.strokes.first { $0.name == "dot" })
        XCTAssertEqual(plain.attributeOrder, ["tool", "color", "width", "capStyle"])
    }

    func testStabilizerRunsMatchTheWeb() throws {
        let golden = try loadGolden()
        let names = Set(golden.stabilizer.map(\.name))
        XCTAssertTrue(names.isSuperset(of: [
            "light-pen-timestamps",
            "strong-pen-timestamps",
            "light-finger-timestamps",
            "strong-finger-timestamps",
            "light-pen-no-times",
        ]))
        for spec in golden.stabilizer {
            let stroke = replayStabilizer(spec)
            assertPoints(stroke.points, spec.points)
            XCTAssertEqual(formatStrokeWidth(stroke), spec.widthAttribute, spec.name)
        }
    }
}

private func replayStroke(_ spec: GoldenStroke) -> Stroke {
    let first = spec.samples[0]
    let tool = DrawingTool(rawValue: spec.tool) ?? .pen
    let color = Rgba(r: UInt8(spec.color.r), g: UInt8(spec.color.g), b: UInt8(spec.color.b), a: UInt8(spec.color.a))
    let draft = beginStroke(
        tool,
        color: color,
        width: spec.width,
        sample: Sample(x: first.x, y: first.y, pressure: first.pressure),
        options: BeginOptions(pressure: spec.pressureEnabled ? nil : false)
    )
    for sample in spec.samples.dropFirst() {
        _ = extendStroke(draft, Sample(x: sample.x, y: sample.y, pressure: sample.pressure))
    }
    let release = spec.release.map { Sample(x: $0.x, y: $0.y, pressure: $0.pressure) }
    return finishStroke(draft, release)
}

private func textOf(_ element: XmlElement) -> String {
    element.children.compactMap { node -> String? in
        if case .text(let text) = node { return text.text }
        return nil
    }.joined()
}

private func replayStabilizer(_ spec: GoldenStabilizer) -> Stroke {
    let first = spec.samples[0]
    let firstSample = Sample(x: first.x, y: first.y, pressure: first.pressure)
    let draft = beginStroke(.pen, color: Rgba(r: 51, g: 51, b: 204), width: spec.width, sample: firstSample)
    let level = StabilizerLevel(rawValue: spec.level) ?? .light
    let stab = makeStabilizer(level, pointerType: spec.pointerType, first: firstSample, firstTime: first.time)
    for sample in spec.samples.dropFirst() {
        let input = Sample(x: sample.x, y: sample.y, pressure: sample.pressure)
        if let stab {
            if let smoothed = stab.push(input, time: sample.time) {
                _ = extendStroke(draft, smoothed)
            }
        } else {
            _ = extendStroke(draft, input)
        }
    }
    let release = spec.release.map { Sample(x: $0.x, y: $0.y, pressure: $0.pressure) }
    if let stab { _ = stabilizeEnd(draft, stab, release) }
    return finishStroke(draft, release)
}
