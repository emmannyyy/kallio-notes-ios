import CoreGraphics
import Foundation
import ImageIO
import KallioKit
import XCTest
import XoppCore
import XoppKallio

class KallioBridgeTestCase: XCTestCase {
    private(set) var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("kallio-bridge-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func file(_ name: String = "note.kallio") -> URL {
        folder.appendingPathComponent(name)
    }

    func input(
        _ title: String = "Notes",
        bookmarks: [String: String] = [:],
        pdf: URL? = nil,
        cover: (data: Data, pageEtagSource: Int)? = nil
    ) -> KallioSaveInput {
        KallioSaveInput(title: title, bookmarks: bookmarks, pdf: pdf, cover: cover, generator: "tests")
    }

    /// Plans, writes and records one save. Fails when there is nothing to save.
    @discardableResult
    func save(
        _ notebook: KallioNotebook,
        _ saveInput: KallioSaveInput? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> KallioSaveResult {
        let plan = try XCTUnwrap(
            try notebook.planSave(saveInput ?? input(notebook.title, bookmarks: notebook.bookmarks)),
            "nothing to save",
            file: file,
            line: line
        )
        let result = try plan.write()
        notebook.didSave(result, plan: plan)
        return result
    }

    func loadAll(_ document: XoppDocument) {
        for page in document.pages { page.load() }
    }

    /// The reference checker. Call it last: without python3 it skips the test.
    func assertPassesCheck(_ url: URL, file: StaticString = #filePath, line: UInt = #line) throws {
        #if os(macOS)
        let python = "/usr/bin/python3"
        let tool = "/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-tools/kallio.py"
        guard FileManager.default.isExecutableFile(atPath: python), FileManager.default.fileExists(atPath: tool) else {
            throw XCTSkip("python3 or kallio.py is missing")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = ["-I", tool, "check", url.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, String(decoding: output, as: UTF8.self), file: file, line: line)
        #endif
    }
}

// MARK: - Documents

/// A `.xopp` document from the inner XML of each page's layers.
func xoppDocument(layers: [String]) throws -> XoppDocument {
    var xml = "<?xml version=\"1.0\" standalone=\"no\"?>\n<xournal creator=\"test\" fileversion=\"4\">\n"
    for layer in layers {
        xml += "<page width=\"595\" height=\"842\">"
        xml += "<background type=\"solid\" color=\"#ffffffff\" style=\"lined\"/>"
        xml += "<layer>\(layer)</layer></page>\n"
    }
    xml += "</xournal>\n"
    return try read(data: Data(xml.utf8))
}

func strokesXml(_ count: Int, seed: Int = 0) -> String {
    (0..<count).map { index in
        let y = 20 + index * 12
        return "<stroke tool=\"pen\" color=\"#000000ff\" width=\"1.41\">"
            + "\(30 + seed % 40).5 \(y) 120.25 \(y + 4) 200 \(y + 1).75 260.1 \(y + 9)</stroke>"
    }.joined()
}

func testStroke(_ points: [(Double, Double)] = [(10, 10), (60, 40), (90, 30)]) -> Stroke {
    Stroke(
        tool: "pen",
        color: black,
        width: 2,
        points: points.map { StrokePoint(x: $0.0, y: $0.1, z: -1) }
    )
}

// MARK: - Pictures

func testPicture(_ type: String, red: CGFloat, size: Int = 8) throws -> Data {
    let context = try XCTUnwrap(CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    context.setFillColor(red: red, green: 0.4, blue: 0.2, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    let image = try XCTUnwrap(context.makeImage())
    let out = NSMutableData()
    let destination = try XCTUnwrap(CGImageDestinationCreateWithData(out, type as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
    return out as Data
}

func testImage(_ bytes: Data, x: Double, latex: String? = nil) -> Element {
    .image(ImageBox(
        kind: latex == nil ? .image : .teximage,
        matrix: .translation(x: x, y: 40),
        legacy: nil,
        payload: PayloadRef(XmlText(bytes.base64EncodedString())),
        latex: latex
    ))
}

func testPdf(pages: Int, to url: URL) throws {
    var box = CGRect(x: 0, y: 0, width: 200, height: 300)
    let context = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
    for index in 0..<pages {
        context.beginPDFPage(nil)
        context.fill(CGRect(x: 20, y: 20 + index * 30, width: 100, height: 20))
        context.endPDFPage()
    }
    context.closePDF()
}

// MARK: - Comparing

func assertClose(
    _ a: XoppDocument,
    _ b: XoppDocument,
    tolerance: Double = 0.006,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    XCTAssertEqual(a.pages.count, b.pages.count, "page count", file: file, line: line)
    for (pageIndex, (left, right)) in zip(a.pages, b.pages).enumerated() {
        let page = "page \(pageIndex)"
        XCTAssertEqual(left.width, right.width, accuracy: tolerance, "\(page) width", file: file, line: line)
        XCTAssertEqual(left.height, right.height, accuracy: tolerance, "\(page) height", file: file, line: line)
        assertSameBackground(left.background, right.background, page, file: file, line: line)
        XCTAssertEqual(left.layers.count, right.layers.count, "\(page) layers", file: file, line: line)
        for (layerIndex, (l, r)) in zip(left.layers, right.layers).enumerated() {
            let layer = "\(page) layer \(layerIndex)"
            XCTAssertEqual(l.name ?? "", r.name ?? "", "\(layer) name", file: file, line: line)
            XCTAssertEqual(l.visible, r.visible, "\(layer) visible", file: file, line: line)
            XCTAssertEqual(l.elements.count, r.elements.count, "\(layer) elements", file: file, line: line)
            for (index, (one, two)) in zip(l.elements, r.elements).enumerated() {
                assertSameElement(one, two, "\(layer) element \(index)", tolerance: tolerance, file: file, line: line)
            }
        }
    }
}

private func assertSameBackground(
    _ a: Background,
    _ b: Background,
    _ label: String,
    file: StaticString,
    line: UInt
) {
    switch (a, b) {
    case (.solid, .solid):
        XCTAssertEqual(a, b, "\(label) paper", file: file, line: line)
    case (.pdf(let i, let name, _), .pdf(let j, let other, _)):
        XCTAssertEqual(i, j, "\(label) PDF page", file: file, line: line)
        // `.xopp` names the file on the first PDF page only, and `domain` is not stored.
        if let name { XCTAssertEqual(name, other, "\(label) PDF name", file: file, line: line) }
    case (.pixmap(let name, _), .pixmap(let other, _)):
        XCTAssertEqual(name ?? "", other ?? "", "\(label) image name", file: file, line: line)
    default:
        XCTFail("\(label) background \(a) != \(b)", file: file, line: line)
    }
}

private func assertSameElement(
    _ a: Element,
    _ b: Element,
    _ label: String,
    tolerance: Double,
    file: StaticString,
    line: UInt
) {
    XCTAssertEqual(a.kind, b.kind, "\(label) kind", file: file, line: line)
    switch (a, b) {
    case (.stroke(let s), .stroke(let t)):
        XCTAssertEqual(s.tool, t.tool, "\(label) tool", file: file, line: line)
        XCTAssertEqual(s.color, t.color, "\(label) colour", file: file, line: line)
        XCTAssertEqual(s.width, t.width, accuracy: 0.001, "\(label) width", file: file, line: line)
        XCTAssertEqual(s.fill, t.fill, "\(label) fill", file: file, line: line)
        XCTAssertEqual(s.cap, t.cap, "\(label) cap", file: file, line: line)
        XCTAssertEqual(s.dashes.count, t.dashes.count, "\(label) dashes", file: file, line: line)
        for (x, y) in zip(s.dashes, t.dashes) {
            XCTAssertEqual(x, y, accuracy: 0.001, "\(label) dash", file: file, line: line)
        }
        XCTAssertEqual(s.kshape ?? "", t.kshape ?? "", "\(label) shape", file: file, line: line)
        XCTAssertEqual(s.fn ?? "", t.fn ?? "", "\(label) fn", file: file, line: line)
        XCTAssertEqual(s.ts ?? "", t.ts ?? "", "\(label) ts", file: file, line: line)
        XCTAssertEqual(s.points.count, t.points.count, "\(label) points", file: file, line: line)
        for (p, q) in zip(s.points, t.points) {
            XCTAssertEqual(p.x, q.x, accuracy: tolerance, "\(label) x", file: file, line: line)
            XCTAssertEqual(p.y, q.y, accuracy: tolerance, "\(label) y", file: file, line: line)
            XCTAssertEqual(p.z, q.z, accuracy: 0.001, "\(label) z", file: file, line: line)
        }
    case (.text(let s), .text(let t)):
        XCTAssertEqual(s.kind, t.kind, "\(label) kind", file: file, line: line)
        XCTAssertEqual(s.font, t.font, "\(label) font", file: file, line: line)
        XCTAssertEqual(s.size, t.size, accuracy: tolerance, "\(label) size", file: file, line: line)
        XCTAssertEqual(s.color, t.color, "\(label) colour", file: file, line: line)
        assertSameMatrix(s.matrix, t.matrix, label, tolerance: tolerance, file: file, line: line)
        XCTAssertEqual(s.text, t.text, "\(label) text", file: file, line: line)
        XCTAssertEqual(s.wrap, t.wrap, "\(label) wrap", file: file, line: line)
        XCTAssertEqual(s.align, t.align, "\(label) align", file: file, line: line)
        XCTAssertEqual(s.justify, t.justify, "\(label) justify", file: file, line: line)
        XCTAssertEqual(s.url ?? "", t.url ?? "", "\(label) url", file: file, line: line)
        XCTAssertEqual(s.fn ?? "", t.fn ?? "", "\(label) fn", file: file, line: line)
        XCTAssertEqual(s.ts ?? "", t.ts ?? "", "\(label) ts", file: file, line: line)
    case (.image(let s), .image(let t)):
        XCTAssertEqual(s.kind, t.kind, "\(label) kind", file: file, line: line)
        XCTAssertEqual(s.matrix == nil, t.matrix == nil, "\(label) matrix", file: file, line: line)
        if let m = s.matrix, let n = t.matrix {
            assertSameMatrix(m, n, label, tolerance: tolerance, file: file, line: line)
        }
        if s.matrix == nil { XCTAssertEqual(s.legacy, t.legacy, "\(label) frame", file: file, line: line) }
        XCTAssertEqual(s.latex, t.latex, "\(label) latex", file: file, line: line)
        XCTAssertEqual(s.attachment, t.attachment, "\(label) attachment", file: file, line: line)
        XCTAssertEqual(s.payload.decodedData(), t.payload.decodedData(), "\(label) bytes", file: file, line: line)
    case (.unknown(let name, let node), .unknown(let other, let otherNode)):
        XCTAssertEqual(name, other, "\(label) name", file: file, line: line)
        XCTAssertEqual(serializeElement(node), serializeElement(otherNode), "\(label) XML", file: file, line: line)
    default:
        XCTFail("\(label): \(a.kind) != \(b.kind)", file: file, line: line)
    }
}

private func assertSameMatrix(
    _ m: Matrix,
    _ n: Matrix,
    _ label: String,
    tolerance: Double,
    file: StaticString,
    line: UInt
) {
    for (x, y) in zip([m.xx, m.yx, m.xy, m.yy, m.x, m.y], [n.xx, n.yx, n.xy, n.yy, n.x, n.y]) {
        XCTAssertEqual(x, y, accuracy: tolerance, "\(label) matrix", file: file, line: line)
    }
}
