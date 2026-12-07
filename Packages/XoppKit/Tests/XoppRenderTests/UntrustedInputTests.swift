import Foundation
import XCTest
import XoppCore
import zlib
@testable import XoppRender

/// Names and picture sizes that come from an imported notebook.
final class UntrustedInputTests: XCTestCase {
    private var root: URL!
    private var folder: URL!
    private var xopp: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("xw-untrusted-\(UUID().uuidString)")
        folder = root.appendingPathComponent("notes")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        xopp = folder.appendingPathComponent("Notes.xopp")
        try Data("x".utf8).write(to: xopp)
        try Data("secret".utf8).write(to: root.appendingPathComponent("secret.pdf"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func find(_ name: String, domain: String? = "absolute") -> URL? {
        PdfLookup.fileURL(beside: xopp, filename: name, domain: domain)
    }

    func testDotNamesAndControlCharactersAreRejected() throws {
        for name in ["", ".", "..", "a/..", "/", "../..", "bad\u{0}.pdf", "bad\n.pdf"] {
            XCTAssertNil(find(name), name.debugDescription)
            XCTAssertNil(find(name, domain: "attach"), name.debugDescription)
        }
    }

    func testPathsKeepOnlyTheBasename() {
        XCTAssertNil(find("../secret.pdf"))
        XCTAssertNil(find(root.appendingPathComponent("secret.pdf").path))
    }

    func testDirectoryIsNotAFile() throws {
        try FileManager.default.createDirectory(
            at: folder.appendingPathComponent("folder.pdf"), withIntermediateDirectories: true
        )
        XCTAssertNil(find("folder.pdf"))
    }

    func testSymlinkOutOfTheFolderIsRejected() throws {
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("out.pdf"),
            withDestinationURL: root.appendingPathComponent("secret.pdf")
        )
        XCTAssertNil(find("out.pdf"))
    }

    func testSymlinkInsideTheFolderGivesItsTarget() throws {
        let real = folder.appendingPathComponent("real.pdf")
        try Data("pdf".utf8).write(to: real)
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("link.pdf"), withDestinationURL: real
        )
        let found = try XCTUnwrap(find("link.pdf"))
        XCTAssertEqual(found.lastPathComponent, "real.pdf")
        XCTAssertEqual(try Data(contentsOf: found), Data("pdf".utf8))
        XCTAssertEqual(find("real.pdf"), real)
    }

    func testHugeDeclaredPictureIsNotDecoded() throws {
        XCTAssertTrue(isDecodableImageSize(width: 12_032, height: 9_024))
        XCTAssertFalse(isDecodableImageSize(width: 11_000, height: 11_000))
        XCTAssertNotNil(ImageDecoder.decode(try blankPNG(side: 64)))
        // A valid 121 megapixel PNG in a few tens of kilobytes.
        let bomb = try blankPNG(side: 11_000)
        XCTAssertLessThan(bomb.count, 100_000)
        XCTAssertNil(ImageDecoder.decode(bomb))
    }

    /// A one-bit grey PNG, all black.
    private func blankPNG(side: Int) throws -> Data {
        let raw = [UInt8](repeating: 0, count: (1 + (side + 7) / 8) * side)
        var length = compressBound(uLong(raw.count))
        var packed = [UInt8](repeating: 0, count: Int(length))
        XCTAssertEqual(compress(&packed, &length, raw, uLong(raw.count)), Z_OK)

        func bigEndian(_ value: UInt32) -> Data {
            withUnsafeBytes(of: value.bigEndian) { Data($0) }
        }
        func chunk(_ type: String, _ body: Data) -> Data {
            let typed = Data(type.utf8) + body
            return bigEndian(UInt32(body.count)) + typed + bigEndian(ZipArchive.crc32(typed))
        }
        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        png += chunk("IHDR", bigEndian(UInt32(side)) + bigEndian(UInt32(side)) + Data([1, 0, 0, 0, 0]))
        png += chunk("IDAT", Data(packed.prefix(Int(length))))
        png += chunk("IEND", Data())
        return png
    }
}
