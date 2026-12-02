import CoreGraphics
import ImageIO
import XCTest
import XoppCore
@testable import XoppLatex

final class LatexRendererTests: XCTestCase {
    func testCommonFormulasRenderWithSensibleSizes() {
        let samples = [
            "x^{2}",
            "\\frac{1}{2}",
            "\\sqrt{x}",
            "\\begin{aligned} a &= b \\\\ c &= d \\end{aligned}",
            "\\text{hello}",
        ]
        for source in samples {
            switch LatexRenderer.render(source) {
            case .failure(let message):
                XCTFail("\(source): \(message)")
            case .image(let raster):
                XCTAssertGreaterThan(raster.png.count, 32, source)
                XCTAssertGreaterThan(raster.pixelWidth, 8, source)
                XCTAssertGreaterThan(raster.pixelHeight, 8, source)
                XCTAssertLessThan(raster.pointWidth, 400, source)
                XCTAssertLessThan(raster.pointHeight, 200, source)
                XCTAssertEqual(raster.pointWidth, Double(raster.pixelWidth) / LatexRenderer.renderScale, accuracy: 0.01)
                XCTAssertEqual(raster.png[0], 0x89)
                XCTAssertEqual(raster.png[1], 0x50)
            }
        }
    }

    func testUnknownCommandReturnsAnError() {
        switch LatexRenderer.render("\\notacommand{x}") {
        case .failure(let message):
            XCTAssertFalse(message.isEmpty)
        case .image:
            XCTFail("an unknown command rendered")
        }
    }

    func testTexImageNodeRoundTrips() throws {
        let raster = try XCTUnwrap(raster("x^{2}"))
        let element = createTexImage(
            latex: "x^{2}",
            left: 40,
            top: 50,
            cssWidth: raster.pointWidth,
            cssHeight: raster.pointHeight,
            pngWidth: Double(raster.pixelWidth),
            pngHeight: Double(raster.pixelHeight),
            png: raster.png
        )
        guard case .image(let box) = element else { return XCTFail("expected a teximage") }
        let node = imageToNode(box)
        XCTAssertEqual(node.name, "teximage")
        XCTAssertEqual(node.attrs.map(\.name), ["text", "left", "top", "right", "bottom", "natural_size"])
        XCTAssertEqual(node.value(forAttribute: "text"), "x^{2}")
        let back = try roundTrip(node)
        guard case .image(let parsed) = back else { return XCTFail("expected a teximage") }
        XCTAssertEqual(parsed.kind, .teximage)
        XCTAssertEqual(parsed.latex, "x^{2}")
        XCTAssertEqual(parsed.legacy?.left, 40)
        XCTAssertEqual(parsed.legacy?.top, 50)
        XCTAssertEqual(parsed.payload.text, raster.png.base64EncodedString())

        let document = blankLinedDocument()
        _ = try insertElements(document, pageIndex: 0, elements: [element])
        let folder = URL(fileURLWithPath: "/tmp/xournal-m4h", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try document.saver.write(document).write(to: folder.appendingPathComponent("latex.xopp"))
    }

    /// Constructs an H2 paper actually uses. The assertion records what SwiftMath 1.7.3 rejects.
    func testCoverageOfH2Constructs() {
        let supported = [
            "\\vec{v}",
            "\\hat{x}",
            "\\overline{z}",
            "\\binom{n}{k}",
            "\\mathbb{R}",
            "\\int_{0}^{1} x \\, dx",
            "\\sum_{n=1}^{\\infty} n",
            "\\left( \\frac{1}{2} \\right)",
            "\\begin{cases} x & x > 0 \\\\ -x & x \\le 0 \\end{cases}",
            "\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}",
        ]
        for source in supported {
            if case .failure(let message) = LatexRenderer.render(source) {
                XCTFail("\(source) failed: \(message)")
            }
        }
        let missing = ["\\cancel{x}", "\\begin{array}{cc} a & b \\end{array}"]
        for source in missing {
            if case .image = LatexRenderer.render(source) {
                XCTFail("\(source) rendered; the gap list is stale")
            }
        }
    }

    func testDisplayFractionAndArrowRender() {
        XCTAssertEqual(LatexRenderer.prepare("\\dfrac{1}{2}"), "\\frac{1}{2}")
        XCTAssertEqual(LatexRenderer.prepare("\\tfrac{a}{b}"), "\\frac{a}{b}")
        XCTAssertEqual(LatexRenderer.prepare("\\overrightarrow{x}"), "\\vec{x}")
        XCTAssertEqual(LatexRenderer.prepare("\\overrightarrow{AB}"), "\\vec{AB}")
        XCTAssertEqual(LatexRenderer.prepare("\\frac{1}{2}"), "\\frac{1}{2}")
        for source in ["\\dfrac{1}{2}", "\\tfrac{a}{b}", "\\overrightarrow{x}", "\\overrightarrow{AB}"] {
            if case .failure(let message) = LatexRenderer.render(source) {
                XCTFail("\(source): \(message)")
            }
        }
    }

    func testFormulaRendersInRequestedColour() throws {
        guard case .image(let raster) = LatexRenderer.render("E=mc^{2}", color: Rgba(r: 0xff, g: 0x00, b: 0x00)) else {
            XCTFail("Expected rendered red formula")
            return
        }
        guard let source = CGImageSourceCreateWithData(raster.png as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            XCTFail("Could not decode formula PNG")
            return
        }
        var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
        let ctx = try XCTUnwrap(CGContext(
            data: &bytes,
            width: cg.width,
            height: cg.height,
            bitsPerComponent: 8,
            bytesPerRow: cg.width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        var rSum = 0, bSum = 0, n = 0
        for i in stride(from: 0, to: bytes.count, by: 4) where bytes[i + 3] > 128 {
            let a = Int(bytes[i + 3])
            rSum += min(255, Int(bytes[i]) * 255 / a)
            bSum += min(255, Int(bytes[i + 2]) * 255 / a)
            n += 1
        }
        XCTAssertGreaterThan(n, 10)
        XCTAssertGreaterThan(rSum / n, bSum / n + 100)
    }

    private func raster(_ source: String) -> LatexRaster? {
        if case .image(let raster) = LatexRenderer.render(source) { return raster }
        return nil
    }

    private func roundTrip(_ node: XmlElement) throws -> Element {
        let saved = serializeXml(XmlDocument(
            declaration: nil,
            root: XmlElement(name: "xournal", children: [.element(node)])
        ))
        let parsed = try parseXml(saved)
        let child = try XCTUnwrap(parsed.root.children.compactMap(\.element).first)
        return try parseElement(child)
    }
}
