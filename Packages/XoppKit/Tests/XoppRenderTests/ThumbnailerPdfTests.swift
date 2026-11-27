import CoreGraphics
import Foundation
import ImageIO
import XCTest
import XoppCore
@testable import XoppRender

/// Library covers of PDF notebooks paint the PDF under the ink (E2E 24 Nov 2026: they were ink on white).
final class ThumbnailerPdfTests: XCTestCase {
    func testCoverOfAPdfPageShowsThePdfUnderTheInk() throws {
        let (url, document) = try bluePdfNotebook()
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try PdfDocumentHandle(url: url)
        let snapshot = PageSnapshot(page: document.pages[0])

        let withPdf = try XCTUnwrap(Thumbnailer.png(
            snapshot: snapshot,
            width: 240,
            cache: ImageCache(),
            assets: PdfAssetBag(),
            pdfDocument: handle
        ))
        let centre = try pixel(withPdf, atFractionX: 0.5, y: 0.5)
        XCTAssertLessThan(centre.r, 90, "centre \(centre)")
        XCTAssertGreaterThan(centre.b, 150, "centre \(centre)")

        // Without the handle the same page is white, which is what the library showed before.
        let withoutPdf = try XCTUnwrap(Thumbnailer.png(
            snapshot: snapshot,
            width: 240,
            cache: ImageCache(),
            assets: PdfAssetBag(),
            pdfDocument: nil
        ))
        let blank = try pixel(withoutPdf, atFractionX: 0.5, y: 0.5)
        XCTAssertGreaterThan(blank.r, 240, "blank \(blank)")
        XCTAssertGreaterThan(blank.b, 240, "blank \(blank)")
    }

    func testCoverOfAPlainPageIgnoresTheHandle() throws {
        let (url, _) = try bluePdfNotebook()
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try PdfDocumentHandle(url: url)
        let plain = blankDocument(style: .plain, orientation: .portrait)
        let snapshot = PageSnapshot(page: plain.pages[0])
        XCTAssertNil(Thumbnailer.pdfPaint(snapshot: snapshot, handle: handle, scale: 0.5))
        let png = try XCTUnwrap(Thumbnailer.png(
            snapshot: snapshot,
            width: 120,
            cache: ImageCache(),
            assets: PdfAssetBag(),
            pdfDocument: handle
        ))
        let centre = try pixel(png, atFractionX: 0.5, y: 0.5)
        XCTAssertGreaterThan(centre.b, 240, "centre \(centre)")
        XCTAssertGreaterThan(centre.r, 240, "centre \(centre)")
    }

    func testPageIndexPastThePdfsEndDrawsWithoutTheBackdrop() throws {
        let (url, _) = try bluePdfNotebook()
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try PdfDocumentHandle(url: url)
        let document = documentFromPdf(filename: "Blue.pdf", pages: [
            (width: a4Width, height: a4Height),
            (width: a4Width, height: a4Height),
        ])
        let second = PageSnapshot(page: document.pages[1])
        XCTAssertNil(Thumbnailer.pdfPaint(snapshot: second, handle: handle, scale: 0.5))
    }

    // MARK: - Helpers

    private func bluePdfNotebook() throws -> (URL, XoppDocument) {
        let image = try solidImage(width: 400, height: 560, r: 30, g: 80, b: 220)
        let data = try PhotosPdfBuilder.makePDF(cgImages: [image])
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("thumb-pdf-\(UUID().uuidString).pdf")
        try data.write(to: url)
        let handle = try PdfDocumentHandle(url: url)
        let sizes = handle.pageSizes.map { (width: $0.width, height: $0.height) }
        return (url, documentFromPdf(filename: "Blue.pdf", pages: sizes))
    }

    private func solidImage(width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8) throws -> CGImage {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        ctx.setFillColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(ctx.makeImage())
    }

    private func pixel(_ png: Data, atFractionX fx: Double, y fy: Double) throws -> (r: UInt8, g: UInt8, b: UInt8) {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let drawn: Bool = bytes.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        XCTAssertTrue(drawn)
        let x = min(width - 1, Int(Double(width) * fx))
        let y = min(height - 1, Int(Double(height) * fy))
        let offset = (y * width + x) * 4
        return (bytes[offset], bytes[offset + 1], bytes[offset + 2])
    }
}
