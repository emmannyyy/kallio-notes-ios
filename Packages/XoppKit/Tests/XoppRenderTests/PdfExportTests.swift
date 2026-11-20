import CoreGraphics
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import XCTest
import XoppCore
@testable import XoppRender

final class PdfExportTests: XCTestCase {
    func testPageCountAndSize() throws {
        let document = try twoPages()
        _ = try insertStroke(document, pageIndex: 0, stroke: pen(y: 150, red: 255, green: 0, blue: 0))
        _ = try insertStroke(document, pageIndex: 1, stroke: pen(y: 400, red: 0, green: 0, blue: 255))
        let data = PdfExporter.makePDF(document: document, pdf: nil, cache: ImageCache(), assets: PdfAssetBag())
        XCTAssertEqual(data.prefix(2), Data("%P".utf8))
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(pdf.pageCount, 2)
        let first = try XCTUnwrap(pdf.page(at: 0)?.bounds(for: .mediaBox))
        let second = try XCTUnwrap(pdf.page(at: 1)?.bounds(for: .mediaBox))
        XCTAssertEqual(first.width, 595, accuracy: 0.5)
        XCTAssertEqual(first.height, 842, accuracy: 0.5)
        XCTAssertEqual(second.width, 400, accuracy: 0.5)
        XCTAssertEqual(second.height, 300, accuracy: 0.5)
        XCTAssertGreaterThan(data.count, 500)
    }

    func testHiddenLayerIsLeftOut() throws {
        let hiddenStroke = pen(y: 40, red: 255, green: 0, blue: 0)
        let shown = pen(y: 80, red: 0, green: 0, blue: 255)
        let page = Page(
            width: 200,
            height: 120,
            background: .solid(color: white, style: "plain", config: ""),
            layers: [
                Layer(name: nil, elements: [.stroke(hiddenStroke)], node: XmlElement(name: "layer"), visible: false),
                Layer(name: nil, elements: [.stroke(shown)], node: XmlElement(name: "layer"), visible: true),
            ],
            node: XmlElement(name: "page")
        )
        let document = try document(pages: [page])
        let data = PdfExporter.makePDF(document: document, pdf: nil, cache: ImageCache(), assets: PdfAssetBag())
        let raster = try XCTUnwrap(rasterize(data, page: 0))
        let red = raster.pixel(x: 40, y: 40)
        let blue = raster.pixel(x: 40, y: 80)
        XCTAssertGreaterThan(Int(red.r), 240)
        XCTAssertGreaterThan(Int(red.g), 240)
        XCTAssertGreaterThan(Int(blue.b), 180)
        XCTAssertLessThan(Int(blue.r), 40)
    }

    func testExportedPageMatchesTheDirectRender() throws {
        let page = Page(
            width: 180,
            height: 100,
            background: .solid(color: white, style: "plain", config: ""),
            layers: [
                Layer(
                    name: nil,
                    elements: [.stroke(pen(y: 40, red: 220, green: 20, blue: 20))],
                    node: XmlElement(name: "layer")
                ),
            ],
            node: XmlElement(name: "page")
        )
        let document = try document(pages: [page])
        let cache = ImageCache()
        let assets = PdfAssetBag()
        let data = PdfExporter.makePDF(document: document, pdf: nil, cache: cache, assets: assets)
        let exported = try XCTUnwrap(rasterize(data, page: 0))
        let direct = try XCTUnwrap(BitmapContext(width: 180, height: 100))
        PageRenderer.render(
            snapshot: PageSnapshot(page: page),
            region: CGRect(x: 0, y: 0, width: 180, height: 100),
            scale: 1,
            into: direct,
            cache: ImageCache(),
            assets: assets
        )
        let fraction = PixelCompare.mismatchFraction(
            exported,
            direct,
            in: CGRect(x: 0, y: 0, width: 180, height: 100),
            channelThreshold: 8
        )
        print(String(format: "m3b export vs render %.4f%%", fraction * 100))
        XCTAssertLessThan(fraction, 0.01)
    }

