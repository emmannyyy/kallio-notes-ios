import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
import XoppCore
@testable import XoppRender

final class PhotosPdfBuilderTests: XCTestCase {
    func testPageSizeFitsA4AndPreservesAspectRatio() {
        let portrait = PhotosPdfBuilder.pageSize(pixelWidth: 1200, pixelHeight: 1600)
        XCTAssertEqual(portrait.width, a4Width, accuracy: 1e-6)
        XCTAssertEqual(portrait.height, a4Height, accuracy: 1e-6)
        let portraitRect = PhotosPdfBuilder.imageRect(pixelWidth: 1200, pixelHeight: 1600)
        XCTAssertEqual(portraitRect.width / portraitRect.height, 1200.0 / 1600.0, accuracy: 1e-6)
        XCTAssertEqual(portraitRect.midX, a4Width / 2, accuracy: 1e-6)
        XCTAssertEqual(portraitRect.midY, a4Height / 2, accuracy: 1e-6)

        let landscape = PhotosPdfBuilder.pageSize(pixelWidth: 2000, pixelHeight: 1000)
        XCTAssertEqual(landscape.width, a4Height, accuracy: 1e-6)
        XCTAssertEqual(landscape.height, a4Width, accuracy: 1e-6)
        let landscapeRect = PhotosPdfBuilder.imageRect(pixelWidth: 2000, pixelHeight: 1000)
        XCTAssertEqual(landscapeRect.width / landscapeRect.height, 2.0, accuracy: 1e-6)
        XCTAssertEqual(landscapeRect.midX, a4Height / 2, accuracy: 1e-6)
        XCTAssertEqual(landscapeRect.midY, a4Width / 2, accuracy: 1e-6)

        let square = PhotosPdfBuilder.pageSize(pixelWidth: 1000, pixelHeight: 1000)
        XCTAssertEqual(square.width, a4Width, accuracy: 1e-6)
        XCTAssertEqual(square.height, a4Height, accuracy: 1e-6)
        let squareRect = PhotosPdfBuilder.imageRect(pixelWidth: 1000, pixelHeight: 1000)
        XCTAssertEqual(squareRect.width, a4Width, accuracy: 1e-6)
        XCTAssertEqual(squareRect.height, a4Width, accuracy: 1e-6)

        XCTAssertEqual(PhotosPdfBuilder.notebookTitle(fromSuggestedName: "IMG_0412.jpg"), "IMG_0412")
        XCTAssertEqual(PhotosPdfBuilder.notebookTitle(fromSuggestedName: nil), "Photos")
        XCTAssertEqual(PhotosPdfBuilder.notebookTitle(fromSuggestedName: "   "), "Photos")
    }

    func testThreePhotosProduceThreePagePdfNotebookThatSavesReloadsAndExports() throws {
        let img1 = try makeSolidPNG(width: 600, height: 800, r: 230, g: 60, b: 60)
        let img2 = try makeSolidPNG(width: 800, height: 500, r: 50, g: 150, b: 220)
        let img3 = try makeSolidPNG(width: 500, height: 750, r: 60, g: 185, b: 100)

        var progress: [(Int, Int)] = []
        let pdfData = try PhotosPdfBuilder.makePDF(imageData: [img1, img2, img3]) { index, count in
            progress.append((index, count))
        }
        XCTAssertEqual(progress.count, 3)
        XCTAssertEqual(progress.last?.0, 3)
        XCTAssertEqual(progress.last?.1, 3)

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("photos-test-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try pdfData.write(to: tmp)

        let handle = try PdfDocumentHandle(url: tmp)
        XCTAssertEqual(handle.pageCount, 3)
        XCTAssertGreaterThan(handle.pageSizes[0].height, handle.pageSizes[0].width)
        XCTAssertGreaterThan(handle.pageSizes[1].width, handle.pageSizes[1].height)
        XCTAssertGreaterThan(handle.pageSizes[2].height, handle.pageSizes[2].width)

        let sizes = handle.pageSizes.map { (width: $0.width, height: $0.height) }
        let doc = documentFromPdf(filename: "Photos.pdf", pages: sizes)
        let saved = try write(doc)
        let reopened = try read(data: saved)
        XCTAssertEqual(reopened.pages.count, 3)
        XCTAssertEqual(modelSignature(doc), modelSignature(reopened))

        let exported = PdfExporter.makePDF(
            document: reopened,
            pdf: handle,
            cache: ImageCache(),
            assets: PdfAssetBag()
        )
        let provider = try XCTUnwrap(CGDataProvider(data: exported as CFData))
        let exportedPdf = try XCTUnwrap(CGPDFDocument(provider))
        XCTAssertEqual(exportedPdf.numberOfPages, 3)
    }

    func testLargePhotoIsDownscaledToMaxLongSideAndStaysCompact() throws {
        let large = try makeCGImage(width: 4000, height: 3000, r: 40, g: 120, b: 200)
        let pdfData = try PhotosPdfBuilder.makePDF(cgImages: [large], maxLongSide: 2400)
        // A solid 2400x1800 JPEG inside a PDF should be well under 500 KB (uncompressed would be ~17 MB).
        XCTAssertLessThan(pdfData.count, 500_000)

        let provider = try XCTUnwrap(CGDataProvider(data: pdfData as CFData))
        let pdf = try XCTUnwrap(CGPDFDocument(provider))
        XCTAssertEqual(pdf.numberOfPages, 1)
        let box = try XCTUnwrap(pdf.page(at: 1)).getBoxRect(.mediaBox)
        XCTAssertEqual(box.width, a4Height, accuracy: 0.01)
        XCTAssertEqual(box.height, a4Width, accuracy: 0.01)
    }

    func testEmptyAndBadImagesThrowExpectedErrors() {
        XCTAssertThrowsError(try PhotosPdfBuilder.makePDF(imageData: [])) { error in
            XCTAssertEqual(error as? PhotosPdfError, .empty)
        }
        XCTAssertThrowsError(try PhotosPdfBuilder.makePDF(cgImages: [])) { error in
            XCTAssertEqual(error as? PhotosPdfError, .empty)
        }
        XCTAssertThrowsError(try PhotosPdfBuilder.makePDF(imageData: [Data("not-an-image".utf8)])) { error in
            XCTAssertEqual(error as? PhotosPdfError, .unreadableImage(0))
        }
    }

    private func makeCGImage(width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8) throws -> CGImage {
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

    private func makeSolidPNG(width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8) throws -> Data {
        let image = try makeCGImage(width: width, height: height, r: r, g: g, b: b)
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }
}
