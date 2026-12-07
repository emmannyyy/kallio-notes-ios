import CoreGraphics
import XCTest
import XoppCore
import XoppLatex
@testable import XoppRender

/// TEX-02: a stored formula is redrawn from its source when the page shows it magnified.
final class FormulaPainterTests: XCTestCase {
    private let latex = "\\frac{a}{b} = \\sqrt{x^2 + 1}"
    private let red = Rgba(r: 0xdc, g: 0x26, b: 0x26)

    func testZoomedPageDrawsVectorsInTheSameFrame() throws {
        let raster = try raster(latex, color: red)
        let box = try texBox(raster, latex: latex)
        let vectors = try draw(box, scale: 12)
        let plain = try draw(try texBox(raster, latex: nil), scale: 12)
        // Same place and size …
        let a = try XCTUnwrap(inkBounds(vectors))
        let b = try XCTUnwrap(inkBounds(plain))
        XCTAssertEqual(a.minX, b.minX, accuracy: 8)
        XCTAssertEqual(a.maxX, b.maxX, accuracy: 8)
        XCTAssertEqual(a.minY, b.minY, accuracy: 8)
        XCTAssertEqual(a.maxY, b.maxY, accuracy: 8)
        // … with far crisper edges than the 3× PNG stretched to 12×.
        XCTAssertLessThan(greyShare(vectors), greyShare(plain) * 0.6, "\(greyShare(vectors)) \(greyShare(plain))")
    }

    func testColourComesFromTheStoredPicture() throws {
        let raster = try raster(latex, color: red)
        let image = try XCTUnwrap(ImageDecoder.decode(raster.png))
        guard case .bitmap(let cg, _, _) = image else { return XCTFail("not a bitmap") }
        let ink = try XCTUnwrap(FormulaPainter.inkColour(of: cg))
        XCTAssertEqual(Int(ink.r), 0xdc, accuracy: 6)
        XCTAssertEqual(Int(ink.g), 0x26, accuracy: 6)
        XCTAssertEqual(Int(ink.b), 0x26, accuracy: 6)
    }

    func testZoomedOutKeepsTheStoredPicture() throws {
        let raster = try raster(latex, color: red)
        let vectors = try draw(try texBox(raster, latex: latex), scale: 1)
        let plain = try draw(try texBox(raster, latex: nil), scale: 1)
        XCTAssertEqual(vectors.bytes, plain.bytes)
    }

    func testUnreadableSourceKeepsTheStoredPicture() throws {
        let raster = try raster(latex, color: red)
        for source in ["\\cancel{x}", "\\usepackage{tikz}", "\\color{#ff0000}{x}"] {
            let drawn = try draw(try texBox(raster, latex: source), scale: 12)
            let plain = try draw(try texBox(raster, latex: nil), scale: 12)
            XCTAssertEqual(drawn.bytes, plain.bytes, source)
        }
    }

    /// A picture whose shape does not match (another LaTeX engine made it) is left alone.
    func testDifferentShapeKeepsTheStoredPicture() throws {
        let raster = try raster(latex, color: red)
        let drawn = try draw(try texBox(raster, latex: "x"), scale: 12)
        let plain = try draw(try texBox(raster, latex: nil), scale: 12)
        XCTAssertEqual(drawn.bytes, plain.bytes)
        XCTAssertFalse(FormulaPainter.sameShape(width: 100, height: 100, as: (width: 50, height: 20)))
        XCTAssertTrue(FormulaPainter.sameShape(width: 150, height: 61, as: (width: 50, height: 20)))
    }

    /// The formulas the old renderer stored (2× stretched to 3×, rounded up to half points)
    /// still count as the same shape, so notebooks made before this change sharpen too.
    func testOldPictureSizesStillMatch() throws {
        for source in [latex, "x^2", "-", "E = mc^2", "\\int_0^1 x^2\\,dx = \\frac{1}{3}"] {
            guard case .layout(let layout) = LatexRenderer.layout(source) else { return XCTFail(source) }
            let oldWidth = (((layout.width * 2).rounded(.up) / 2) * 3).rounded(.up)
            let oldHeight = (((layout.height * 2).rounded(.up) / 2) * 3).rounded(.up)
            XCTAssertTrue(
                FormulaPainter.sameShape(width: oldWidth, height: oldHeight, as: LatexRenderer.pageBox(layout)),
                source
            )
        }
    }

    func testPdfExportDrawsTheFormulaAsVectors() throws {
        let raster = try raster(latex, color: red)
        let document = blankLinedDocument()
        let element = createTexImage(
            latex: latex, left: 40, top: 40,
            cssWidth: raster.pointWidth, cssHeight: raster.pointHeight,
            pngWidth: Double(raster.pixelWidth), pngHeight: Double(raster.pixelHeight), png: raster.png
        )
        _ = try insertElements(document, pageIndex: 0, elements: [element])
        let data = PdfExporter.makePDF(document: document, pdf: nil, cache: ImageCache(), assets: PdfAssetBag())
        // No bitmap in the file: the formula went in as glyphs and rules.
        XCTAssertNil(data.range(of: Data("/Subtype /Image".utf8)))
        XCTAssertNotNil(data.range(of: Data("/Font".utf8)))
    }

    // MARK: -

    private struct Canvas {
        var bytes: [UInt8]
        var width: Int
        var height: Int
    }

    private func raster(_ source: String, color: Rgba) throws -> LatexRaster {
        switch LatexRenderer.render(source, color: color) {
        case .failure(let message):
            throw NSError(domain: message, code: 1)
        case .image(let raster):
            return raster
        }
    }

    private func texBox(_ raster: LatexRaster, latex: String?) throws -> ImageBox {
        let element = createTexImage(
            latex: latex ?? "", left: 2, top: 2,
            cssWidth: raster.pointWidth, cssHeight: raster.pointHeight,
            pngWidth: Double(raster.pixelWidth), pngHeight: Double(raster.pixelHeight), png: raster.png
        )
        guard case .image(let box) = element else { throw NSError(domain: "box", code: 1) }
        return box
    }

    /// The box on a clear y-down bitmap at `scale` pixels per point.
    private func draw(_ box: ImageBox, scale: Double) throws -> Canvas {
        let frame = try XCTUnwrap(box.legacy)
        let width = Int((frame.right + 2) * scale)
        let height = Int((frame.bottom + 2) * scale)
        let bitmap = try XCTUnwrap(BitmapContext(width: width, height: height))
        bitmap.setPageTransform(scaleX: scale, scaleY: scale, originX: 0, originY: 0)
        ImagePainter.draw(box, in: bitmap.context, cache: ImageCache())
        let image = try XCTUnwrap(bitmap.makeImage())
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        try bytes.withUnsafeMutableBytes { raw in
            let context = try XCTUnwrap(CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return Canvas(bytes: bytes, width: width, height: height)
    }

    private func inkBounds(_ canvas: Canvas) -> CGRect? {
        var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
        for y in 0..<canvas.height {
            for x in 0..<canvas.width where canvas.bytes[(y * canvas.width + x) * 4 + 3] > 96 {
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private func greyShare(_ canvas: Canvas) -> Double {
        var ink = 0
        var grey = 0
        for index in stride(from: 3, to: canvas.bytes.count, by: 4) where canvas.bytes[index] > 16 {
            ink += 1
            if canvas.bytes[index] < 240 { grey += 1 }
        }
        return ink > 0 ? Double(grey) / Double(ink) : 0
    }
}