    func testTextIsSelectableAndHighlighterDoesNotHideIt() throws {
        let text = TextBox(
            kind: .text,
            font: "Sans",
            size: 18,
            color: Rgba(r: 0, g: 0, b: 0),
            matrix: Matrix.translation(x: 40, y: 70),
            text: "Hello ticks"
        )
        let highlighter = Stroke(
            tool: "highlighter",
            color: Rgba(r: 255, g: 255, b: 0),
            width: 14,
            points: [
                StrokePoint(x: 36, y: 78, z: -1),
                StrokePoint(x: 160, y: 78, z: -1),
            ]
        )
        let page = Page(
            width: 300,
            height: 160,
            background: .solid(color: white, style: "plain", config: ""),
            layers: [
                Layer(name: nil, elements: [.text(text), .stroke(highlighter)], node: XmlElement(name: "layer")),
            ],
            node: XmlElement(name: "page")
        )
        let data = PdfExporter.makePDF(
            document: try document(pages: [page]),
            pdf: nil,
            cache: ImageCache(),
            assets: PdfAssetBag()
        )
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        let string = pdf.page(at: 0)?.string ?? ""
        XCTAssertTrue(string.contains("Hello"), "extracted \(string)")
        let raw = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(data.range(of: Data("Multiply".utf8)) != nil || raw.contains("Multiply"))
    }

    func testScannedExportStaysNearTheSourceSize() throws {
        let jpeg = try solidJPEG(width: 2480, height: 3508)
        let source = scannedPDF(pageCount: 2, jpeg: jpeg, pageWidth: 595.2, pageHeight: 841.9)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("xournal-scan-\(UUID().uuidString).pdf")
        try source.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try PdfDocumentHandle(url: url)
        let document = documentFromPdf(
            filename: "scan.pdf",
            pages: handle.pageSizes.map { (width: $0.width, height: $0.height) }
        )
        let exported = PdfExporter.makePDF(document: document, pdf: handle, cache: ImageCache(), assets: PdfAssetBag())
        let ratio = Double(exported.count) / Double(source.count)
        print(String(format: "m3b scanned export %d bytes, source %d, ratio %.3f", exported.count, source.count, ratio))
        XCTAssertLessThan(ratio, 1.5)
        let pdf = try XCTUnwrap(PDFDocument(data: exported))
        XCTAssertEqual(pdf.pageCount, 2)
    }

