import XCTest
@testable import XoppCore

/// Section 4.5 items 1–4 for the 12 public fixtures, without the eraser.
final class RoundTripTests: XCTestCase {
    func testFixturesMatchTheWebXmlAndRoundTrip() throws {
        let ids = try fixtureIDs()
        XCTAssertEqual(ids.count, 12)
        for id in ids {
            let original = try fixtureData(id)
            let document = try read(data: original)
            if let payload = firstPayload(document) {
                XCTAssertTrue(payload.holdsSourceRange, "\(id) before save")
            }
            let xml = document.saver.xml(document)
            if let payload = firstPayload(document) {
                XCTAssertTrue(payload.holdsSourceRange, "\(id) after save")
            }
            let expected = try expectedXML(id)
            if xml != expected {
                XCTFail("\(id) \(xmlMismatch(xml, expected))")
                continue
            }
            XCTAssertEqual(document.saver.lastPageWrites, document.pages.count, id)
            XCTAssertEqual(document.saver.lastPageCacheHits, 0, id)
            XCTAssertEqual(xml, serializeXml(document.xml), id)

            let gzipped = try write(document)
            XCTAssertEqual(document.saver.lastPageWrites, 0, id)
            XCTAssertEqual(document.saver.lastPageCacheHits, document.pages.count, id)
            XCTAssertEqual(try decodeXopp(gzipped), xml, id)
            let reloaded = try read(data: gzipped)
            if let diff = signatureDiff(modelSignature(reloaded), modelSignature(document), id) {
                XCTFail(diff)
            }

            let history = History()
            let top = document.pages[0].layers.count - 1
            let before = document.pages[0].layers[top].elements.count
            history.push([try insertStroke(document, pageIndex: 0, stroke: sampleHistoryStroke())])
            let edited = try write(document)
            XCTAssertEqual(document.saver.lastPageWrites, 1, id)
            XCTAssertEqual(document.saver.lastPageCacheHits, document.pages.count - 1, id)
            if ProcessInfo.processInfo.environment["XOPP_DUMP"] == "1", dumpIDs.contains(id) {
                try dumpEdited(id, edited)
            }
            let opened = try read(data: edited)
            XCTAssertEqual(opened.pages.count, document.pages.count, id)
            XCTAssertEqual(opened.pages[0].layers[top].elements.count, before + 1, id)
            _ = try replaceElement(
                opened,
                pageIndex: 0,
                layerIndex: top,
                index: opened.pages[0].layers[top].elements.count - 1,
                next: nil
            )
            let stripped = serializeXml(opened.xml)
            if stripped != xml {
                XCTFail("\(id) untouched xml \(xmlMismatch(stripped, xml))")
            }

            _ = history.undo(document)
            let restored = try decodeXopp(try write(document))
            if restored != xml {
                XCTFail("\(id) undo \(xmlMismatch(restored, xml))")
            }
        }
    }

    func testSecondSaveReusesUneditedPages() throws {
        let document = try model(from: try parseXml("""
        <?xml version="1.0" standalone="no"?>
        <xournal creator="test" fileversion="4">
        <page width="10" height="10"><background type="solid" color="#ffffffff" style="plain"/><layer><stroke tool="pen" color="#ff0000ff" width="1">0 0 1 1</stroke></layer></page>
        <page width="10" height="10"><background type="solid" color="#ffffffff" style="plain"/><layer><stroke tool="pen" color="#00ff00ff" width="1">2 2 3 3</stroke></layer></page>
        </xournal>
        """))
        let first = document.saver.xml(document)
        XCTAssertEqual(document.saver.lastPageWrites, 2)
        XCTAssertEqual(document.saver.lastPageCacheHits, 0)
        XCTAssertEqual(first, serializeXml(document.xml))
        XCTAssertEqual(document.saver.xml(document), first)
        XCTAssertEqual(document.saver.lastPageWrites, 0)
        XCTAssertEqual(document.saver.lastPageCacheHits, 2)

        let edit = try insertStroke(document, pageIndex: 1, stroke: sampleHistoryStroke())
        let edited = document.saver.xml(document)
        XCTAssertEqual(document.saver.lastPageWrites, 1)
        XCTAssertEqual(document.saver.lastPageCacheHits, 1)
        XCTAssertEqual(edited, serializeXml(document.xml))
        revertEdit(document, edit)
        let restored = document.saver.xml(document)
        XCTAssertEqual(document.saver.lastPageWrites, 1)
        XCTAssertEqual(document.saver.lastPageCacheHits, 1)
        XCTAssertEqual(restored, first)
    }

    private let dumpIDs: Set<String> = ["strokes", "text-fileversion-5", "image-fileversion-4"]

    private func dumpEdited(_ id: String, _ data: Data) throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let dir = root.appendingPathComponent(".diff")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: dir.appendingPathComponent("m2b-\(id).xopp"))
    }

    private func fixtureIDs() throws -> [String] {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "m2a", withExtension: "json", subdirectory: "Fixtures/goldens")
        )
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        guard let object = root as? [String: Any], let fixtures = object["fixtures"] as? [[String: Any]] else {
            throw XoppFormatError("m2a.json has no fixtures")
        }
        return fixtures.compactMap { $0["id"] as? String }
    }

    private func fixtureData(_ id: String) throws -> Data {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "doc", withExtension: "xopp", subdirectory: "Fixtures/public/\(id)")
        )
        return try Data(contentsOf: url)
    }

    private func expectedXML(_ id: String) throws -> Data {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: id, withExtension: "xml", subdirectory: "Fixtures/goldens/expected")
        )
        return try Data(contentsOf: url)
    }

    private func firstPayload(_ document: XoppDocument) -> XmlText? {
        for page in document.pages {
            for layer in page.layers {
                for element in layer.elements {
                    if case .image(let box) = element { return box.payload.textNode }
                }
            }
        }
        return nil
    }
}

/// Same shape as `jsonDiff` in the fixture tests, kept here so that file can stay private.
private func signatureDiff(_ actual: JSONValue, _ expected: JSONValue, _ path: String) -> String? {
    switch (actual, expected) {
    case (.null, .null):
        return nil
    case (.bool(let lhs), .bool(let rhs)):
        return lhs == rhs ? nil : "\(path) bool"
    case (.number(let lhs), .number(let rhs)):
        return lhs == rhs || (lhs.isNaN && rhs.isNaN) ? nil : "\(path) \(lhs) != \(rhs)"
    case (.string(let lhs), .string(let rhs)):
        return lhs == rhs ? nil : "\(path) string"
    case (.array(let lhs), .array(let rhs)):
        if lhs.count != rhs.count { return "\(path) count \(lhs.count) != \(rhs.count)" }
        for index in 0..<lhs.count {
            if let diff = signatureDiff(lhs[index], rhs[index], "\(path)[\(index)]") { return diff }
        }
        return nil
    case (.object(let lhs), .object(let rhs)):
        if lhs.count != rhs.count { return "\(path) keys \(lhs.count) != \(rhs.count)" }
        for key in lhs.keys.sorted() {
            guard let want = rhs[key] else { return "\(path).\(key) missing" }
            if let diff = signatureDiff(lhs[key]!, want, "\(path).\(key)") { return diff }
        }
        return nil
    default:
        return "\(path) kind"
    }
}
