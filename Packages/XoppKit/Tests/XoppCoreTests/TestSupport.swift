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