    func testThumbnailWidth() throws {
        let page = Page(
            width: 200,
            height: 100,
            background: .solid(color: white, style: "plain", config: ""),
            layers: [],
            node: XmlElement(name: "page")
        )
        let data = try XCTUnwrap(Thumbnailer.png(
            snapshot: PageSnapshot(page: page),
            width: 40,
            cache: ImageCache(),
            assets: PdfAssetBag()
        ))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 40)
        XCTAssertEqual(image.height, 20)
    }

    private func twoPages() throws -> XoppDocument {
        try document(pages: [
            plain(width: 595, height: 842),
            plain(width: 400, height: 300),
        ])
    }

    private func plain(width: Double, height: Double) -> Page {
        Page(
            width: width,
            height: height,
            background: .solid(color: white, style: "plain", config: ""),
            layers: [Layer(name: nil, elements: [], node: XmlElement(name: "layer"))],
            node: XmlElement(name: "page")
        )
    }

    private func document(pages: [Page]) throws -> XoppDocument {
        let root = XmlElement(name: "xournal", attrs: [
            XmlAttr(name: "creator", value: "xournal-ios"),
            XmlAttr(name: "fileversion", value: "4"),
        ])
        return XoppDocument(
            creator: "xournal-ios",
            fileversion: 4,
            title: "T",
            pages: pages,
            xml: XmlDocument(declaration: xoppDeclaration, root: root)
        )
    }

    private func pen(y: Double, red: UInt8, green: UInt8, blue: UInt8) -> Stroke {
        Stroke(
            tool: "pen",
            color: Rgba(r: red, g: green, b: blue),
            width: 4,
            points: [
                StrokePoint(x: 20, y: y, z: -1),
                StrokePoint(x: 160, y: y, z: -1),
            ]
        )
    }

    private func rasterize(_ data: Data, page index: Int) -> BitmapContext? {
        guard let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider),
              let page = document.page(at: index + 1) else { return nil }
        let box = page.getBoxRect(.mediaBox)
        let width = max(1, Int(box.width.rounded()))
        let height = max(1, Int(box.height.rounded()))
        guard let bitmap = BitmapContext(width: width, height: height) else { return nil }
        bitmap.context.saveGState()
        bitmap.context.translateBy(x: 0, y: CGFloat(height))
        bitmap.context.scaleBy(x: 1, y: -1)
        let dest = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
        bitmap.context.concatenate(page.getDrawingTransform(.mediaBox, rect: dest, rotate: 0, preserveAspectRatio: true))
        bitmap.context.drawPDFPage(page)
        bitmap.context.restoreGState()
        return bitmap
    }

    private func solidJPEG(width: Int, height: Int) throws -> Data {
        let bitmap = try XCTUnwrap(BitmapContext(width: width, height: height))
        bitmap.context.setFillColor(red: 0.2, green: 0.45, blue: 0.75, alpha: 1)
        bitmap.context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(
            destination,
            try XCTUnwrap(bitmap.makeImage()),
            [kCGImageDestinationLossyCompressionQuality: 0.4] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else { throw PdfOpenError.unreadable }
        return data as Data
    }

    /// One shared JPEG XObject, the same shape as the M3a scanned fixture, fewer pages.
    private func scannedPDF(pageCount: Int, jpeg: Data, pageWidth: Double, pageHeight: Double) -> Data {
        let content = "q\n\(pageWidth) 0 0 \(pageHeight) 0 0 cm\n/Im0 Do\nQ\n"
        let contentBytes = Data(content.utf8)
        let imageObject = 3 + pageCount
        var objects: [Data] = [Data()]
        objects.append(Data("<< /Type /Catalog /Pages 2 0 R >>".utf8))
        let kids = (0..<pageCount).map { "\(3 + $0) 0 R" }.joined(separator: " ")
        objects.append(Data("<< /Type /Pages /Count \(pageCount) /Kids [\(kids)] >>".utf8))
        for _ in 0..<pageCount {
            let page = """
            << /Type /Page /Parent 2 0 R /MediaBox [0 0 \(pageWidth) \(pageHeight)] /Resources << /XObject << /Im0 \(imageObject) 0 R >> >> /Contents \(imageObject + 1) 0 R >>
            """
            objects.append(Data(page.utf8))
        }
        var image = Data("<< /Type /XObject /Subtype /Image /Width 2480 /Height 3508 /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length \(jpeg.count) >>\nstream\n".utf8)
        image.append(jpeg)
        image.append(Data("\nendstream".utf8))
        objects.append(image)
        objects.append(Data("<< /Length \(contentBytes.count) >>\nstream\n".utf8) + contentBytes + Data("endstream".utf8))
        var file = Data("%PDF-1.4\n".utf8)
        var offsets: [Int] = [0]
        for index in 1..<objects.count {
            offsets.append(file.count)
            file.append(Data("\(index) 0 obj\n".utf8))
            file.append(objects[index])
            file.append(Data("\nendobj\n".utf8))
        }
        let xref = file.count
        var trailer = "xref\n0 \(objects.count)\n0000000000 65535 f \n"
        for index in 1..<objects.count {
            trailer += String(format: "%010d 00000 n \n", offsets[index])
        }
        trailer += "trailer\n<< /Size \(objects.count) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        file.append(Data(trailer.utf8))
        return file
    }
}
