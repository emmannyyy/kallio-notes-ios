import Foundation
import XCTest
@testable import KallioKit

final class ManifestTests: XCTestCase {
    // MARK: Helpers

    private func pageJSON(
        id: String = "0d4f7a30-5c1e-4b9a-8f62-2b9e1d7c4a55",
        width: String = "595.276",
        height: String = "841.89",
        background: String = ##"{"type":"paper","style":"ruled","color":"#ffffffff","config":""}"##,
        etag: String = "3fa9c2d17be04e18",
        extra: String = ""
    ) -> String {
        #"{"id":"\#(id)","width":\#(width),"height":\#(height),"background":\#(background),"etag":"\#(etag)"\#(extra)}"#
    }

    private func manifestJSON(
        format: String = "kallio",
        version: String = "1",
        minorVersion: String = "0",
        requires: String = "[]",
        pages: String,
        assets: String = "{}",
        extra: String = ""
    ) -> Data {
        let json = #"{"format":"\#(format)","version":\#(version),"minorVersion":\#(minorVersion),"requires":\#(requires),"id":"6f1c0b8e-2d4a-4e47-9a51-0c3b8f2e7d10","title":"Example","created":"2026-12-08T10:15:00.000Z","modified":"2026-12-08T10:15:00.000Z","generator":"test"\#(extra),"pages":\#(pages),"assets":\#(assets)}"#
        return Data(json.utf8)
    }

    private func assertInvalid(_ data: Data, _ label: String) {
        XCTAssertThrowsError(try KallioManifest.parse(data), label) { error in
            guard let formatError = error as? KallioFormatError else {
                return XCTFail("\(label): wrong error \(error)")
            }
            guard case .invalidManifest = formatError else {
                return XCTFail("\(label): expected invalidManifest, got \(formatError)")
            }
        }
    }

    // MARK: 9

    func testParsesExample() throws {
        let json = """
        {
          "format": "kallio", "version": 1, "minorVersion": 0, "requires": [],
          "id": "6f1c0b8e-2d4a-4e47-9a51-0c3b8f2e7d10", "title": "Example",
          "created": "2026-12-08T10:15:00.000Z", "modified": "2026-12-08T10:15:00.000Z",
          "generator": "kallio.py example",
          "pages": [{
            "id": "0d4f7a30-5c1e-4b9a-8f62-2b9e1d7c4a55", "width": 595.276, "height": 841.89,
            "background": {"type": "paper", "style": "ruled", "color": "#ffffffff", "config": ""},
            "etag": "3fa9c2d17be04e18"
          }],
          "assets": {}
        }
        """
        let manifest = try KallioManifest.parse(Data(json.utf8))
        XCTAssertEqual(manifest.version, 1)
        XCTAssertEqual(manifest.minorVersion, 0)
        XCTAssertEqual(manifest.requires, [])
        XCTAssertEqual(manifest.id, "6f1c0b8e-2d4a-4e47-9a51-0c3b8f2e7d10")
        XCTAssertEqual(manifest.title, "Example")
        XCTAssertEqual(manifest.created, "2026-12-08T10:15:00.000Z")
        XCTAssertEqual(manifest.modified, "2026-12-08T10:15:00.000Z")
        XCTAssertEqual(manifest.generator, "kallio.py example")
        XCTAssertEqual(manifest.pages.count, 1)
        XCTAssertEqual(manifest.assets, [:])
        XCTAssertNil(manifest.cover)
        XCTAssertTrue(manifest.extra.isEmpty)

        let page = manifest.pages[0]
        XCTAssertEqual(page.id, "0d4f7a30-5c1e-4b9a-8f62-2b9e1d7c4a55")
        XCTAssertEqual(page.width, 595.276)
        XCTAssertEqual(page.height, 841.89)
        XCTAssertEqual(page.etag, "3fa9c2d17be04e18")
        XCTAssertEqual(page.background.type, "paper")
        XCTAssertEqual(page.background.style, "ruled")
        XCTAssertEqual(page.background.color, 0xFFFF_FFFF)
        XCTAssertEqual(page.background.config, "")
        XCTAssertNil(page.bookmark)
        XCTAssertNil(page.thumb)
        XCTAssertTrue(page.extra.isEmpty)
        XCTAssertEqual(page.entryName, "pages/0d4f7a30-5c1e-4b9a-8f62-2b9e1d7c4a55.kpage")

        XCTAssertEqual(try KallioManifest.parse(manifest.serialized()), manifest)
    }

    // MARK: 10

