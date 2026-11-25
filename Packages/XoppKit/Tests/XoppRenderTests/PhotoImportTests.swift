import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import XoppRender

/// Photo import limits (E2E 24 Nov 2026): a cap, one photo at a time, progress, one import at a time.
final class PhotoImportTests: XCTestCase {
    func testCapIsFiftyWithAClearMessage() {
        XCTAssertEqual(PhotoImportLimits.maxPhotos, 50)
        XCTAssertFalse(PhotoImportLimits.isTooMany(50))
        XCTAssertTrue(PhotoImportLimits.isTooMany(51))
        let message = PhotoImportLimits.tooManyMessage(count: 62)
        XCTAssertTrue(message.contains("62 photos"), message)
        XCTAssertTrue(message.contains("up to 50 photos"), message)
        XCTAssertEqual(PhotoImportLimits.hint, "Up to 50 photos.")
    }

    func testProgressWording() {
        XCTAssertEqual(PhotoImportLimits.addingText(index: 3, count: 12), "Adding photo 3 of 12…")
        XCTAssertEqual(PhotoImportLimits.addingText(index: 1, count: 1), "Adding your photo…")
    }

    func testGateRefusesASecondImportUntilTheFirstEnds() {
        let gate = PhotoImportGate()
        XCTAssertFalse(gate.isBusy)
        XCTAssertTrue(gate.tryBegin())
        XCTAssertTrue(gate.isBusy)
        XCTAssertFalse(gate.tryBegin())
        gate.end()
        XCTAssertFalse(gate.isBusy)
        XCTAssertTrue(gate.tryBegin())
    }

    func testLoaderFetchesOnePhotoAtATimeInOrderWithProgress() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let queue = DispatchQueue(label: "photo-loader-test", attributes: .concurrent)
        let lock = NSLock()
        var inFlight = 0
        var maxInFlight = 0
        var events: [String] = []
        let done = expectation(description: "loaded")
        var outcome: SequentialPhotoLoader.Outcome?

        SequentialPhotoLoader.run(count: 4, load: { index, finish in
            lock.lock()
            inFlight += 1
            maxInFlight = max(maxInFlight, inFlight)
            events.append("load \(index)")
            lock.unlock()
            queue.asyncAfter(deadline: .now() + 0.02) {
                let url = dir.appendingPathComponent("\(index).bin")
                try? Data([UInt8(index)]).write(to: url)
                lock.lock()
                inFlight -= 1
                lock.unlock()
                finish(url)
            }
        }, progress: { index, count in
            lock.lock()
            events.append(PhotoImportLimits.addingText(index: index, count: count))
            lock.unlock()
        }, completion: { result in
            outcome = result
            done.fulfill()
        })

        wait(for: [done], timeout: 5)
        XCTAssertEqual(maxInFlight, 1)
        XCTAssertEqual(events, [
            "Adding photo 1 of 4…", "load 0",
            "Adding photo 2 of 4…", "load 1",
            "Adding photo 3 of 4…", "load 2",
            "Adding photo 4 of 4…", "load 3",
        ])
        guard case .loaded(let urls) = outcome else { return XCTFail("\(String(describing: outcome))") }
        XCTAssertEqual(urls.map(\.lastPathComponent), ["0.bin", "1.bin", "2.bin", "3.bin"])
    }

    func testLoaderStopsAtTheFirstFailureAndDeletesWhatItFetched() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        var asked: [Int] = []
        var outcome: SequentialPhotoLoader.Outcome?
        SequentialPhotoLoader.run(count: 5, load: { index, finish in
            asked.append(index)
            if index == 2 {
                finish(nil)
                return
            }
            let url = dir.appendingPathComponent("\(index).bin")
            try? Data([1]).write(to: url)
            finish(url)
        }, progress: { _, _ in }, completion: { outcome = $0 })

        XCTAssertEqual(asked, [0, 1, 2])
        XCTAssertEqual(outcome, .failed(index: 2))
        let left = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(left, [])
    }

    func testPdfIsWrittenOnePhotoAtATime() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = try (0..<5).map { index -> URL in
            let url = dir.appendingPathComponent("photo-\(index).png")
            let wide = index % 2 == 1
            try pngData(width: wide ? 900 : 600, height: wide ? 600 : 900).write(to: url)
            return url
        }
        let output = dir.appendingPathComponent("out.pdf")
        var events: [String] = []
        try PhotosPdfBuilder.writePDF(
            photoCount: files.count,
            to: output,
            imageFile: { index in
                events.append("open \(index)")
                return files[index]
            },
            onPage: { index, count in events.append("progress \(index)/\(count)") },
            onPageWritten: { index in events.append("written \(index)") }
        )
        // Photo i+1 is not opened before page i is in the PDF.
        let expected = (0..<5).flatMap { ["progress \($0 + 1)/5", "open \($0)", "written \($0)"] }
        XCTAssertEqual(events, expected)

        let pdf = try XCTUnwrap(CGPDFDocument(output as CFURL))
        XCTAssertEqual(pdf.numberOfPages, 5)
        let landscape = try XCTUnwrap(pdf.page(at: 2)).getBoxRect(.mediaBox)
        XCTAssertGreaterThan(landscape.width, landscape.height)
        let portrait = try XCTUnwrap(pdf.page(at: 1)).getBoxRect(.mediaBox)
        XCTAssertGreaterThan(portrait.height, portrait.width)
    }

    func testUnreadablePhotoFileThrowsWithItsIndex() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let good = dir.appendingPathComponent("good.png")
        try pngData(width: 100, height: 100).write(to: good)
        let bad = dir.appendingPathComponent("bad.png")
        try Data("not an image".utf8).write(to: bad)
        XCTAssertThrowsError(try PhotosPdfBuilder.writePDF(
            photoCount: 2,
            to: dir.appendingPathComponent("out.pdf"),
            imageFile: { $0 == 0 ? good : bad }
        )) { error in
            XCTAssertEqual(error as? PhotosPdfError, .unreadableImage(1))
        }
    }

    private func tempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("photo-import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func pngData(width: Int, height: Int) throws -> Data {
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
        ctx.setFillColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(ctx.makeImage())
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }
}
