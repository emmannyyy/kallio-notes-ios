import CoreGraphics
import Darwin
import ImageIO
import UniformTypeIdentifiers
import XCTest
import XoppCore
@testable import XoppRender

final class PdfRenderTests: XCTestCase {
    func testPageCountSizesRotationAndCropBox() throws {
        let url = try TestPDF.write([
            TestPDF.Page(media: (0, 0, 200, 100), crop: nil, rotate: 0, commands: "1 0 0 rg\n0 88 12 12 re f\n"),
            TestPDF.Page(media: (0, 0, 120, 80), crop: nil, rotate: 90, commands: ""),
            TestPDF.Page(media: (0, 0, 300, 200), crop: (10, 20, 250, 180), rotate: 0, commands: ""),
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try PdfDocumentHandle(url: url)
        XCTAssertEqual(handle.pageCount, 3)
        XCTAssertEqual(handle.pageSizes[0].width, 200, accuracy: 0.01)
        XCTAssertEqual(handle.pageSizes[0].height, 100, accuracy: 0.01)
        XCTAssertEqual(handle.pageSizes[1].width, 80, accuracy: 0.01)
        XCTAssertEqual(handle.pageSizes[1].height, 120, accuracy: 0.01)
        XCTAssertEqual(handle.pageSizes[2].width, 240, accuracy: 0.01)
        XCTAssertEqual(handle.pageSizes[2].height, 160, accuracy: 0.01)
    }

    func testRenderedPageKeepsTheTopOfThePageAtTheTop() throws {
        let url = try TestPDF.write([
            TestPDF.Page(media: (0, 0, 160, 90), crop: nil, rotate: 0, commands: "0 0 1 rg\n0 74 16 16 re f\n"),
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try PdfDocumentHandle(url: url)
        let rendered = try XCTUnwrap(PdfBackdropRenderer.renderPage(handle, pageIndex: 0, zoom: 1))
        let bitmap = bitmap(from: rendered.image)
        let top = bitmap.pixel(x: 4, y: 4)
        let bottom = bitmap.pixel(x: 4, y: bitmap.height - 4)
        XCTAssertGreaterThan(top.b, 200, "top pixel \(top)")
        XCTAssertLessThan(top.r, 40)
        XCTAssertGreaterThan(bottom.r, 200, "bottom pixel \(bottom)")
    }

    func testPageThirtyOfASixtyPagePdf() throws {
        var pages: [TestPDF.Page] = []
        pages.reserveCapacity(60)
        for index in 0..<60 {
            let command = index == 29
                ? "0 0 1 rg\n0 44 16 16 re f\n"
                : "1 0 0 rg\n0 44 16 16 re f\n"
            pages.append(TestPDF.Page(media: (0, 0, 100, 60), crop: nil, rotate: 0, commands: command))
        }
        let url = try TestPDF.write(pages)
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try PdfDocumentHandle(url: url)
        XCTAssertEqual(handle.pageCount, 60)
        let page = try XCTUnwrap(PdfBackdropRenderer.renderPage(handle, pageIndex: 29, zoom: 1))
        let other = try XCTUnwrap(PdfBackdropRenderer.renderPage(handle, pageIndex: 0, zoom: 1))
        let marked = bitmap(from: page.image).pixel(x: 4, y: 4)
        let plain = bitmap(from: other.image).pixel(x: 4, y: 4)
        XCTAssertGreaterThan(marked.b, 200)
        XCTAssertLessThan(marked.r, 40)
        XCTAssertGreaterThan(plain.r, 200)
        XCTAssertLessThan(plain.b, 40)
    }

    func testReopensAfterFortyRenders() throws {
        let url = try TestPDF.write([
            TestPDF.Page(media: (0, 0, 40, 30), crop: nil, rotate: 0, commands: ""),
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try PdfDocumentHandle(url: url)
        for _ in 0..<40 {
            XCTAssertNotNil(PdfBackdropRenderer.renderPage(handle, pageIndex: 0, zoom: 1))
        }
        XCTAssertEqual(handle.reopenCount, 1)
        XCTAssertNotNil(PdfBackdropRenderer.renderPage(handle, pageIndex: 0, zoom: 1))
        XCTAssertEqual(handle.reopenCount, 1)
    }

    func testRegionMatchesTheCropOfAFullRender() throws {
        var commands = ""
        for row in 0..<6 {
            for column in 0..<8 {
                let red = column.isMultiple(of: 2) ? 1 : 0
                let blue = row.isMultiple(of: 2) ? 1 : 0
                commands += "\(red) 0.2 \(blue) rg\n\(column * 20) \(row * 16) 20 16 re f\n"
            }
        }
        let url = try TestPDF.write([
            TestPDF.Page(media: (0, 0, 160, 96), crop: nil, rotate: 0, commands: commands),
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try PdfDocumentHandle(url: url)
        let scale = 2.0
        let rect = CGRect(x: 40, y: 16, width: 50, height: 40)
        let full = try XCTUnwrap(PdfBackdropRenderer.renderPage(handle, pageIndex: 0, zoom: scale))
        let region = try XCTUnwrap(PdfBackdropRenderer.renderRegion(handle, pageIndex: 0, scale: scale, rect: rect))
        let fullBitmap = bitmap(from: full.image)
        let regionBitmap = bitmap(from: region)
        let originX = Int((rect.minX * scale).rounded())
        let originY = Int((rect.minY * scale).rounded())
        var differ = 0
        let total = regionBitmap.width * regionBitmap.height
        for y in 0..<regionBitmap.height {
            for x in 0..<regionBitmap.width {
                let left = regionBitmap.pixel(x: x, y: y)
                let right = fullBitmap.pixel(x: originX + x, y: originY + y)
                if abs(Int(left.r) - Int(right.r)) > 8
                    || abs(Int(left.g) - Int(right.g)) > 8
                    || abs(Int(left.b) - Int(right.b)) > 8 {
                    differ += 1
                }
            }
        }
        let fraction = Double(differ) / Double(total)
        XCTAssertLessThan(fraction, 0.005, "region mismatch \(fraction)")
    }

    func testSizeMismatchSkipsTheRegionPathAndTheStrokeSitsOnTheBackdrop() throws {
        XCTAssertFalse(PdfBackdropRenderer.usesRegionRender(
            zoom: 40,
            pdfWidth: 200,
            pdfHeight: 100,
            modelWidth: 210,
            modelHeight: 100
        ))
        XCTAssertTrue(PdfBackdropRenderer.usesRegionRender(
            zoom: 40,
            pdfWidth: 200,
            pdfHeight: 100,
            modelWidth: 200,
            modelHeight: 100
        ))
        let capped = PdfBackdropRenderer.capBitmapScale(12, widthPts: 595, heightPts: 842)
        let pixels = Int(ceil(595 * capped - 1e-6)) * Int(ceil(842 * capped - 1e-6))
        XCTAssertLessThanOrEqual(pixels, PdfBackdropRenderer.maxPixels)

        let url = try TestPDF.write([
            TestPDF.Page(media: (0, 0, 200, 100), crop: nil, rotate: 0, commands: "0 0 1 rg\n0 0 200 100 re f\n"),
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try PdfDocumentHandle(url: url)
        let rendered = try XCTUnwrap(PdfBackdropRenderer.renderPage(handle, pageIndex: 0, zoom: 1))
        let document = documentFromPdf(filename: "p.pdf", pages: [(width: 220, height: 100)])
        let stroke = Stroke(
            tool: "pen",
            color: Rgba(r: 255, g: 0, b: 0),
            width: 4,
            points: [StrokePoint(x: 20, y: 40, z: -1), StrokePoint(x: 180, y: 40, z: -1)]
        )
        _ = try insertStroke(document, pageIndex: 0, stroke: stroke)
        let snapshot = PageSnapshot(page: document.pages[0])
        let bitmap = try XCTUnwrap(BitmapContext(width: 220, height: 100))
        PageRenderer.render(
            snapshot: snapshot,
            region: CGRect(x: 0, y: 0, width: 220, height: 100),
            scale: 1,
            into: bitmap,
            cache: ImageCache(),
            assets: PdfAssetBag(),
            pdf: PdfPaint(image: rendered.image, placement: .page)
        )
        let ink = bitmap.pixel(x: 40, y: 40)
        XCTAssertGreaterThan(ink.r, 180)
        let paper = bitmap.pixel(x: 10, y: 10)
        XCTAssertGreaterThan(paper.b, 180)
    }

    func testLookupOrder() throws {
        var bag = PdfAssetBag(
            files: [
                "Notes.xopp.side.pdf": Data([1]),
                "plain.pdf": Data([2]),
            ],
            xoppName: "Notes.xopp"
        )
        XCTAssertEqual(PdfLookup.lookup(bag, filename: "side.pdf", domain: "attach"), Data([1]))
        XCTAssertEqual(PdfLookup.lookup(bag, filename: "plain.pdf", domain: "absolute"), Data([2]))
        XCTAssertEqual(PdfLookup.lookup(bag, filename: "/tmp/plain.pdf", domain: nil), Data([2]))
        bag.files["Notes.xopp.side.pdf"] = nil
        bag.files["side.pdf"] = Data([3])
        XCTAssertEqual(PdfLookup.lookup(bag, filename: "side.pdf", domain: "attach"), Data([3]))

        let named = documentFromPdf(filename: "/notes/lecture.pdf", pages: [(width: 100, height: 80)])
        let missing = PdfLookup.resolve(named, bag: PdfAssetBag())
        XCTAssertEqual(missing.missingName, "lecture.pdf")
        XCTAssertNil(missing.bytes)
        let provided = PdfLookup.resolve(named, bag: PdfAssetBag(), providedBytes: Data([9]), providedName: nil)
        XCTAssertEqual(provided.bytes, Data([9]))
        XCTAssertEqual(provided.storedName, "lecture.pdf")
        XCTAssertNil(provided.missingName)
        let renamed = PdfLookup.resolve(named, bag: PdfAssetBag(), providedBytes: Data([4]), providedName: "other.pdf")
        XCTAssertEqual(renamed.storedName, "other.pdf")
        let blank = PdfLookup.resolve(blankLinedDocument(), bag: PdfAssetBag(), providedBytes: Data([1]), providedName: nil)
        XCTAssertEqual(blank.storedName, "background.pdf")
        let found = PdfLookup.resolve(named, bag: PdfAssetBag(files: ["/notes/lecture.pdf": Data([7])]))
        XCTAssertEqual(found.bytes, Data([7]))
        XCTAssertEqual(found.storedName, "lecture.pdf")

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("xournal-pdf-lookup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let xopp = directory.appendingPathComponent("Notes.xopp")
        try Data("x".utf8).write(to: xopp)
        let sidecar = directory.appendingPathComponent("Notes.xopp.lecture.pdf")
        try Data("pdf".utf8).write(to: sidecar)
        let foundURL = PdfLookup.fileURL(beside: xopp, filename: "lecture.pdf", domain: "attach")
        XCTAssertEqual(foundURL, sidecar)
    }

    func testBackdropBudgetDropsOldestUnpinnedFirst() {
        let items = [
            BackdropBudget.Item(id: "old", bytes: 40, pinned: false),
            BackdropBudget.Item(id: "pinned", bytes: 40, pinned: true),
            BackdropBudget.Item(id: "new", bytes: 40, pinned: false),
        ]
        XCTAssertEqual(BackdropBudget.evictions(items: items, limit: 96), ["old"])
        XCTAssertEqual(
            BackdropBudget.evictions(items: items.map { BackdropBudget.Item(id: $0.id, bytes: $0.bytes, pinned: true) }, limit: 50),
            []
        )
    }

    func testScannedPagesStayWithinTheMemoryBudget() throws {
        let jpeg = try solidJPEG(width: 2480, height: 3508)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("xournal-scan-\(UUID().uuidString).pdf")
        try scannedPDF(pageCount: 20, jpeg: jpeg, pageWidth: 595.2, pageHeight: 841.9).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try PdfDocumentHandle(url: url)
        XCTAssertEqual(handle.pageCount, 20)
        let start = physFootprint()
        var peak = start
        for index in 0..<20 {
            autoreleasepool {
                guard let rendered = PdfBackdropRenderer.renderPage(handle, pageIndex: index, zoom: 1) else {
                    XCTFail("page \(index) did not render")
                    return
                }
                if index == 0 {
                    let pixel = bitmap(from: rendered.image).pixel(x: rendered.pixelWidth / 2, y: rendered.pixelHeight / 2)
                    XCTAssertGreaterThan(pixel.b, pixel.r + 40, "scanned page pixel \(pixel)")
                }
                let now = physFootprint()
                if now > peak { peak = now }
            }
            if peak > start + 150 * 1024 * 1024 { break }
        }
        let growth = peak > start ? peak - start : 0
        print(String(format: "m3a scanned 20 pages peak growth %.1f MB", Double(growth) / 1024 / 1024))
        XCTAssertLessThan(growth, 150 * 1024 * 1024)
        _ = handle
    }
}

private func bitmap(from image: CGImage) -> BitmapContext {
    let bitmap = BitmapContext(width: image.width, height: image.height)!
    ImagePainter.draw(
        image,
        in: CGRect(x: 0, y: 0, width: image.width, height: image.height),
        context: bitmap.context
    )
    return bitmap
}

private func physFootprint() -> UInt64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    guard result == KERN_SUCCESS else { return 0 }
    return info.phys_footprint
}

private func solidJPEG(width: Int, height: Int) throws -> Data {
    let data = NSMutableData()
    try autoreleasepool {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { throw PdfOpenError.unreadable }
        context.setFillColor(red: 0.15, green: 0.35, blue: 0.75, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw PdfOpenError.unreadable }
        CGImageDestinationAddImage(
            destination,
            image,
            [kCGImageDestinationLossyCompressionQuality: 0.4] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else { throw PdfOpenError.unreadable }
    }
    return data as Data
}

/// One shared JPEG XObject, drawn on every page. The test does not keep a decoded copy.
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
        << /Type /Page /Parent 2 0 R /MediaBox [0 0 \(pageWidth) \(pageHeight)] /CropBox [0 0 \(pageWidth) \(pageHeight)] /Resources << /XObject << /Im0 \(imageObject) 0 R >> >> /Contents \(imageObject + 1) 0 R >>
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

private enum TestPDF {
    struct Page {
        var media: (Double, Double, Double, Double)
        var crop: (Double, Double, Double, Double)?
        var rotate: Int
        var commands: String
    }

    static func write(_ pages: [Page]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("xournal-pdf-\(UUID().uuidString).pdf")
        try make(pages).write(to: url)
        return url
    }

    static func make(_ pages: [Page]) -> Data {
        let pageStart = 3
        let contentStart = 3 + pages.count
        var objects = [""]
        objects.append("<< /Type /Catalog /Pages 2 0 R >>")
        let kids = (0..<pages.count).map { "\(pageStart + $0) 0 R" }.joined(separator: " ")
        objects.append("<< /Type /Pages /Count \(pages.count) /Kids [\(kids)] >>")
        for (index, page) in pages.enumerated() {
            let media = box(page.media)
            let crop = box(page.crop ?? page.media)
            let rotate = page.rotate == 0 ? "" : " /Rotate \(page.rotate)"
            objects.append("<< /Type /Page /Parent 2 0 R /MediaBox \(media) /CropBox \(crop)\(rotate) /Contents \(contentStart + index) 0 R >>")
        }
        for page in pages {
            let stream = page.commands.hasSuffix("\n") || page.commands.isEmpty ? page.commands : page.commands + "\n"
            objects.append("<< /Length \(stream.utf8.count) >>\nstream\n\(stream)endstream")
        }
        var body = "%PDF-1.4\n"
        var offsets = [0]
        for index in 1..<objects.count {
            offsets.append(body.utf8.count)
            body += "\(index) 0 obj\n\(objects[index])\nendobj\n"
        }
        let xref = body.utf8.count
        body += "xref\n0 \(objects.count)\n0000000000 65535 f \n"
        for index in 1..<objects.count {
            body += String(format: "%010d 00000 n \n", offsets[index])
        }
        body += "trailer\n<< /Size \(objects.count) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return Data(body.utf8)
    }

    static func box(_ rect: (Double, Double, Double, Double)) -> String {
        "[\(trim(rect.0)) \(trim(rect.1)) \(trim(rect.2)) \(trim(rect.3))]"
    }

    static func trim(_ value: Double) -> String {
        var text = String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), value)
        while text.last == "0" { text.removeLast() }
        if text.last == "." { text.removeLast() }
        return text
    }
}
