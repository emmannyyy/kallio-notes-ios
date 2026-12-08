import Foundation
import XCTest
@testable import XoppCore

final class FixtureParseTests: XCTestCase {
    func testFixturesMatchGoldenCountsAndSignature() throws {
        let golden = try loadM2aGolden()
        XCTAssertEqual(golden.count, 12)
        for fixture in golden {
            let url = try XCTUnwrap(
                Bundle.module.url(
                    forResource: "doc",
                    withExtension: "xopp",
                    subdirectory: "Fixtures/kallio/\(fixture.id)"
                ),
                fixture.id
            )
            let data = try Data(contentsOf: url)
            let document = try readXopp(data)
            XCTAssertEqual(document.pages.count, fixture.pages, fixture.id)
            XCTAssertEqual(layerCount(document), fixture.layers, fixture.id)
            XCTAssertEqual(document.fileversion, fixture.fileversion, fixture.id)
            XCTAssertEqual(elementCounts(document), fixture.elements, fixture.id)
            XCTAssertEqual(backgroundCounts(document), fixture.backgrounds, fixture.id)
            XCTAssertTrue(document.xml.declaration?.hasPrefix("<?xml") == true, fixture.id)
            let actual = modelSignature(document)
            if let diff = jsonDiff(actual, fixture.signature, fixture.id) {
                XCTFail(diff)
            }
        }
    }

    /// Written by hand from what `FixtureGenerator` puts in each notebook, so a golden that was
    /// regenerated from a broken reader or writer still fails here.
    func testFixturesHoldWhatTheGeneratorPutThere() throws {
        let intended: [(id: String, version: Int, pages: Int, layers: Int, elements: [String: Int])] = [
            ("images-v4", 4, 1, 1, ["image": 1]),
            ("images-v5", 5, 1, 1, ["image": 2]),
            ("latex-multiline", 4, 1, 1, ["teximage": 3]),
            ("latex-v4", 4, 1, 1, ["teximage": 1]),
            ("latex-v5", 5, 1, 1, ["teximage": 1]),
            ("layers", 4, 1, 4, ["stroke": 3, "text": 2]),
            ("links", 5, 1, 1, ["link": 3]),
            ("pages", 4, 10, 10, ["stroke": 10, "text": 10]),
            ("relative-paths", 4, 2, 2, ["image": 2, "stroke": 1]),
            ("strokes", 4, 1, 1, ["stroke": 18]),
            ("text-v4", 4, 1, 1, ["text": 8]),
            ("text-v5", 5, 1, 1, ["text": 6]),
        ]
        for want in intended {
            let url = try XCTUnwrap(
                Bundle.module.url(forResource: "doc", withExtension: "xopp", subdirectory: "Fixtures/kallio/\(want.id)"),
                want.id
            )
            let document = try readXopp(Data(contentsOf: url))
            XCTAssertEqual(document.fileversion, want.version, want.id)
            XCTAssertEqual(document.pages.count, want.pages, want.id)
            XCTAssertEqual(layerCount(document), want.layers, want.id)
            XCTAssertEqual(elementCounts(document).filter { $0.value > 0 }, want.elements, want.id)
        }
    }

