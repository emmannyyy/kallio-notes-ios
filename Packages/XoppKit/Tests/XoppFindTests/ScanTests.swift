import CoreGraphics
import PDFKit
import XCTest
import XoppRender
@testable import XoppFind

/// Detection, rendering and real Vision on generated scanned pages.
final class ScanTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = try temporaryDirectory()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func pdf(_ pages: [TestPage], name: String = "test.pdf") throws -> URL {
        let url = directory.appendingPathComponent(name)
        try writePdf(pages, to: url)
        return url
    }

    func testDetectsScannedPagesOneByOne() throws {
        let url = try pdf([.text(scanLines), .scan(scanLines), .text([TestLine(text: "7", top: 800)]), .scan([])])
        XCTAssertEqual(ScanDetector.scannedPages(url: url), [1, 3])
        XCTAssertEqual(ScanDetector.scannedPages(url: directory.appendingPathComponent("missing.pdf")), [])
    }

    func testRasterIsGrayAtTheSharedSize() throws {
        let handle = try PdfDocumentHandle(url: pdf([.scan(scanLines)]))
        let raster = try XCTUnwrap(ScanPageRaster.render(handle, pageIndex: 0))
        XCTAssertEqual(raster.image.bitsPerPixel, 8)
        XCTAssertEqual(raster.image.height, 1600)
        XCTAssertEqual(raster.region, CGRect(origin: .zero, size: testPageSize))
        XCTAssertNil(ScanPageRaster.render(handle, pageIndex: 1))
        XCTAssertNil(ScanPageRaster.render(handle, pageIndex: -1))
    }

    func testReadsAScannedPageAndPutsBoxesOnTheRightLine() throws {
        let handle = try PdfDocumentHandle(url: pdf([.scan(scanLines)]))
        let recognizer = VisionInkRecognizer(preferredLanguages: ["en-US"])
        let lines = try recognizer.recognize(XCTUnwrap(ScanPageRaster.render(handle, pageIndex: 0)))
        let entry = InkPageEntry(lines: lines)

        var found = 0
        var total = 0
        for line in scanLines {
            for word in line.text.split(separator: " ").map({ $0.trimmingCharacters(in: .punctuationCharacters) }) where word.count >= 4 {
                total += 1
                let matches = InkMatcher.matches(query: word, key: "p", entry: entry, typoTolerance: false)
                // The word may also be written on another line ("elasticity").
                let here = matches.flatMap(\.boxes).contains { line.area.contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) }
                if here { found += 1 }
            }
        }
        print("FIND-TIMING scanVision words=\(found)/\(total) lines=\(lines.count)")
        XCTAssertGreaterThanOrEqual(Double(found), Double(total) * 0.9, lines.compactMap { $0.candidates.first?.text }.joined(separator: " | "))

        // A word highlight, not the whole line.
        let match = try XCTUnwrap(InkMatcher.matches(query: "conserved", key: "p", entry: entry, typoTolerance: false).first)
        XCTAssertLessThan(match.boxes[0].width, match.lineBox.width * 0.5)
    }

    /// The OCR boxes of a rotated, cropped page land where the app's PDF text mapping
    /// (`FindIndex.pdfHits`) puts the same word.
    func testRotatedAndCroppedPageUsesTheSameSpaceAsPdfTextHits() throws {
        // Text drawn sideways so that `/Rotate 90` shows it upright.
        let plain = directory.appendingPathComponent("plain.pdf")
        var media = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = try XCTUnwrap(CGContext(plain as CFURL, mediaBox: &media, nil))
        context.beginPDFPage(nil)
        context.concatenate(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 595, ty: 0))
        context.setFillColor(gray: 0, alpha: 1)
        let line = TestLine(text: "Kinetic energy and momentum", size: 24, x: 200, top: 150)
        drawText([line], in: context, pageHeight: 595)
        context.endPDFPage()
        context.closePDF()

        let source = try XCTUnwrap(PDFDocument(url: plain))
        let page = try XCTUnwrap(source.page(at: 0))
        page.rotation = 90
        page.setBounds(CGRect(x: 40, y: 60, width: 500, height: 700), for: .cropBox)
        let url = directory.appendingPathComponent("rotated.pdf")
        XCTAssertTrue(source.write(to: url))

        let handle = try PdfDocumentHandle(url: url)
        XCTAssertEqual(handle.pageSizes[0], PdfPageSize(width: 700, height: 500))
        let raster = try XCTUnwrap(ScanPageRaster.render(handle, pageIndex: 0))
        let lines = try VisionInkRecognizer(preferredLanguages: ["en-US"]).recognize(raster)
        let match = try XCTUnwrap(
            InkMatcher.matches(query: "momentum", key: "p", entry: InkPageEntry(lines: lines), typoTolerance: false).first,
            lines.compactMap { $0.candidates.first?.text }.joined(separator: " | ")
        )

        // The app's mapping of PDFKit's own bounds for the word.
        let document = try XCTUnwrap(PDFDocument(url: url))
        let selection = try XCTUnwrap(document.findString("momentum", withOptions: .caseInsensitive).first)
        let hitPage = try XCTUnwrap(selection.pages.first)
        let pageRef = try XCTUnwrap(hitPage.pageRef)
        let size = CGSize(width: 700, height: 500)
        let transform = pageRef.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true)
        let bounds = selection.bounds(for: hitPage).applying(transform)
        let expected = CGRect(x: bounds.minX, y: size.height - bounds.maxY, width: bounds.width, height: bounds.height)

        let box = match.boxes[0].rect
        let overlap = box.intersection(expected)
        XCTAssertGreaterThan(
            overlap.isNull ? 0 : overlap.width * overlap.height,
            0.6 * expected.width * expected.height,
            "OCR \(box) vs PDF text \(expected)"
        )
        XCTAssertLessThan(box.width, expected.width * 1.4)
    }

    func testScansHaveNoTypoTolerance() {
        let entry = InkPageEntry(lines: [inkLine(["momentum is conserved"]), inkLine(["the brown fox"], y: 140)])
        func scan(_ query: String) -> [InkMatch] {
            InkMatcher.matches(query: query, key: "p", entry: entry, typoTolerance: false)
        }
        XCTAssertTrue(scan("mamentum").isEmpty)
        XCTAssertTrue(scan("brawn fox").isEmpty)
        XCTAssertEqual(InkMatcher.matches(query: "mamentum", key: "p", entry: entry).count, 1)
        XCTAssertEqual(scan("Momentum").map(\.exact), [true])
        XCTAssertEqual(scan("brown fox").first?.boxes.count, 2)
        XCTAssertEqual(scan("own fo").first?.boxes.count, 2)
        // A later reading still counts.
        let second = InkPageEntry(lines: [inkLine(["kinetie energy", "kinetic energy"])])
        XCTAssertEqual(InkMatcher.matches(query: "kinetic", key: "p", entry: second, typoTolerance: false).count, 1)
    }
}
