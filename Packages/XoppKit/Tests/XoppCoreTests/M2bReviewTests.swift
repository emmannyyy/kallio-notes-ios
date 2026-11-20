import XCTest
@testable import XoppCore

/// Must-fix and should-fix items from `docs/reviews/M2b-review.md` that land in XoppCore now.
final class M2bReviewTests: XCTestCase {
    func testReplacedPageIsNotServedFromTheCache() throws {
        let document = try model(from: try parseXml("""
        <?xml version="1.0" standalone="no"?>
        <xournal creator="test" fileversion="4">
        <page width="10" height="10"><background type="solid" color="#ffffffff" style="plain"/><layer><stroke tool="pen" color="#ff0000ff" width="1">0 0 1 1</stroke></layer></page>
        <page width="10" height="10"><background type="solid" color="#ffffffff" style="plain"/><layer><stroke tool="pen" color="#00ff00ff" width="1">2 2 3 3</stroke></layer></page>
        </xournal>
        """))
        _ = document.saver.xml(document)
        XCTAssertEqual(document.saver.cachedPageCount, 2)
        let removed = document.pages.removeFirst()
        document.xml.root.children.removeAll { $0.element === removed.node }
        let fresh = try model(from: try parseXml("""
        <?xml version="1.0" standalone="no"?>
        <xournal creator="test" fileversion="4">
        <page width="10" height="10"><background type="solid" color="#ffffffff" style="plain"/><layer><stroke tool="pen" color="#0000ffff" width="1">9 9 8 8</stroke></layer></page>
        </xournal>
        """))
        let page = fresh.pages[0]
        XCTAssertEqual(page.revision, removed.revision)
        if let index = document.xml.root.children.firstIndex(where: { $0.element?.name == "page" }) {
            document.xml.root.children.insert(.element(page.node), at: index)
        } else {
            document.xml.root.children.append(.element(page.node))
        }
        document.pages.insert(page, at: 0)
        let saved = document.saver.xml(document)
        XCTAssertEqual(saved, serializeXml(document.xml))
        XCTAssertEqual(document.saver.cachedPageCount, document.pages.count)
        let text = String(decoding: saved, as: UTF8.self)
        XCTAssertFalse(text.contains("0 0 1 1"))
        XCTAssertTrue(text.contains("9 9 8 8"))
        XCTAssertTrue(text.contains("2 2 3 3"))
    }

    func testEnsureTopLayerBumpsRevision() throws {
        let document = documentFromPdf(filename: "notes.pdf", pages: [(width: 100, height: 80)])
        document.pages[0].layers = []
        document.pages[0].node.children.removeAll { $0.element?.name == "layer" }
        _ = document.saver.xml(document)
        _ = editingLayer(document.pages[0])
        XCTAssertEqual(document.pages[0].revision, 1)
        XCTAssertEqual(document.pages[0].layers.count, 1)
        let again = document.saver.xml(document)
        XCTAssertEqual(again, serializeXml(document.xml))
        XCTAssertEqual(document.saver.lastPageWrites, 1)
        XCTAssertEqual(document.saver.lastPageCacheHits, 0)
    }

    func testSetSizeBumpsRevisionAndUpdatesTheNode() throws {
        let document = blankLinedDocument()
        _ = document.saver.xml(document)
        document.pages[0].setSize(width: 200, height: 100)
        XCTAssertEqual(document.pages[0].revision, 1)
        XCTAssertEqual(document.pages[0].width, 200)
        XCTAssertEqual(document.pages[0].node.value(forAttribute: "width"), "200")
        XCTAssertEqual(document.pages[0].node.value(forAttribute: "height"), "100")
        let saved = document.saver.xml(document)
        XCTAssertEqual(saved, serializeXml(document.xml))
        XCTAssertEqual(document.saver.lastPageWrites, 1)
        document.pages[0].setSize(width: 200, height: 100)
        XCTAssertEqual(document.pages[0].revision, 1)
        _ = document.saver.xml(document)
        XCTAssertEqual(document.saver.lastPageCacheHits, 1)
    }