    func testFixtureImagePayloadStaysARangeUntilRead() throws {
        let url = try XCTUnwrap(
            Bundle.module.url(
                forResource: "doc",
                withExtension: "xopp",
                subdirectory: "Fixtures/kallio/images-v4"
            )
        )
        let document = try readXopp(Data(contentsOf: url))
        guard case .image(let box) = document.pages[0].layers[0].elements[0] else {
            return XCTFail("expected an image")
        }
        let node = try XCTUnwrap(box.payload.textNode)
        XCTAssertTrue(node.holdsSourceRange)
        XCTAssertGreaterThan(node.sourceByteCount, 1000)
        let decoded = try XCTUnwrap(box.payload.decodedData())
        XCTAssertEqual(decoded.prefix(8), Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
        XCTAssertTrue(node.holdsSourceRange)
        _ = box.payload.text
        XCTAssertTrue(node.holdsSourceRange)
    }

    private func layerCount(_ document: XoppDocument) -> Int {
        document.pages.reduce(0) { $0 + $1.layers.count }
    }

    private func elementCounts(_ document: XoppDocument) -> [String: Int] {
        var counts = ["stroke": 0, "text": 0, "link": 0, "image": 0, "teximage": 0, "unknown": 0]
        for page in document.pages {
            for layer in page.layers {
                for element in layer.elements {
                    counts[element.kind, default: 0] += 1
                }
            }
        }
        return counts
    }

    private func backgroundCounts(_ document: XoppDocument) -> [String: Int] {
        var counts = ["solid": 0, "pdf": 0, "pixmap": 0]
        for page in document.pages {
            switch page.background {
            case .solid: counts["solid", default: 0] += 1
            case .pdf: counts["pdf", default: 0] += 1
            case .pixmap: counts["pixmap", default: 0] += 1
            }
        }
        return counts
    }
}

private struct GoldenFixture {
    var id: String
    var pages: Int
    var layers: Int
    var fileversion: Int
    var elements: [String: Int]
    var backgrounds: [String: Int]
    var signature: JSONValue
}

private func jsonInt(_ any: Any?) -> Int? {
    if let number = any as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
        return number.intValue
    }
    return any as? Int
}

private func jsonIntMap(_ any: Any?) -> [String: Int]? {
    guard let fields = any as? [String: Any] else { return nil }
    var out: [String: Int] = [:]
    for (key, value) in fields {
        guard let number = jsonInt(value) else { return nil }
        out[key] = number
    }
    return out
}

private func loadM2aGolden() throws -> [GoldenFixture] {
    let url = try XCTUnwrap(
        Bundle.module.url(forResource: "m2a", withExtension: "json", subdirectory: "Fixtures/goldens")
    )
    let data = try Data(contentsOf: url)
    let root = try JSONSerialization.jsonObject(with: data)
    guard let object = root as? [String: Any], let fixtures = object["fixtures"] as? [[String: Any]] else {
        throw XoppFormatError("m2a.json has no fixtures")
    }
    return try fixtures.map { item in
        guard let id = item["id"] as? String,
              let pages = jsonInt(item["pages"]),
              let layers = jsonInt(item["layers"]),
              let fileversion = jsonInt(item["fileversion"]),
              let elements = jsonIntMap(item["elements"]),
              let backgrounds = jsonIntMap(item["backgrounds"]),
              let signature = item["signature"] else {
            throw XoppFormatError("m2a.json fixture is missing a field")
        }
        return GoldenFixture(
            id: id,
            pages: pages,
            layers: layers,
            fileversion: fileversion,
            elements: elements,
            backgrounds: backgrounds,
            signature: JSONValue(json: signature)
        )
    }
}

private func jsonDiff(_ actual: JSONValue, _ expected: JSONValue, _ path: String) -> String? {
    switch (actual, expected) {
    case (.null, .null):
        return nil
    case (.bool(let lhs), .bool(let rhs)):
        return lhs == rhs ? nil : "\(path) bool \(lhs) != \(rhs)"
    case (.number(let lhs), .number(let rhs)):
        if lhs == rhs || (lhs.isNaN && rhs.isNaN) { return nil }
        return "\(path) \(lhs) != \(rhs)"
    case (.string(let lhs), .string(let rhs)):
        if lhs == rhs { return nil }
        return "\(path) string \(lhs.count) chars != \(rhs.count) chars"
    case (.array(let lhs), .array(let rhs)):
        if lhs.count != rhs.count { return "\(path) count \(lhs.count) != \(rhs.count)" }
        for index in 0..<lhs.count {
            if let diff = jsonDiff(lhs[index], rhs[index], "\(path)[\(index)]") { return diff }
        }
        return nil
    case (.object(let lhs), .object(let rhs)):
        if lhs.count != rhs.count {
            let missing = Set(rhs.keys).subtracting(lhs.keys).sorted()
            let extra = Set(lhs.keys).subtracting(rhs.keys).sorted()
            return "\(path) keys extra=\(extra) missing=\(missing)"
        }
        for key in lhs.keys.sorted() {
            guard let want = rhs[key] else { return "\(path).\(key) missing in the golden" }
            if let diff = jsonDiff(lhs[key]!, want, "\(path).\(key)") { return diff }
        }
        return nil
    default:
        return "\(path) kind mismatch"
    }
}
