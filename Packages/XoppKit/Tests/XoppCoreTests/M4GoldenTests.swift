import XCTest
@testable import XoppCore

/// Web golden vectors for eraser splits, the recogniser, transforms, and structure edits.
final class M4GoldenTests: XCTestCase {
    func testEraserSplitsMatchWithin1e9() throws {
        let golden = try loadM4()
        let pressured = Stroke(
            tool: "pen",
            color: Rgba(r: 255, g: 0, b: 0),
            width: 2,
            points: [
                StrokePoint(x: 0, y: 0, z: 1.2),
                StrokePoint(x: 50, y: 0, z: 1.8),
                StrokePoint(x: 100, y: 0, z: -1),
            ]
        )
        let horizontal = Stroke(
            tool: "pen",
            color: Rgba(r: 255, g: 0, b: 0),
            width: 2,
            points: [StrokePoint(x: 0, y: 0, z: -1), StrokePoint(x: 100, y: 0, z: -1)]
        )
        try assertPieces(golden.eraser[0], splitStroke(pressured, 50, 0, 5))
        try assertPieces(golden.eraser[1], splitStroke(horizontal, 50, 0, 5))
    }

    func testThickerEraserCasesMatchWithin1e9() throws {
        let golden = try loadM4()
        for row in golden.eraserCases {
            let stroke = Stroke(
                tool: "pen",
                color: black,
                width: row.width,
                points: row.points.map { StrokePoint(x: $0.x, y: $0.y, z: $0.z) },
                cap: try XCTUnwrap(CapStyle(rawValue: row.cap), row.name)
            )
            try assertOptionalPieces(row.name, row.pieces, splitStroke(stroke, row.x, row.y, row.half))
        }
        let strokes = golden.eraserStress.strokes.map { row in
            Stroke(
                tool: "pen",
                color: black,
                width: row.width,
                points: row.points.map { StrokePoint(x: $0.x, y: $0.y, z: $0.z) },
                cap: CapStyle(rawValue: row.cap) ?? .round
            )
        }
        XCTAssertEqual(strokes.count, 30)
        XCTAssertGreaterThanOrEqual(golden.eraserStress.trials.count, 200)
        for trial in golden.eraserStress.trials {
            let stroke = strokes[trial.index]
            try assertOptionalPieces("stress \(trial.index)", trial.pieces, splitStroke(stroke, trial.x, trial.y, trial.half))
        }
    }

    func testRecogniserVectorsMatchWithin1e9() throws {
        let golden = try loadM4()
        XCTAssertEqual(golden.recognize.map(\.name), ["line", "circle", "ellipse", "rectangle", "triangle", "s"])
        for row in golden.recognize {
            let shape = recognizeShape(row.input.map { Pt(x: $0.x, y: $0.y) }, 10)
            XCTAssertEqual(shape?.kind.rawValue, row.kind, row.name)
            if let path = row.path {
                let actual = try XCTUnwrap(shape, row.name).path
                XCTAssertEqual(actual.count, path.count, row.name)
                for (point, want) in zip(actual, path) {
                    XCTAssertEqual(point.x, want.x, accuracy: 1e-9, row.name)
                    XCTAssertEqual(point.y, want.y, accuracy: 1e-9, row.name)
                }
            } else {
                XCTAssertNil(shape, row.name)
            }
        }
    }

    func testRotateAndScaleMatchWithin1e9() throws {
        let golden = try loadM4()
        let stroke = Stroke(
            tool: "pen",
            color: black,
            width: 1,
            points: [StrokePoint(x: 10, y: 0, z: -1), StrokePoint(x: 20, y: 0, z: -1)]
        )
        guard case .stroke(let turned)? = rotateElement(.stroke(stroke), 0, 0, .pi / 2) else {
            return XCTFail("rotate")
        }
        assertXYZ(turned.points, golden.rotateStroke)

        let scaledSource = Stroke(
            tool: "pen",
            color: black,
            width: 2,
            points: [StrokePoint(x: 10, y: 10, z: 1), StrokePoint(x: 30, y: 20, z: 3)]
        )
        let before = try XCTUnwrap(strokeBox(scaledSource))
        guard case .stroke(let scaled)? = scaleElement(.stroke(scaledSource), 2, 2, before.minX, before.minY) else {
            return XCTFail("scale")
        }
        let after = try XCTUnwrap(strokeBox(scaled))
        XCTAssertEqual(scaled.width, golden.scaleStroke.width, accuracy: 1e-9)
        XCTAssertEqual(after.minX, golden.scaleStroke.minX, accuracy: 1e-9)
        XCTAssertEqual(after.minY, golden.scaleStroke.minY, accuracy: 1e-9)
        XCTAssertEqual(after.maxX, golden.scaleStroke.maxX, accuracy: 1e-9)
        XCTAssertEqual(after.maxY, golden.scaleStroke.maxY, accuracy: 1e-9)
        assertXYZ(scaled.points, golden.scaleStroke.points)
        XCTAssertEqual(after.maxX - after.minX, 2 * (before.maxX - before.minX), accuracy: 1e-9)
        XCTAssertEqual(after.maxY - after.minY, 2 * (before.maxY - before.minY), accuracy: 1e-9)

        let hello = TextBox(
            kind: .text, font: "Sans", size: 12, color: black,
            matrix: .translation(x: 20, y: 30), text: "Hello"
        )
        guard case .text(let even)? = scaleElement(.text(hello), 2, 2, 10, 10) else { return XCTFail("text") }
        XCTAssertEqual(even.size, golden.scaleText.size, accuracy: 1e-9)
        XCTAssertEqual(even.matrix.x, golden.scaleText.x, accuracy: 1e-9)
        XCTAssertEqual(even.matrix.y, golden.scaleText.y, accuracy: 1e-9)
    }

