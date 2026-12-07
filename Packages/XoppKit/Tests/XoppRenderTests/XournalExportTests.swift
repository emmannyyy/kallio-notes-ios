import Foundation
import XCTest
@testable import XoppCore
@testable import XoppRender

final class XournalExportTests: XCTestCase {
    private let fakePdf = Data("%PDF-1.4\n% fake background\n%%EOF\n".utf8)
    private let fakePng = Data([0x89, 0x50, 0x4e, 0x47, 1, 2, 3])

    private func makeDocument(_ backgrounds: [String]) throws -> XoppDocument {
        let pages = backgrounds.map { bg in
            """
            <page width="595" height="842">\(bg)<layer><stroke tool="pen" color="#ff0000ff" width="1">1 1 20 20</stroke></layer></page>
            """
        }.joined()
        let xml = """
        <?xml version="1.0" standalone="no"?>
        <xournal creator="xournalpp 1.2.7" fileversion="4"><title>Xournal++ document</title>\(pages)</xournal>
        """
        return try read(data: Data(xml.utf8))
    }

    private func fixedDate(year: Int, month: Int, day: Int) -> (Date, Calendar) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let comps = DateComponents(year: year, month: month, day: day, hour: 14, minute: 30, second: 12)
        return (calendar.date(from: comps)!, calendar)
    }

    func testFileNamesSanitizationAndDating() {
        XCTAssertEqual(ExportNames.safeFileName("Week 3: demand/supply?"), "Week 3_ demand_supply_")
        XCTAssertEqual(ExportNames.safeFileName("...  .."), "Notebook")
        XCTAssertEqual(ExportNames.safeFileName("  .Lab\u{0007}Report. "), "Lab_Report")
        XCTAssertEqual(ExportNames.exportBaseName("Lab report.xopp"), "Lab report")
        XCTAssertEqual(ExportNames.exportBaseName("/Users/sam/Worksheet.pdf"), "Worksheet")
        XCTAssertEqual(ExportNames.exportBaseName("Notes.XOJ"), "Notes")
        let (date, calendar) = fixedDate(year: 2026, month: 11, day: 24)
        XCTAssertEqual(ExportNames.datedName("Lab report", now: date, calendar: calendar), "Lab report (2026-11-24)")
    }

    func testZipStoredRoundTripAndCrc32() throws {
        let hello = Data("hello world".utf8)
        XCTAssertEqual(ZipArchive.crc32(hello), 0x0d4a_1185)
        let (date, calendar) = fixedDate(year: 2026, month: 11, day: 24)
        let entries = [
            ZipEntry(name: "Mock 22 P2.xopp", data: Data([0x1f, 0x8b, 1, 2, 3, 4])),
            ZipEntry(name: "Café résumé.pdf", data: fakePdf),
        ]
        let zip = ZipArchive.writeStored(entries, when: date, calendar: calendar)
        let parsed = try ZipArchive.readStored(zip)
        XCTAssertEqual(parsed, entries)
    }

    func testExportsPdfNotebookAsTopLevelZipWithoutMutatingOpenDocument() throws {
        let document = try makeDocument([
            #"<background type="pdf" domain="absolute" filename="/Users/teacher/Desktop/Mock 22 P2.pdf" pageno="1ll"/>"#,
            #"<background type="pdf" pageno="2ll"/>"#,
        ])
        let beforeXml = serializeXml(document.xml)
        let bag = PdfAssetBag(files: ["Mock 22 P2.pdf": fakePdf])
        let exported = try XournalExport.buildXournalFile(
            document: document,
            title: "Mock 22 P2.xopp",
            assets: bag
        )

        XCTAssertEqual(exported.name, "Mock 22 P2.zip")
        XCTAssertEqual(exported.mimeType, XournalExport.zipMimeType)
        XCTAssertEqual(exported.entries, ["Mock 22 P2.xopp", "Mock 22 P2.pdf"])

        let entries = try ZipArchive.readStored(exported.data)
        XCTAssertEqual(entries.map(\.name), ["Mock 22 P2.xopp", "Mock 22 P2.pdf"])
        XCTAssertEqual(entries[1].data, fakePdf)

        // Verify .xopp parses cleanly and points at the PDF in the same folder.
        let reopened = try read(data: entries[0].data)
        XCTAssertEqual(reopened.pages.count, 2)
        if case .pdf(let idx0, let file0, let dom0) = reopened.pages[0].background {
            XCTAssertEqual(idx0, 0)
            XCTAssertEqual(file0, "Mock 22 P2.pdf")
            XCTAssertEqual(dom0, "absolute")
        } else {
            XCTFail("expected pdf background on page 0")
        }
        if case .pdf(let idx1, let file1, let dom1) = reopened.pages[1].background {
            XCTAssertEqual(idx1, 1)
            XCTAssertNil(file1)
            XCTAssertNil(dom1)
        } else {
            XCTFail("expected pdf background on page 1")
        }
        // Ink preserved on both pages, and original open document untouched.
        XCTAssertEqual(reopened.pages[0].layers[0].elements.count, 1)
        XCTAssertEqual(reopened.pages[1].layers[0].elements.count, 1)
        XCTAssertEqual(serializeXml(document.xml), beforeXml)
    }

    func testKeepsPdfOwnFilenameEvenWhenDifferentFromNotebookName() throws {
        let document = try makeDocument([
            #"<background type="pdf" domain="attach" filename="bg.pdf" pageno="1ll"/>"#,
        ])
        let bag = PdfAssetBag(files: ["Kayla.xopp.bg.pdf": fakePdf], xoppName: "Kayla.xopp")
        let exported = try XournalExport.buildXournalFile(
            document: document,
            title: "Kayla",
            assets: bag
        )
        XCTAssertEqual(exported.name, "Kayla.zip")
        XCTAssertEqual(exported.entries, ["Kayla.xopp", "bg.pdf"])
        let entries = try ZipArchive.readStored(exported.data)
        let reopened = try read(data: entries[0].data)
        if case .pdf(_, let file, let dom) = reopened.pages[0].background {
            XCTAssertEqual(dom, "absolute")
            XCTAssertEqual(file, "bg.pdf")
        } else {
            XCTFail("expected pdf background")
        }
    }

    func testExportsBlankPaperAsBareXoppWithoutZip() throws {
        let document = try makeDocument([
            ##"<background type="solid" color="#ffffffff" style="lined"/>"##,
        ])
        let exported = try XournalExport.buildXournalFile(
            document: document,
            title: "Notes",
            assets: PdfAssetBag()
        )
        XCTAssertEqual(exported.name, "Notes.xopp")
        XCTAssertEqual(exported.mimeType, XournalExport.xoppMimeType)
        XCTAssertTrue(exported.entries.isEmpty)
        let reopened = try read(data: exported.data)
        if case .solid(_, let style, _) = reopened.pages[0].background {
            XCTAssertEqual(style, "lined")
        } else {
            XCTFail("expected solid background")
        }
    }

    func testRefusesZipWhenBackgroundPdfIsMissing() throws {
        let document = try makeDocument([
            #"<background type="pdf" domain="absolute" filename="gone.pdf" pageno="1ll"/>"#,
        ])
        XCTAssertThrowsError(
            try XournalExport.buildXournalFile(document: document, title: "A", assets: PdfAssetBag())
        ) { error in
            XCTAssertEqual(error as? XournalExportError, .missingPdf("gone.pdf"))
            XCTAssertEqual(
                error.localizedDescription,
                "This notebook's PDF is missing. Add the PDF, then try again."
            )
        }
    }

    func testDeduplicatesCollidingFilenamesAndHandlesPixmapBackgrounds() throws {
        let document = try makeDocument([
            #"<background type="pdf" domain="absolute" filename="/dir1/paper.pdf" pageno="1ll"/>"#,
            #"<background type="pdf" domain="absolute" filename="/dir2/paper.pdf" pageno="1ll"/>"#,
            #"<background type="pixmap" domain="attach" filename="scan.png"/>"#,
            #"<background type="pixmap" domain="absolute" filename="/img/photo.png"/>"#,
            #"<background type="pixmap" domain="clone" filename="0"/>"#,
        ])
        let secondPdf = Data("%PDF-1.4\n% second\n%%EOF\n".utf8)
        let bag = PdfAssetBag(
            files: [
                "/dir1/paper.pdf": fakePdf,
                "/dir2/paper.pdf": secondPdf,
                "Pack.xopp.scan.png": fakePng,
                "/img/photo.png": fakePng,
            ],
            xoppName: "Pack.xopp"
        )
        let exported = try XournalExport.buildXournalFile(
            document: document,
            title: "Pack",
            assets: bag
        )
        XCTAssertEqual(
            exported.entries,
            ["Pack.xopp", "paper.pdf", "paper 2.pdf", "Pack.xopp.scan.png", "photo.png"]
        )
        let entries = try ZipArchive.readStored(exported.data)
        let reopened = try read(data: entries[0].data)
        if case .pdf(_, let f1, _) = reopened.pages[0].background { XCTAssertEqual(f1, "paper.pdf") }
        if case .pdf(_, let f2, _) = reopened.pages[1].background { XCTAssertEqual(f2, "paper 2.pdf") }
        if case .pixmap(let f3, let d3) = reopened.pages[2].background {
            XCTAssertEqual(f3, "scan.png")
            XCTAssertEqual(d3, "attach")
        }
        if case .pixmap(let f4, let d4) = reopened.pages[3].background {
            XCTAssertEqual(f4, "photo.png")
            XCTAssertEqual(d4, "absolute")
        }
        if case .pixmap(let f5, let d5) = reopened.pages[4].background {
            XCTAssertEqual(f5, "0")
            XCTAssertEqual(d5, "clone")
        }
    }

    /// The attach filename comes from the notebook: a path in it must never become a zip entry name.
    func testAttachedPixmapWithPathInNameIsPackedAsPlainFile() throws {
        let document = try makeDocument([
            #"<background type="pixmap" domain="attach" filename="../../evil.png"/>"#,
        ])
        let bag = PdfAssetBag(files: ["Pack.xopp.evil.png": fakePng], xoppName: "Pack.xopp")
        let exported = try XournalExport.buildXournalFile(document: document, title: "Pack", assets: bag)
        XCTAssertEqual(exported.entries, ["Pack.xopp", "evil.png"])
        XCTAssertFalse(exported.entries.contains { $0.contains("/") || $0.contains("..") })
        let entries = try ZipArchive.readStored(exported.data)
        let reopened = try read(data: entries[0].data)
        guard case .pixmap(let name, let domain) = reopened.pages[0].background else {
            return XCTFail("expected a pixmap background")
        }
        XCTAssertEqual(name, "evil.png")
        XCTAssertEqual(domain, "absolute")
        XCTAssertFalse(ExportNames.isPlainFileName(".."))
        XCTAssertFalse(ExportNames.isPlainFileName("a/b.png"))
        XCTAssertFalse(ExportNames.isPlainFileName("a\\b.png"))
        XCTAssertTrue(ExportNames.isPlainFileName("scan.png"))
    }

    func testBuildNotebookCopyDatesOuterNameAndKeepsUndatedInnerEntries() throws {
        let (date, calendar) = fixedDate(year: 2026, month: 11, day: 24)
        let pdfDoc = try makeDocument([
            #"<background type="pdf" domain="absolute" filename="/tmp/Worksheet 3.pdf" pageno="1ll"/>"#,
        ])
        let xoppBytes = try write(pdfDoc)
        let copy = try XournalExport.buildNotebookCopy(
            title: "Worksheet 3",
            xopp: xoppBytes,
            pdf: fakePdf,
            now: date,
            calendar: calendar
        )
        XCTAssertEqual(copy.name, "Worksheet 3 (2026-11-24).zip")
        XCTAssertEqual(copy.entries, ["Worksheet 3.xopp", "Worksheet 3.pdf"])
        let entries = try ZipArchive.readStored(copy.data)
        XCTAssertEqual(entries.map(\.name), ["Worksheet 3.xopp", "Worksheet 3.pdf"])

        let blank = try makeDocument([
            ##"<background type="solid" color="#ffffffff" style="plain"/>"##,
        ])
        let blankCopy = try XournalExport.buildNotebookCopy(
            title: "Rough Notes",
            xopp: try write(blank),
            pdf: nil,
            now: date,
            calendar: calendar
        )
        XCTAssertEqual(blankCopy.name, "Rough Notes (2026-11-24).xopp")
        XCTAssertTrue(blankCopy.entries.isEmpty)
    }
}
