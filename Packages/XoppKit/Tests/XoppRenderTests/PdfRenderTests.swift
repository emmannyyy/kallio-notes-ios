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
        let sample = regionBitmap.pixel(x: 8, y: 8)
        let absolute = fullBitmap.pixel(x: originX + 8, y: originY + 8)
        XCTAssertLessThan(abs(Int(sample.r) - Int(absolute.r)), 9)
        XCTAssertLessThan(abs(Int(sample.g) - Int(absolute.g)), 9)
        XCTAssertLessThan(abs(Int(sample.b) - Int(absolute.b)), 9)
        XCTAssertFalse(sample.r > 240 && sample.g > 240 && sample.b > 240, "region pixel is white \(sample)")
    }

    func testPageCornersFillTheBitmapAtTileScales() throws {
        let scales = [1.0, 2.0, 2.7, 4.0]
        let rotations = [0, 90, 180, 270]
        for scale in scales {
            for rotation in rotations {
                try assertCorners(scale: scale, rotation: rotation)
            }
        }
        try assertCorners(scale: 3, rotation: 0, crop: (10, 20, 250, 180), media: (0, 0, 300, 200))
    }

    func testRegionPlacementMatchesADirectTileRender() throws {
        let commands = "1 0 0 rg\n0 28 16 12 re f\n0 1 0 rg\n64 0 16 12 re f\n"
        let url = try TestPDF.write([
            TestPDF.Page(media: (0, 0, 80, 40), crop: nil, rotate: 0, commands: commands),
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try PdfDocumentHandle(url: url)
        let scale = 2.0
        let cover = CGRect(x: 0, y: 0, width: 80, height: 40)
        let tile = CGRect(x: 0, y: 0, width: 40, height: 40)
        let shared = try XCTUnwrap(PdfBackdropRenderer.renderRegion(handle, pageIndex: 0, scale: scale, rect: cover))
        let direct = try XCTUnwrap(PdfBackdropRenderer.renderRegion(handle, pageIndex: 0, scale: scale, rect: tile))
        let document = documentFromPdf(filename: "p.pdf", pages: [(width: 80, height: 40)])
        let snapshot = PageSnapshot(page: document.pages[0])
        let width = Int((tile.width * scale).rounded())
        let height = Int((tile.height * scale).rounded())
        let painted = try XCTUnwrap(BitmapContext(width: width, height: height))
        PageRenderer.render(
            snapshot: snapshot,
            region: tile,
            scale: scale,
            into: painted,
            cache: ImageCache(),
            assets: PdfAssetBag(),
            pdf: PdfPaint(image: shared, placement: .region(cover))
        )
        let directBitmap = bitmap(from: direct)
        var differ = 0
        let total = width * height
        for y in 0..<height {
            for x in 0..<width {
                let left = painted.pixel(x: x, y: y)
                let right = directBitmap.pixel(x: x, y: y)
                if abs(Int(left.r) - Int(right.r)) > 8
                    || abs(Int(left.g) - Int(right.g)) > 8
                    || abs(Int(left.b) - Int(right.b)) > 8 {
                    differ += 1
                }
            }
        }
        XCTAssertLessThan(Double(differ) / Double(total), 0.005)
        let top = painted.pixel(x: 2, y: 2)
        XCTAssertGreaterThan(top.r, 180, "shared region top \(top)")
    }

    func testDrawableRegionStaysUnderTheCapAndContainsTheTile() {
        let tile = CGRect(x: 100, y: 200, width: 40, height: 40)
        let cover = CGRect(x: 0, y: 0, width: 2000, height: 2000)
        let region = PdfBackdropRenderer.drawableRegion(cover: cover, tile: tile, scale: 8)
        XCTAssertTrue(region.contains(CGPoint(x: tile.midX, y: tile.midY)))
        XCTAssertLessThanOrEqual(region.minX, tile.minX)
        XCTAssertGreaterThanOrEqual(region.maxX, tile.maxX)
        XCTAssertTrue(PdfBackdropRenderer.regionFits(region, scale: 8))
        XCTAssertFalse(PdfBackdropRenderer.regionFits(cover, scale: 8))
    }

    func testTileKeyChangesWhenTheBackdropDoes() {
        let plain = TileCacheIdentity.id(page: 1, column: 2, row: 3, scaleKey: 4, revision: 5, backdrop: 0)
        let attached = TileCacheIdentity.id(page: 1, column: 2, row: 3, scaleKey: 4, revision: 5, backdrop: 1)
        XCTAssertNotEqual(plain, attached)
        XCTAssertTrue(attached.contains(".b1"))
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
        let pageWidth = 595.2
        let pageHeight = 841.9
        var jpegs: [Data] = []
        jpegs.reserveCapacity(20)
        for index in 0..<20 {
            jpegs.append(try pageJPEG(page: index, width: 2480, height: 3508))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("xournal-scan-\(UUID().uuidString).pdf")
        try scannedPDF(jpegs: jpegs, pageWidth: pageWidth, pageHeight: pageHeight).write(to: url)
        jpegs.removeAll()
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try PdfDocumentHandle(url: url)
        XCTAssertEqual(handle.pageCount, 20)
        let scale = PdfBackdropRenderer.capBitmapScale(2.75, widthPts: pageWidth, heightPts: pageHeight)
        let start = physFootprint()
        let sampler = FootprintSampler()
        sampler.start(baseline: start)
        for index in 0..<20 {
            autoreleasepool {
                guard let rendered = PdfBackdropRenderer.renderPage(handle, pageIndex: index, zoom: scale) else {
                    XCTFail("page \(index) did not render")
                    return
                }
                if index == 0 {
                    let pixel = bitmap(from: rendered.image).pixel(x: rendered.pixelWidth / 2, y: rendered.pixelHeight / 2)
                    XCTAssertGreaterThan(pixel.b, pixel.r + 40, "scanned page pixel \(pixel)")
                }
            }
        }
        let peak = sampler.stop()
        let growth = peak > start ? peak - start : 0
        let after = physFootprint()
        let residual = after > start ? after - start : 0
        print(String(
            format: "m3a scanned 20 pages peak growth %.1f MB, residual %.1f MB, reopenCount %d",
            Double(growth) / 1024 / 1024,
            Double(residual) / 1024 / 1024,
            handle.reopenCount
        ))
        XCTAssertLessThan(growth, 150 * 1024 * 1024)
        XCTAssertLessThan(residual, 40 * 1024 * 1024)
        _ = handle
    }

    private func assertCorners(
        scale: Double,
        rotation: Int,
        crop: (Double, Double, Double, Double)? = nil,
        media: (Double, Double, Double, Double) = (0, 0, 100, 60),
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let box = crop ?? media
        let width = box.2 - box.0
        let height = box.3 - box.1
        let side = min(width, height, 14)
        let red = "1 0 0 rg\n\(trim(box.0)) \(trim(box.3 - side)) \(trim(side)) \(trim(side)) re f\n"
        let green = "0 1 0 rg\n\(trim(box.2 - side)) \(trim(box.1)) \(trim(side)) \(trim(side)) re f\n"
        let url = try TestPDF.write([
            TestPDF.Page(media: media, crop: crop, rotate: rotation, commands: red + green),
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try PdfDocumentHandle(url: url)
        let rendered = try XCTUnwrap(
            PdfBackdropRenderer.renderPage(handle, pageIndex: 0, zoom: scale),
            file: file,
            line: line
        )
        let pixels = bitmap(from: rendered.image)
        let redCorner: Corner
        let greenCorner: Corner
        switch rotation {
        case 90:
            redCorner = .topRight
            greenCorner = .bottomLeft
        case 180:
            redCorner = .bottomRight
            greenCorner = .topLeft
        case 270:
            redCorner = .bottomLeft
            greenCorner = .topRight
        default:
            redCorner = .topLeft
            greenCorner = .bottomRight
        }
        let redPixel = pixels.corner(redCorner)
        let greenPixel = pixels.corner(greenCorner)
        XCTAssertGreaterThan(redPixel.r, 180, "scale \(scale) rot \(rotation) red \(redPixel)", file: file, line: line)
        XCTAssertLessThan(redPixel.g, 80, "scale \(scale) rot \(rotation) red \(redPixel)", file: file, line: line)
        XCTAssertGreaterThan(greenPixel.g, 180, "scale \(scale) rot \(rotation) green \(greenPixel)", file: file, line: line)
        XCTAssertLessThan(greenPixel.r, 80, "scale \(scale) rot \(rotation) green \(greenPixel)", file: file, line: line)
    }
}

private enum Corner {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
}

private extension BitmapContext {
    func corner(_ corner: Corner) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        switch corner {
        case .topLeft:
            return pixel(x: 2, y: 2)
        case .topRight:
            return pixel(x: width - 3, y: 2)
        case .bottomLeft:
            return pixel(x: 2, y: height - 3)
        case .bottomRight:
            return pixel(x: width - 3, y: height - 3)
        }
    }
}

private func trim(_ value: Double) -> String {
    var text = String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), value)
    while text.last == "0" { text.removeLast() }
    if text.last == "." { text.removeLast() }
    return text
}

private final class FootprintSampler {
    private let lock = NSLock()
    private var peak: UInt64 = 0
    private var running = true
    private var thread: Thread?

    func start(baseline: UInt64) {
        peak = baseline
        let thread = Thread { [weak self] in
            while let self, self.stillRunning {
                let now = physFootprint()
                self.note(now)
                Thread.sleep(forTimeInterval: 0.002)
            }
        }
        thread.stackSize = 64 * 1024
        self.thread = thread
        thread.start()
    }

    func stop() -> UInt64 {
        lock.lock()
        running = false
        let value = peak
        lock.unlock()
        while thread?.isExecuting == true {
            Thread.sleep(forTimeInterval: 0.002)
        }
        return max(value, peak)
    }

    private var stillRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }

    private func note(_ value: UInt64) {
        lock.lock()
        if value > peak { peak = value }
        lock.unlock()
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

private func pageJPEG(page: Int, width: Int, height: Int) throws -> Data {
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
        let bands = 12
        for band in 0..<bands {
            let t = CGFloat(band) / CGFloat(bands - 1)
            context.setFillColor(
                red: t * 0.35,
                green: 0.15 + 0.03 * CGFloat(page),
                blue: 0.85 - t * 0.4,
                alpha: 1
            )
            let y = CGFloat(band) * CGFloat(height) / CGFloat(bands)
            let bandHeight = CGFloat(height) / CGFloat(bands) + 1
            context.fill(CGRect(x: 0, y: y, width: CGFloat(width), height: bandHeight))
        }
        let block: CGFloat = 160
        context.setFillColor(red: 0.1, green: 0.2, blue: 0.75 + 0.01 * CGFloat(page), alpha: 1)
        context.fill(CGRect(
            x: CGFloat(width) / 2 - block / 2,
            y: CGFloat(height) / 2 - block / 2,
            width: block,
            height: block
        ))
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw PdfOpenError.unreadable }
        CGImageDestinationAddImage(
            destination,
            image,
            [kCGImageDestinationLossyCompressionQuality: 0.6] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else { throw PdfOpenError.unreadable }
    }
    return data as Data
}

/// One JPEG XObject per page, so Core Graphics cannot share a single decode.
private func scannedPDF(jpegs: [Data], pageWidth: Double, pageHeight: Double) -> Data {
    let pageCount = jpegs.count
    let content = "q\n\(pageWidth) 0 0 \(pageHeight) 0 0 cm\n/Im0 Do\nQ\n"
    let contentBytes = Data(content.utf8)
    let pageStart = 3
    let contentStart = pageStart + pageCount
    let imageStart = contentStart + pageCount
    var objects: [Data] = [Data()]
    objects.append(Data("<< /Type /Catalog /Pages 2 0 R >>".utf8))
    let kids = (0..<pageCount).map { "\(pageStart + $0) 0 R" }.joined(separator: " ")
    objects.append(Data("<< /Type /Pages /Count \(pageCount) /Kids [\(kids)] >>".utf8))
    for index in 0..<pageCount {
        let page = """
        << /Type /Page /Parent 2 0 R /MediaBox [0 0 \(pageWidth) \(pageHeight)] /CropBox [0 0 \(pageWidth) \(pageHeight)] /Resources << /XObject << /Im0 \(imageStart + index) 0 R >> >> /Contents \(contentStart + index) 0 R >>
        """
        objects.append(Data(page.utf8))
    }
    for _ in 0..<pageCount {
        objects.append(Data("<< /Length \(contentBytes.count) >>\nstream\n".utf8) + contentBytes + Data("\nendstream".utf8))
    }
    for jpeg in jpegs {
        var image = Data("<< /Type /XObject /Subtype /Image /Width 2480 /Height 3508 /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length \(jpeg.count) >>\nstream\n".utf8)
        image.append(jpeg)
        image.append(Data("\nendstream".utf8))
        objects.append(image)
    }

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