    func testStructureAndEraseXmlMatchTheWeb() throws {
        let golden = try loadM4()
        for item in golden.documents {
            let document = try loadModel(item.source)
            switch item.name {
            case "erase-standard":
                _ = try insertStroke(document, pageIndex: 0, stroke: sampleHistoryStroke())
                _ = eraseAt(document, pageIndex: 0, 50, 10, 5, .standard)
            case "add-layer":
                _ = try addLayer(document, pageIndex: 0, placement: .above)
                _ = try renameLayer(document, pageIndex: 0, 1, "Marks")
            case "insert-page":
                _ = try insertBlankPage(document, 1, like: 0)
            case "move-image":
                _ = try moveSelection(document, Selection(pageIndex: 0, layerIndex: 0, indexes: [0]), 5, -2)
            default:
                XCTFail("unknown golden \(item.name)")
            }
            var actual = xmlText(document)
            if item.stripAttachment {
                XCTAssertTrue(actual.contains("<attachment path=\"pic.png\"/>"), item.name)
                actual = actual.replacingOccurrences(of: "<attachment path=\"pic.png\"/>", with: "")
            }
            XCTAssertEqual(actual, item.result, item.name + " " + xmlMismatch(Data(actual.utf8), Data(item.result.utf8)))
        }
    }
}

private struct M4File: Decodable {
    var documents: [M4Document]
    var eraser: [M4Eraser]
    var eraserCases: [M4EraserCase]
    var eraserStress: M4EraserStress
    var recognize: [M4Recognize]
    var rotateStroke: [M4XYZ]
    var scaleStroke: M4Scale
    var scaleText: M4TextScale
}

private struct M4Document: Decodable {
    var name: String
    var source: String
    var stripAttachment: Bool
    var result: String
}

private struct M4Eraser: Decodable {
    var name: String
    var pieces: [[M4XYZ]]
}

private struct M4EraserCase: Decodable {
    var name: String
    var cap: String
    var width: Double
    var points: [M4XYZ]
    var x: Double
    var y: Double
    var half: Double
    var pieces: [[M4XYZ]]?
}

private struct M4StressStroke: Decodable {
    var cap: String
    var width: Double
    var points: [M4XYZ]
}

private struct M4StressTrial: Decodable {
    var index: Int
    var x: Double
    var y: Double
    var half: Double
    var pieces: [[M4XYZ]]?
}

private struct M4EraserStress: Decodable {
    var strokes: [M4StressStroke]
    var trials: [M4StressTrial]
}

private struct M4Recognize: Decodable {
    var name: String
    var kind: String?
    var input: [M4Pt]
    var path: [M4Pt]?
}

private struct M4Pt: Decodable {
    var x: Double
    var y: Double
}

private struct M4XYZ: Decodable {
    var x: Double
    var y: Double
    var z: Double
}

private struct M4Scale: Decodable {
    var width: Double
    var minX: Double
    var minY: Double
    var maxX: Double
    var maxY: Double
    var points: [M4XYZ]
}

private struct M4TextScale: Decodable {
    var size: Double
    var x: Double
    var y: Double
}

private func loadM4() throws -> M4File {
    let url = try XCTUnwrap(Bundle.module.url(forResource: "m4", withExtension: "json", subdirectory: "Fixtures/goldens"))
    return try JSONDecoder().decode(M4File.self, from: Data(contentsOf: url))
}

private func assertOptionalPieces(
    _ name: String,
    _ expected: [[M4XYZ]]?,
    _ actual: [Stroke]?,
    file: StaticString = #filePath,
    line: UInt = #line
) throws {
    if expected == nil {
        XCTAssertNil(actual, name, file: file, line: line)
        return
    }
    let pieces = try XCTUnwrap(actual, name, file: file, line: line)
    let want = try XCTUnwrap(expected, name, file: file, line: line)
    XCTAssertEqual(pieces.count, want.count, name, file: file, line: line)
    for (stroke, points) in zip(pieces, want) {
        XCTAssertEqual(stroke.points.count, points.count, name, file: file, line: line)
        for (point, expectedPoint) in zip(stroke.points, points) {
            XCTAssertEqual(point.x, expectedPoint.x, accuracy: 1e-9, name, file: file, line: line)
            XCTAssertEqual(point.y, expectedPoint.y, accuracy: 1e-9, name, file: file, line: line)
            XCTAssertEqual(point.z, expectedPoint.z, accuracy: 1e-9, name, file: file, line: line)
        }
    }
}

private func assertPieces(_ row: M4Eraser, _ actual: [Stroke]?, file: StaticString = #filePath, line: UInt = #line) throws {
    let pieces = try XCTUnwrap(actual, row.name, file: file, line: line)
    XCTAssertEqual(pieces.count, row.pieces.count, row.name, file: file, line: line)
    for (stroke, want) in zip(pieces, row.pieces) {
        XCTAssertEqual(stroke.points.count, want.count, row.name, file: file, line: line)
        for (point, expected) in zip(stroke.points, want) {
            XCTAssertEqual(point.x, expected.x, accuracy: 1e-9, row.name, file: file, line: line)
            XCTAssertEqual(point.y, expected.y, accuracy: 1e-9, row.name, file: file, line: line)
            XCTAssertEqual(point.z, expected.z, accuracy: 1e-9, row.name, file: file, line: line)
        }
    }
}

private func assertXYZ(_ actual: [StrokePoint], _ expected: [M4XYZ], file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(actual.count, expected.count, file: file, line: line)
    for (point, want) in zip(actual, expected) {
        XCTAssertEqual(point.x, want.x, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(point.y, want.y, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(point.z, want.z, accuracy: 1e-9, file: file, line: line)
    }
}