    func testCarryPdfFilenameBumpsTheEditedPage() throws {
        let document = try model(from: try parseXml("""
        <?xml version="1.0" standalone="no"?>
        <xournal creator="test" fileversion="4">
        <page width="10" height="10"><background type="pdf" domain="absolute" filename="notes.pdf" pageno="1"/><layer/></page>
        <page width="10" height="10"><background type="pdf" pageno="2"/><layer/></page>
        </xournal>
        """))
        _ = document.saver.xml(document)
        let previous = Array(document.pages)
        let first = document.pages.removeFirst()
        document.xml.root.children.removeAll { $0.element === first.node }
        carryPdfFilename(document, previous: previous)
        guard case .pdf(let pageIndex, let filename, let domain) = document.pages[0].background else {
            return XCTFail("expected a pdf background")
        }
        XCTAssertEqual(pageIndex, 1)
        XCTAssertEqual(filename, "notes.pdf")
        XCTAssertEqual(domain, "absolute")
        XCTAssertEqual(document.pages[0].revision, 1)
        let node = try XCTUnwrap(document.pages[0].node.children.compactMap(\.element).first { $0.name == "background" })
        XCTAssertEqual(node.attrs.map(\.name), ["type", "domain", "filename", "pageno"])
        XCTAssertEqual(node.value(forAttribute: "filename"), "notes.pdf")
        let saved = document.saver.xml(document)
        XCTAssertEqual(saved, serializeXml(document.xml))
        XCTAssertEqual(document.saver.lastPageWrites, 1)
        XCTAssertTrue(String(decoding: saved, as: UTF8.self).contains("filename=\"notes.pdf\""))
        _ = document.saver.xml(document)
        XCTAssertEqual(document.saver.lastPageCacheHits, 1)
    }

    func testSignatureAndImageNodeLeaveRangePayloads() throws {
        let document = try model(from: try parseXml("""
        <?xml version="1.0" standalone="no"?>
        <xournal creator="test" fileversion="4">
        <page width="10" height="10"><background type="solid" color="#ffffffff" style="plain"/><layer><image left="0" top="0" right="10" bottom="10">QQ
        ==</image></layer></page>
        </xournal>
        """))
        guard case .image(let box) = document.pages[0].layers[0].elements[0] else {
            return XCTFail("expected an image")
        }
        let node = try XCTUnwrap(box.payload.textNode)
        XCTAssertTrue(node.holdsSourceRange)
        _ = modelSignature(document)
        XCTAssertTrue(node.holdsSourceRange)
        let rewritten = imageToNode(box)
        XCTAssertTrue(node.holdsSourceRange)
        guard case .text(let copy) = rewritten.children[0] else {
            return XCTFail("expected a payload text child")
        }
        XCTAssertTrue(copy.holdsSourceRange)
        XCTAssertFalse(copy === node)
    }

    func testCacheVerificationIsOnUnderXCTest() {
        XCTAssertTrue(blankLinedDocument().saver.verifiesCache)
        let writer = XoppWriter()
        writer.verifiesCache = false
        XCTAssertFalse(writer.verifiesCache)
    }

    func testOwnedTextEscapesCleanRuns() {
        let raw = String(repeating: "A", count: 20_000) + " & <x>" + String(repeating: "B", count: 8)
        let root = XmlElement(name: "xournal", children: [
            .element(XmlElement(name: "text", children: [.text(XmlText(raw))])),
        ])
        let saved = String(decoding: serializeXml(XmlDocument(declaration: xoppDeclaration, root: root)), as: UTF8.self)
        XCTAssertTrue(saved.contains(String(repeating: "A", count: 20_000) + " &amp; &lt;x&gt;" + String(repeating: "B", count: 8)))
    }
}
