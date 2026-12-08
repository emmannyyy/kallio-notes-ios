import Foundation
import XCTest
@testable import KallioKit

final class KallioZipTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("KallioZipTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        directory = nil
    }

    // MARK: - 1. Reference file

    func testExampleMatchesReferenceBytes() throws {
        let bytes = try XCTUnwrap(Data(base64Encoded: Self.exampleBase64))
        XCTAssertEqual(bytes.count, 788)
        let url = file("example.kallio")
        try bytes.write(to: url)

        let archive = try KallioArchive.open(url)
        XCTAssertFalse(archive.recovered)
        XCTAssertEqual(archive.deadBytes, 0)
        XCTAssertEqual(
            archive.entries.map(\.name),
            ["mimetype", "manifest.json", "pages/0d4f7a30-5c1e-4b9a-8f62-2b9e1d7c4a55.kpage"]
        )

        let page = try archive.read("pages/0d4f7a30-5c1e-4b9a-8f62-2b9e1d7c4a55.kpage")
        XCTAssertEqual(page.count, 86)
        XCTAssertEqual(Array(page.prefix(4)), [0x0A, 0x24, 0x30, 0x64])
        XCTAssertEqual(Array(page.suffix(4)), [0xF4, 0x03, 0x96, 0x01])
        XCTAssertEqual(try archive.read("mimetype"), Data(kallioMimetype.utf8))
    }

    // MARK: - 2. Round trip

    func testWriteNewRoundTrip() throws {
        let asset = randomBytes(1_000, seed: 7)
        let items = [
            mimetypeItem(),
            KallioZipItem(name: "manifest.json", data: Data("{\"a\":1}".utf8), method: .deflate),
            KallioZipItem(name: "assets/x.pdf", data: asset, method: .stored),
        ]
        let url = file()
        let archive = try KallioZipWriter.writeNew(items, to: url)

        XCTAssertEqual(try archive.read("mimetype"), Data(kallioMimetype.utf8))
        XCTAssertEqual(try archive.read("manifest.json"), Data("{\"a\":1}".utf8))
        XCTAssertEqual(try archive.read("assets/x.pdf"), asset)
        XCTAssertEqual(archive.entries[2].method, .stored)

        let bytes = try Data(contentsOf: url)
        XCTAssertEqual(Array(bytes.prefix(4)), [0x50, 0x4B, 0x03, 0x04])
        XCTAssertEqual(bytes.subdata(in: 30..<38), Data("mimetype".utf8))
    }

    // MARK: - 3. Deflate fallback

    func testDeflateFallsBackToStored() throws {
        let items = [
            mimetypeItem(),
            KallioZipItem(name: "pages/x.kpage", data: randomBytes(64, seed: 3), method: .deflate),
        ]
        let archive = try KallioZipWriter.writeNew(items, to: file())
        XCTAssertEqual(archive.entry("pages/x.kpage")?.method, .stored)
    }

    // MARK: - 4. Append replaces one entry

    func testAppendReplacesOneEntry() throws {
        let (url, base) = try makeTwoPageNotebook()
        let before = try Data(contentsOf: url)
        let appended = try appendV2(to: url, base: base)

        let reopened = try KallioArchive.open(url)
        XCTAssertEqual(try reopened.read("pages/a.kpage"), Data("hello".utf8))
        XCTAssertEqual(try reopened.read("pages/b.kpage"), Data(repeating: 0x42, count: 10_240))
        XCTAssertEqual(try reopened.read("manifest.json"), Data("{\"v\":2}".utf8))
        XCTAssertFalse(reopened.recovered)
        XCTAssertGreaterThan(reopened.deadBytes, 0)
        XCTAssertEqual(appended.commitPoint, reopened.commitPoint)

        let after = try Data(contentsOf: url)
        let kept = Int(base.commitPoint)
        XCTAssertEqual(after.prefix(kept), before.prefix(kept))
        XCTAssertEqual(reopened.commitPoint, UInt64(after.count))
    }

    // MARK: - 5. Append removes an entry

    func testAppendRemovesEntry() throws {
        let (url, base) = try makeTwoPageNotebook()
        let updated = try KallioZipWriter.append(
            to: url,
            base: base,
            changed: [],
            removed: ["pages/b.kpage"],
            order: pageOrder
        )
        XCTAssertNil(updated.entry("pages/b.kpage"))
        XCTAssertNotNil(updated.entry("pages/a.kpage"))

        let reopened = try KallioArchive.open(url)
        XCTAssertNil(reopened.entry("pages/b.kpage"))
        XCTAssertEqual(try reopened.read("pages/a.kpage"), Data(repeating: 0x41, count: 10_240))
    }

    // MARK: - 6. Recovery after an interrupted append

    func testRecoveryAfterInterruptedAppend() throws {
        let (url, base) = try makeTwoPageNotebook()
        let s0 = base.commitPoint
        let appended = try appendV2(to: url, base: base)
        let s1 = appended.commitPoint
        XCTAssertGreaterThan(s1, s0)

        // A crash mid-save: local data was written but no EOCD followed it.
        let handle = try FileHandle(forWritingTo: url)
        _ = try handle.seekToEnd()
        var garbage = Data([0x50, 0x4B, 0x03, 0x04])
        garbage.append(randomBytes(4_996, seed: 42))
        try handle.write(contentsOf: garbage)
        try handle.close()

        let recovered = try KallioArchive.open(url)
        XCTAssertTrue(recovered.recovered)
        XCTAssertEqual(recovered.commitPoint, s1)
        XCTAssertEqual(try recovered.read("pages/a.kpage"), Data("hello".utf8))
        XCTAssertEqual(try recovered.read("manifest.json"), Data("{\"v\":2}".utf8))

        // A crash that also cut into the newest EOCD: the earlier state wins.
        let truncating = try FileHandle(forUpdating: url)
        try truncating.truncate(atOffset: s1 - 10)
        try truncating.close()

        let older = try KallioArchive.open(url)
        XCTAssertTrue(older.recovered)
        XCTAssertEqual(older.commitPoint, s0)
        XCTAssertEqual(try older.read("pages/a.kpage"), Data(repeating: 0x41, count: 10_240))
        XCTAssertEqual(try older.read("pages/b.kpage"), Data(repeating: 0x42, count: 10_240))
        XCTAssertEqual(try older.read("manifest.json"), Data("{\"v\":1}".utf8))
    }

    // MARK: - 7. The next save truncates the leftovers

    func testRecoveryThenAppendTruncatesGarbage() throws {
        let (url, base) = try makeTwoPageNotebook()
        let appended = try appendV2(to: url, base: base)

        let truncating = try FileHandle(forUpdating: url)
        try truncating.truncate(atOffset: appended.commitPoint - 10)
        try truncating.close()

        let recovered = try KallioArchive.open(url)
        XCTAssertTrue(recovered.recovered)
        let sizeBefore = try Data(contentsOf: url).count
        XCTAssertGreaterThan(UInt64(sizeBefore), recovered.commitPoint)

        let updated = try KallioZipWriter.append(
            to: url,
            base: recovered,
            changed: [KallioZipItem(name: "manifest.json", data: Data("{\"v\":3}".utf8), method: .deflate)],
            removed: [],
            order: pageOrder
        )
        let reopened = try KallioArchive.open(url)
        XCTAssertFalse(reopened.recovered)
        XCTAssertEqual(try Data(contentsOf: url).count, Int(reopened.commitPoint))
        XCTAssertEqual(updated.commitPoint, reopened.commitPoint)
        XCTAssertEqual(try reopened.read("pages/a.kpage"), Data(repeating: 0x41, count: 10_240))
        XCTAssertEqual(try reopened.read("manifest.json"), Data("{\"v\":3}".utf8))
    }

    // MARK: - 8. Damaged and not-a-notebook files

    func testDamaged() throws {
        var truncated = Data([0x50, 0x4B, 0x03, 0x04])
        truncated.append(Data(repeating: 0x11, count: 26))
        truncated.append(Data("mimetype".utf8))
        truncated.append(Data(repeating: 0x11, count: 62))
        let damagedURL = file("damaged.kallio")
        try truncated.write(to: damagedURL)
        guard case .damaged? = zipError({ _ = try KallioArchive.open(damagedURL) }) else {
            return XCTFail("a file with no EOCD must be damaged")
        }

        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        png.append(randomBytes(100, seed: 9))
        let pngURL = file("picture.kallio")
        try png.write(to: pngURL)
        XCTAssertEqual(zipError { _ = try KallioArchive.open(pngURL) }, .notKallio)

        let wrongURL = file("wrong-mimetype.kallio")
        try buildStoredZip(
            [("mimetype", Data("text/plain".utf8)), ("manifest.json", Data("{}".utf8))],
            zip64: false
        ).write(to: wrongURL)
        XCTAssertEqual(zipError { _ = try KallioArchive.open(wrongURL) }, .notKallio)
    }

    // MARK: - 9. Corrupt entry data

    func testCorruptEntryCRC() throws {
        let (url, _) = try makeTwoPageNotebook()
        let archive = try KallioArchive.open(url)
        let entry = try XCTUnwrap(archive.entry("pages/b.kpage"))
        let dataOffset = entry.localHeaderOffset + 30 + UInt64("pages/b.kpage".utf8.count)

        let handle = try FileHandle(forUpdating: url)
        try handle.seek(toOffset: dataOffset + 10)
        let original = try XCTUnwrap(try handle.read(upToCount: 1))
        try handle.seek(toOffset: dataOffset + 10)
        try handle.write(contentsOf: Data([original[original.startIndex] ^ 0xFF]))
        try handle.close()

        let error = zipError { _ = try archive.read("pages/b.kpage") }
        guard case .corruptEntry(let name, _)? = error else {
            return XCTFail("expected a corrupt entry, got \(String(describing: error))")
        }
        XCTAssertEqual(name, "pages/b.kpage")
        XCTAssertEqual(try archive.read("pages/a.kpage"), Data(repeating: 0x41, count: 10_240))
    }

    // MARK: - 10. Compaction

    func testCompact() throws {
        let (url, base) = try makeTwoPageNotebook()
        let v2 = try appendV2(to: url, base: base)
        let v3 = try KallioZipWriter.append(
            to: url,
            base: v2,
            changed: [KallioZipItem(name: "manifest.json", data: Data("{\"v\":3}".utf8), method: .deflate)],
            removed: [],
            order: pageOrder
        )
        XCTAssertGreaterThan(v3.deadBytes, 0)
        let manifestCompressed = try v3.readCompressed("manifest.json")
        let manifest = try v3.read("manifest.json")
        let pageA = try v3.read("pages/a.kpage")

        _ = try KallioZipWriter.compact(url, base: v3, drop: ["pages/b.kpage"], order: pageOrder)

        let reopened = try KallioArchive.open(url)
        XCTAssertEqual(reopened.deadBytes, 0)
        XCTAssertEqual(reopened.commitPoint, reopened.fileSize)
        XCTAssertEqual(try Data(contentsOf: url).count, Int(reopened.commitPoint))
        XCTAssertNil(reopened.entry("pages/b.kpage"))
        XCTAssertEqual(try reopened.read("manifest.json"), manifest)
        XCTAssertEqual(try reopened.read("pages/a.kpage"), pageA)
        XCTAssertEqual(try reopened.readCompressed("manifest.json"), manifestCompressed)
        XCTAssertEqual(reopened.entries.map(\.name), ["mimetype", "manifest.json", "pages/a.kpage"])
    }

    // MARK: - 11. Stored data range

    func testStoredDataRange() throws {
        let asset = randomBytes(1_000, seed: 5)
        let url = file()
        let archive = try KallioZipWriter.writeNew(
            [
                mimetypeItem(),
                KallioZipItem(name: "manifest.json", data: Data("{\"a\":1}".utf8), method: .deflate),
                KallioZipItem(name: "assets/x.pdf", data: asset, method: .stored),
                KallioZipItem(name: "pages/a.kpage", data: Data(repeating: 0x41, count: 10_240), method: .deflate),
            ],
            to: url
        )

        let range = try XCTUnwrap(try archive.storedDataRange("assets/x.pdf"))
        let bytes = try Data(contentsOf: url)
        XCTAssertEqual(bytes.subdata(in: Int(range.lowerBound)..<Int(range.upperBound)), asset)
        XCTAssertNil(try archive.storedDataRange("pages/a.kpage"))
    }

    // MARK: - 12. Zip64 reading

    func testZip64Read() throws {
        let mimetype = Data(kallioMimetype.utf8)
        let manifest = Data("{}".utf8)
        let url = file("zip64.kallio")
        try buildStoredZip([("mimetype", mimetype), ("manifest.json", manifest)], zip64: true).write(to: url)

        let archive = try KallioArchive.open(url)
        XCTAssertFalse(archive.recovered)
        XCTAssertEqual(archive.entries.map(\.name), ["mimetype", "manifest.json"])
        XCTAssertEqual(try archive.read("mimetype"), mimetype)
        XCTAssertEqual(try archive.read("manifest.json"), manifest)
        XCTAssertEqual(archive.deadBytes, 0)
    }

    // MARK: - 13. The file changed on disk

    func testFileChangedOnDisk() throws {
        let (url, base) = try makeTwoPageNotebook()
        // Replace the file with a different, valid notebook that has a different size.
        _ = try KallioZipWriter.writeNew(
            [
                mimetypeItem(),
                KallioZipItem(name: "manifest.json", data: Data("{\"v\":9}".utf8), method: .deflate),
                KallioZipItem(name: "pages/c.kpage", data: Data(repeating: 0x43, count: 20_000), method: .deflate),
            ],
            to: url
        )
        let sizeBefore = try Data(contentsOf: url).count

        let error = zipError {
            _ = try KallioZipWriter.append(
                to: url,
                base: base,
                changed: [KallioZipItem(name: "manifest.json", data: Data("{\"v\":2}".utf8), method: .deflate)],
                removed: [],
                order: pageOrder
            )
        }
        guard case .io? = error else {
            return XCTFail("expected io, got \(String(describing: error))")
        }
        XCTAssertEqual(try Data(contentsOf: url).count, sizeBefore)
    }

    // MARK: - 14. Python's zipfile agrees

    #if os(macOS)
    func testPythonReaderAgrees() throws {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/python3") else {
            throw XCTSkip("python3 is not available")
        }
        let (url, base) = try makeTwoPageNotebook()
        _ = try appendV2(to: url, base: base)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = [
            "-I",
            "-c",
            "import zipfile,sys; z=zipfile.ZipFile(sys.argv[1]); assert z.testzip() is None; print(sorted(z.namelist()))",
            url.path,
        ]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        XCTAssertEqual(process.terminationStatus, 0)
        let text = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(text, "['manifest.json', 'mimetype', 'pages/a.kpage', 'pages/b.kpage']")
    }
    #endif

    // MARK: - Helpers

    private let pageOrder = ["mimetype", "manifest.json", "pages/a.kpage", "pages/b.kpage"]

    private func file(_ name: String = "test.kallio") -> URL {
        directory.appendingPathComponent(name)
    }

    private func mimetypeItem() -> KallioZipItem {
        KallioZipItem(name: "mimetype", data: Data(kallioMimetype.utf8), method: .stored)
    }

    private func makeTwoPageNotebook() throws -> (url: URL, archive: KallioArchive) {
        let url = file()
        let archive = try KallioZipWriter.writeNew(
            [
                mimetypeItem(),
                KallioZipItem(name: "manifest.json", data: Data("{\"v\":1}".utf8), method: .deflate),
                KallioZipItem(name: "pages/a.kpage", data: Data(repeating: 0x41, count: 10_240), method: .deflate),
                KallioZipItem(name: "pages/b.kpage", data: Data(repeating: 0x42, count: 10_240), method: .deflate),
            ],
            to: url
        )
        return (url, archive)
    }

    private func appendV2(to url: URL, base: KallioArchive) throws -> KallioArchive {
        try KallioZipWriter.append(
            to: url,
            base: base,
            changed: [
                KallioZipItem(name: "manifest.json", data: Data("{\"v\":2}".utf8), method: .deflate),
                KallioZipItem(name: "pages/a.kpage", data: Data("hello".utf8), method: .deflate),
            ],
            removed: [],
            order: pageOrder
        )
    }

    private func zipError(_ body: () throws -> Void) -> KallioZipError? {
        do {
            try body()
            return nil
        } catch let error as KallioZipError {
            return error
        } catch {
            return nil
        }
    }

    private func randomBytes(_ count: Int, seed: UInt64) -> Data {
        var state = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        var bytes: [UInt8] = []
        bytes.reserveCapacity(count)
        for _ in 0..<count {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            bytes.append(UInt8(truncatingIfNeeded: state >> 33))
        }
        return Data(bytes)
    }

    /// A minimal stored-only ZIP, built by hand, for the reading tests.
    private func buildStoredZip(_ items: [(name: String, data: Data)], zip64: Bool) -> Data {
        var bytes: [UInt8] = []
        var records: [(name: String, crc: UInt32, size: Int, offset: Int)] = []
        for item in items {
            let nameBytes = Array(item.name.utf8)
            let crc = kallioCRC32(item.data)
            records.append((item.name, crc, item.data.count, bytes.count))
            bytes += le32(0x0403_4B50)
            bytes += le16(20)
            bytes += le16(0x0800)
            bytes += le16(0)
            bytes += le16(0)
            bytes += le16(0x0021)
            bytes += le32(crc)
            bytes += le32(UInt32(item.data.count))
            bytes += le32(UInt32(item.data.count))
            bytes += le16(UInt16(nameBytes.count))
            bytes += le16(0)
            bytes += nameBytes
            bytes += item.data
        }

        let cdOffset = bytes.count
        var directory: [UInt8] = []
        for record in records {
            let nameBytes = Array(record.name.utf8)
            directory += le32(0x0201_4B50)
            directory += le16(0x0314)
            directory += le16(20)
            directory += le16(0x0800)
            directory += le16(0)
            directory += le16(0)
            directory += le16(0x0021)
            directory += le32(record.crc)
            directory += le32(UInt32(record.size))
            directory += le32(UInt32(record.size))
            directory += le16(UInt16(nameBytes.count))
            directory += le16(0)
            directory += le16(0)
            directory += le16(0)
            directory += le16(0)
            directory += le32(0)
            directory += le32(UInt32(record.offset))
            directory += nameBytes
        }
        let cdSize = directory.count
        bytes += directory

        if zip64 {
            let zip64Offset = bytes.count
            bytes += le32(0x0606_4B50)
            bytes += le64(44)
            bytes += le16(45)
            bytes += le16(45)
            bytes += le32(0)
            bytes += le32(0)
            bytes += le64(UInt64(records.count))
            bytes += le64(UInt64(records.count))
            bytes += le64(UInt64(cdSize))
            bytes += le64(UInt64(cdOffset))
            bytes += le32(0x0706_4B50)
            bytes += le32(0)
            bytes += le64(UInt64(zip64Offset))
            bytes += le32(1)
            bytes += le32(0x0605_4B50)
            bytes += le16(0)
            bytes += le16(0)
            bytes += le16(0xFFFF)
            bytes += le16(0xFFFF)
            bytes += le32(0xFFFF_FFFF)
            bytes += le32(0xFFFF_FFFF)
            bytes += le16(0)
        } else {
            bytes += le32(0x0605_4B50)
            bytes += le16(0)
            bytes += le16(0)
            bytes += le16(UInt16(records.count))
            bytes += le16(UInt16(records.count))
            bytes += le32(UInt32(cdSize))
            bytes += le32(UInt32(cdOffset))
            bytes += le16(0)
        }
        return Data(bytes)
    }

    private func le16(_ value: UInt16) -> [UInt8] {
        [UInt8(truncatingIfNeeded: value), UInt8(truncatingIfNeeded: value >> 8)]
    }

    private func le32(_ value: UInt32) -> [UInt8] {
        (0..<4).map { UInt8(truncatingIfNeeded: value >> UInt32(8 * $0)) }
    }

    private func le64(_ value: UInt64) -> [UInt8] {
        (0..<8).map { UInt8(truncatingIfNeeded: value >> UInt64(8 * $0)) }
    }

    private static let exampleBase64 =
        "UEsDBBQAAAgAAAAAIQDA/T9LIwAAACMAAAAIAAAAbWltZXR5cGVhcHBsaWNhdGlvbi92bmQua2FsbGlvLm5vdGVib29rK3ppcFBL"
        + "AwQUAAAICAAAACEAikU4vh8BAACzAQAADQAAAG1hbmlmZXN0Lmpzb26FUMtOwzAQ/BW0XO3Idp3nvX+AOIA4bOJ1ajWJg+MCVZR/"
        + "xw3QK3tajWZmZ3YF68OIERo44zA4Dww+KCzOT9BIBqObfHj+AwSDQO8XF2iB5vWNgTNJWFjZibYiroxGrkmXvMZcctEd2soqKo0U"
        + "yTa6OFCiH79wnNPGoAuEkW4WSqiCS8VF9SRFI/NGiEwI8ZJIozfOuv9YPU0UMPpwL5LN1we6n5qx3zOvP5GF0bbEg+B5J4nrtkZe"
        + "2UJx1dYkTdlpzPOk+nQmnqDJ6zxTZcHgRK4/pV9VWmZVzaDF7twHf5mS5wrxOt/6zThTSOIlXve+4TKk9KmtH/Z4j/Z3dmyyrk8g"
        + "bAwo4m09WKw7ZWTZktAkK9jSo3FZKKYC67Z9A1BLAwQUAAAICAAAACEAphcLLE4AAABWAAAAMAAAAHBhZ2VzLzBkNGY3YTMwLTVj"
        + "MWUtNGI5YS04ZjYyLTJiOWUxZDdjNGE1NS5rcGFnZeNSMUgxSTNPNDbQNU02TNU1SbJM1LVIMzPSNUqyTDVMMU82STQ1FdLjFIQC"
        + "JWVOJSgQkpD9z8DAoNDErcW3YA7jgR1Ma5gOMX9hnsYIAFBLAQIUAxQAAAgAAAAAIQDA/T9LIwAAACMAAAAIAAAAAAAAAAAAAAAA"
        + "AAAAAABtaW1ldHlwZVBLAQIUAxQAAAgIAAAAIQCKRTi+HwEAALMBAAANAAAAAAAAAAAAAAAAAEkAAABtYW5pZmVzdC5qc29uUEsB"
        + "AhQDFAAACAgAAAAhAKYXCyxOAAAAVgAAADAAAAAAAAAAAAAAAAAAkwEAAHBhZ2VzLzBkNGY3YTMwLTVjMWUtNGI5YS04ZjYyLTJi"
        + "OWUxZDdjNGE1NS5rcGFnZVBLBQYAAAAAAwADAM8AAAAvAgAAAAA="
}