    func testUnknownKeysSurvive() throws {
        let paper = ##"{"type":"paper","style":"ruled","color":"#ffffffff","config":"","tint":"#ff0000ff"}"##
        let hologram = #"{"type":"hologram","power":9}"#
        let first = pageJSON(
            background: paper,
            extra: #","zoomHint":2,"bookmark":{"label":"Ch 2","pin":true}"#
        )
        let second = pageJSON(
            id: "11111111-2222-4333-8444-555555555555",
            background: hologram,
            etag: "0123456789abcdef"
        )
        let data = manifestJSON(
            pages: "[\(first),\(second)]",
            extra: #","future":{"x":[1,2.5,null,true]}"#
        )

        let parsed = try KallioManifest.parse(data)
        XCTAssertEqual(
            parsed.extra["future"],
            .some(.object(["x": .array([.number(1), .number(2.5), .null, .bool(true)])]))
        )
        XCTAssertEqual(parsed.pages[0].extra["zoomHint"], .some(.number(2)))
        XCTAssertEqual(parsed.pages[0].background.extra["tint"], .some(.string("#ff0000ff")))
        XCTAssertEqual(parsed.pages[0].bookmark?.label, "Ch 2")
        XCTAssertEqual(parsed.pages[0].bookmark?.extra["pin"], .some(.bool(true)))
        XCTAssertEqual(parsed.pages[1].background.type, "hologram")
        XCTAssertEqual(parsed.pages[1].background.extra, ["power": .number(9)])

        let reserialized = try KallioManifest.parse(parsed.serialized())
        XCTAssertEqual(reserialized, parsed)
        XCTAssertEqual(reserialized.pages[0].extra["zoomHint"], .some(.number(2)))
        XCTAssertEqual(reserialized.pages[0].background.extra["tint"], .some(.string("#ff0000ff")))
        XCTAssertEqual(reserialized.pages[0].bookmark?.extra["pin"], .some(.bool(true)))
        XCTAssertEqual(reserialized.pages[1].background.extra, ["power": .number(9)])

        let text = String(decoding: parsed.serialized(), as: UTF8.self)
        XCTAssertTrue(text.contains(#""background":{"power":9,"type":"hologram"}"#), text)
    }

    // MARK: 11

    func testValidation() throws {
        let key63 = String(repeating: "a", count: 63)
        let assets = #"{"\#(key63)":{"path":"assets/\#(key63).pdf","type":"application/pdf","size":1}}"#
        let noPages = #"{"format":"kallio","version":1,"minorVersion":0,"requires":[],"id":"6f1c0b8e-2d4a-4e47-9a51-0c3b8f2e7d10","title":"","created":"","modified":"","generator":""}"#

        assertInvalid(manifestJSON(format: "xopp", pages: "[\(pageJSON())]"), "format xopp")
        assertInvalid(manifestJSON(pages: "[]"), "empty pages")
        assertInvalid(Data(noPages.utf8), "missing pages")
        assertInvalid(manifestJSON(pages: "[\(pageJSON()),\(pageJSON())]"), "duplicate page id")
        assertInvalid(
            manifestJSON(pages: "[\(pageJSON(id: "0D4F7A30-5C1E-4B9A-8F62-2B9E1D7C4A55"))]"),
            "uppercase page id"
        )
        assertInvalid(
            manifestJSON(pages: "[\(pageJSON(etag: "3fa9c2d17be04e1"))]"),
            "15-digit etag"
        )
        assertInvalid(
            manifestJSON(pages: "[\(pageJSON(background: ##"{"type":"paper","style":"ruled","color":"#fff","config":""}"##))]"),
            "short paper color"
        )
        assertInvalid(
            manifestJSON(pages: "[\(pageJSON(background: #"{"type":"pdf","page":0}"#))]"),
            "pdf without asset"
        )
        assertInvalid(manifestJSON(pages: "[\(pageJSON())]", assets: assets), "63-digit asset key")
        assertInvalid(manifestJSON(version: "\"1\"", pages: "[\(pageJSON())]"), "version as string")
        assertInvalid(Data("not json".utf8), "not JSON")
        assertInvalid(Data("[]".utf8), "top level array")
    }

    // MARK: 12

    func testClamp() throws {
        let manifest = try KallioManifest.parse(
            manifestJSON(pages: "[\(pageJSON(width: "0", height: "2e6"))]")
        )
        XCTAssertEqual(manifest.pages[0].width, 1)
        XCTAssertEqual(manifest.pages[0].height, 1_000_000)
    }

    // MARK: 13

    func testCompatibility() throws {
        let tooNew = try KallioManifest.parse(
            manifestJSON(version: "2", pages: "[\(pageJSON())]")
        )
        XCTAssertEqual(tooNew.compatibility(), .tooNew)

        let unknownFeature = try KallioManifest.parse(
            manifestJSON(requires: #"["layers-v2"]"#, pages: "[\(pageJSON())]")
        )
        XCTAssertEqual(unknownFeature.compatibility(), .readOnly(unknownRequires: ["layers-v2"]))
        XCTAssertEqual(
            unknownFeature.compatibility(knownFeatures: ["layers-v2"]),
            .editable
        )

        let plain = try KallioManifest.parse(manifestJSON(pages: "[\(pageJSON())]"))
        XCTAssertEqual(plain.compatibility(), .editable)
    }

    // MARK: 14

    func testJSONWriter() {
        let value = KJSON.object([
            "b": .number(1),
            "a": .string("x\"\n\u{1}"),
            "c": .number(0.5),
        ])
        let text = String(decoding: value.serialized(), as: UTF8.self)
        XCTAssertEqual(text, #"{"a":"x\"\n\u0001","b":1,"c":0.5}"#)
    }

    // MARK: 15

    func testIDs() throws {
        let regex = try NSRegularExpression(
            pattern: "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$"
        )
        var seen = Set<String>()
        for _ in 0..<1000 {
            let id = KallioIDs.newUUID()
            XCTAssertEqual(id.count, 36)
            let range = NSRange(id.startIndex..., in: id)
            XCTAssertNotNil(regex.firstMatch(in: id, options: [], range: range), id)
            seen.insert(id)
        }
        XCTAssertEqual(seen.count, 1000)

        let etag = KallioIDs.newEtag()
        XCTAssertEqual(etag.count, 16)
        XCTAssertTrue(
            etag.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) },
            etag
        )
        XCTAssertNotEqual(KallioIDs.newElementId(), 0)
    }
}
