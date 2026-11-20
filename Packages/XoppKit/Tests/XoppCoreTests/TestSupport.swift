import Foundation
import XCTest
@testable import XoppCore

func expectClose(
    _ value: Double,
    _ expected: Double,
    digits: Int = 2,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    let accuracy = pow(10.0, -Double(digits)) / 2
    XCTAssertEqual(value, expected, accuracy: accuracy, file: file, line: line)
}

func loadGolden() throws -> GoldenFile {
    let url = try XCTUnwrap(
        Bundle.module.url(forResource: "m1a", withExtension: "json", subdirectory: "Fixtures/goldens")
    )
    let data = try Data(contentsOf: url)
    return try JSONDecoder().decode(GoldenFile.self, from: data)
}

struct GoldenFile: Decodable {
    var numbers: [GoldenNumber]
    var strokes: [GoldenStroke]
    var stabilizer: [GoldenStabilizer]
}

struct GoldenNumber: Decodable {
    var name: String
    var input: Double
    var output: String
}

struct GoldenSample: Decodable {
    var x: Double
    var y: Double
    var pressure: Double?
    var time: Double?
}

struct GoldenPoint: Decodable {
    var x: Double
    var y: Double
    var z: Double
}

struct GoldenColor: Decodable {
    var r: Int
    var g: Int
    var b: Int
    var a: Int
}

struct GoldenStroke: Decodable {
    var name: String
    var tool: String
    var width: Double
    var pressureEnabled: Bool
    var color: GoldenColor
    var samples: [GoldenSample]
    var release: GoldenSample?
    var points: [GoldenPoint]
    var widthAttribute: String
    var attributeOrder: [String]
    var pointText: String
    var colorAttribute: String
}

struct GoldenStabilizer: Decodable {
    var name: String
    var level: String
    var pointerType: String
    var width: Double
    var samples: [GoldenSample]
    var release: GoldenSample?
    var points: [GoldenPoint]
    var widthAttribute: String
}

func sampleHistoryStroke() -> Stroke {
    Stroke(
        tool: "pen",
        color: Rgba(r: 255, g: 0, b: 0),
        width: 2,
        points: [
            StrokePoint(x: 0, y: 10, z: -1),
            StrokePoint(x: 100, y: 10, z: -1),
        ],
        fill: -1,
        cap: .round,
        dashes: [6, 3],
        fn: "a.mp3",
        ts: "9"
    )
}

func addedHistoryText() -> TextBox {
    TextBox(
        kind: .text,
        font: "Sans",
        size: 14,
        color: Rgba(r: 0, g: 0, b: 255),
        matrix: .translation(x: 5, y: 6),
        text: "added"
    )
}

func xmlMismatch(_ actual: Data, _ expected: Data) -> String {
    let count = min(actual.count, expected.count)
    var index = 0
    actual.withUnsafeBytes { rawA in
        expected.withUnsafeBytes { rawB in
            let a = rawA.bindMemory(to: UInt8.self)
            let b = rawB.bindMemory(to: UInt8.self)
            while index < count, a[index] == b[index] { index += 1 }
        }
    }
    func slice(_ data: Data) -> String {
        let start = max(0, index - 48)
        let end = min(data.count, index + 48)
        return String(decoding: data[start..<end], as: UTF8.self)
    }
    return "at byte \(index) (\(actual.count) vs \(expected.count)): [\(slice(actual))] != [\(slice(expected))]"
}

func loadModel(_ xml: String) throws -> XoppDocument {
    try model(from: parseXml(xml))
}

func xmlText(_ document: XoppDocument) -> String {
    String(decoding: serializeXml(document.xml), as: UTF8.self)
}

func assertPoints(
    _ actual: [StrokePoint],
    _ expected: [GoldenPoint],
    file: StaticString = #filePath,
    line: UInt = #line
) {
    XCTAssertEqual(actual.count, expected.count, file: file, line: line)
    for (point, want) in zip(actual, expected) {
        XCTAssertEqual(point.x, want.x, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(point.y, want.y, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(point.z, want.z, accuracy: 1e-9, file: file, line: line)
    }
}
