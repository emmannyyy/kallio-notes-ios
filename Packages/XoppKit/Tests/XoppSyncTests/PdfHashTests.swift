import Foundation
import XCTest
@testable import XoppSync

final class PdfHashTests: XCTestCase {
    func testSha256FileMatchesDataHash() throws {
        let payload = Data(repeating: 0x5A, count: 600_000) + Data("pdf-tail".utf8)
        let expected = PdfHash.sha256Hex(data: payload)
        XCTAssertEqual(expected.count, 64)

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("pdf-hash-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try payload.write(to: tmp)

        XCTAssertEqual(try PdfHash.sha256Hex(url: tmp), expected)
    }

    func testFindExistingSkipsTrashedAndPicksMostRecent() throws {
        let hash = PdfHash.sha256Hex(data: Data("%PDF-1.4 sample".utf8))
        let trashed = LocalNotebookMeta(
            id: "trashed",
            title: "Deleted",
            pageCount: 2,
            createdAt: "2026-11-20T00:00:00Z",
            updatedAt: "2026-11-24T10:00:00Z",
            hasBackground: true,
            missingPdf: nil,
            trashedAt: "2026-11-24T11:00:00Z",
            pdfHash: hash
        )
        let older = LocalNotebookMeta(
            id: "older",
            title: "First notes",
            pageCount: 2,
            createdAt: "2026-11-20T00:00:00Z",
            updatedAt: "2026-11-21T00:00:00Z",
            hasBackground: true,
            missingPdf: nil,
            lastOpenedAt: "2026-11-21T00:00:00Z",
            pdfHash: hash
        )
        let newer = LocalNotebookMeta(
            id: "newer",
            title: "Recent notes",
            pageCount: 2,
            createdAt: "2026-11-22T00:00:00Z",
            updatedAt: "2026-11-23T00:00:00Z",
            hasBackground: true,
            missingPdf: nil,
            lastOpenedAt: "2026-11-23T00:00:00Z",
            pdfHash: hash
        )
        let other = LocalNotebookMeta(
            id: "other",
            title: "Other",
            pageCount: 1,
            createdAt: "2026-11-24T00:00:00Z",
            updatedAt: "2026-11-24T00:00:00Z",
            hasBackground: true,
            missingPdf: nil,
            pdfHash: "deadbeef"
        )

        XCTAssertEqual(PdfHash.findExisting(hash: hash, in: [trashed, older, newer, other])?.id, "newer")
        XCTAssertNil(PdfHash.findExisting(hash: hash, in: [trashed, other]))
        XCTAssertNil(PdfHash.findExisting(hash: "", in: [newer]))

        // Verify meta.json round-trips pdfHash cleanly and older meta without pdfHash decodes nil.
        let encoded = try LocalLayout.encodeMeta(newer)
        let decoded = try LocalLayout.decodeMeta(encoded)
        XCTAssertEqual(decoded.pdfHash, hash)
        let legacy = try LocalLayout.decodeMeta(Data(#"{"id":"old"}"#.utf8))
        XCTAssertNil(legacy.pdfHash)
    }

    func testCloudPdfHashColumnIsOffByDefaultAndGated() {
        XCTAssertFalse(CloudPdfHashColumn.isEnabled(info: nil))
        XCTAssertFalse(CloudPdfHashColumn.isEnabled(info: [:]))
        XCTAssertTrue(CloudPdfHashColumn.isEnabled(info: [CloudPdfHashColumn.infoPlistKey: true]))
        XCTAssertTrue(CloudPdfHashColumn.isEnabled(info: [CloudPdfHashColumn.infoPlistKey: "1"]))
        XCTAssertFalse(notebookSelectColumns(includePdfHash: false).contains("pdf_sha256"))
        XCTAssertTrue(notebookSelectColumns(includePdfHash: true).contains("pdf_sha256"))

        let meta = NotebookMeta(
            id: "n1",
            ownerId: "u1",
            title: "Worksheet",
            xoppPath: "u1/n1/1.xopp",
            pdfPath: "u1/n1/background.pdf",
            pageCount: 2,
            updatedAt: "2026-11-24T00:00:00Z",
            createdAt: "2026-11-24T00:00:00Z",
            version: 1,
            pdfSha256: "abc123"
        )
        XCTAssertNil(notebookInsertFields(meta, includePdfHash: false)["pdf_sha256"])
        XCTAssertEqual(notebookInsertFields(meta, includePdfHash: true)["pdf_sha256"], .string("abc123"))
    }
}
