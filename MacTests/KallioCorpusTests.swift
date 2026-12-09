import Foundation
import ImageIO
import XCTest
import KallioKit
import XoppCore
import XoppKallio
import XoppRender

@testable import KallioMac

/// Card 014: reads the whole conformance corpus (`specs/kallio-corpus`) through the Mac app's own
/// libraries and checks every pass rule of `specs/kallio-corpus/README.md`:
///
/// 1. Every `valid/*.kallio` opens: title, page count, page sizes, backgrounds, bookmarks and the
///    layer/element counts per page equal `<name>.expected.json`.
/// 2. Open + load + an unchanged save is a semantically equal file (spec §9 rule 2), so
///    `forward-compat` keeps every unknown key and entry.
/// 3. Every page listed in `renders` draws at 1 px per pt within the pixel limits of the iPad's
///    reference PNGs; the per-notebook numbers are printed as `[CORPUS]` lines.
/// 4. Every `invalid/*.kallio` gives its `expected.json` reaction and its bytes are unchanged.
///
/// The folder comes from `KALLIO_CORPUS_DIR`, else `KALLIO_CORPUS_OUT`, else `specs/kallio-corpus`
/// from this file's place in the repository. Each file is copied to a unique temporary folder
/// before it is opened, so the corpus itself is never touched.
final class KallioCorpusTests: XCTestCase {
    // MARK: - Where the corpus is

    private var corpusFolder: URL {
        let environment = ProcessInfo.processInfo.environment
        for key in ["KALLIO_CORPUS_DIR", "KALLIO_CORPUS_OUT"] {
            if let path = environment[key], !path.isEmpty {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        // MacTests/KallioCorpusTests.swift → mac-shell → wt → kallio-qa.
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return root.appendingPathComponent("specs/kallio-corpus", isDirectory: true)
    }

    private var validFolder: URL { corpusFolder.appendingPathComponent("valid", isDirectory: true) }
    private var invalidFolder: URL { corpusFolder.appendingPathComponent("invalid", isDirectory: true) }

    private func requireCorpus() throws {
        guard FileManager.default.fileExists(atPath: validFolder.path) else {
            throw XCTSkip("no corpus at \(corpusFolder.path); set KALLIO_CORPUS_DIR")
        }
    }

    private func names(in folder: URL, extension suffix: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasSuffix(suffix) && !$0.hasPrefix(".") }
            .map { String($0.dropLast(suffix.count)) }
            .sorted()
    }

    /// A unique folder holding a copy of one corpus file; removed after the test.
    private func copy(_ url: URL, named name: String) throws -> (folder: URL, file: URL) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("kallio-corpus-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let copy = folder.appendingPathComponent("\(name).kallio")
        try FileManager.default.copyItem(at: url, to: copy)
        return (folder, copy)
    }

    // MARK: - Valid notebooks

    func testValidNotebooks() throws {
        try requireCorpus()
        let names = try names(in: validFolder, extension: ".kallio")
        XCTAssertEqual(names.count, 20, "the corpus has 20 valid notebooks")
        for name in names {
            let url = validFolder.appendingPathComponent("\(name).kallio")
            let expected = try CorpusExpected(contentsOf: validFolder.appendingPathComponent("\(name).expected.json"))
            let (folder, copy) = try copy(url, named: name)
            let notebook = try KallioNotebook.open(copy)
            try checkMetadata(name: name, notebook: notebook, expected: expected)
            let worst = try checkRenders(
                name: name, notebook: notebook, expected: expected,
                renders: validFolder.appendingPathComponent(name, isDirectory: true),
                scratch: folder
            )
            report(name: name, expected: expected, worst: worst)
            try checkSaveRoundTrip(name: name, source: url, copy: copy, notebook: notebook, expected: expected)
        }
    }

    private func checkMetadata(name: String, notebook: KallioNotebook, expected: CorpusExpected) throws {
        XCTAssertFalse(notebook.recovered, "\(name): the file needed recovery")
        XCTAssertFalse(notebook.readOnly, "\(name): the file is read-only")
        XCTAssertEqual(notebook.title, expected.title, "\(name): title")
        XCTAssertEqual(notebook.manifest.pages.count, expected.pageCount, "\(name): page count")
        XCTAssertEqual(expected.pages.count, expected.pageCount, "\(name): expected.json page list")

        for (index, info) in notebook.manifest.pages.enumerated() where index < expected.pages.count {
            let page = expected.pages[index]
            let label = "\(name): page \(index + 1)"
            XCTAssertEqual(info.id, page.id, "\(label) id")
            XCTAssertEqual(info.width, page.width, accuracy: 0.000_001, "\(label) width")
            XCTAssertEqual(info.height, page.height, accuracy: 0.000_001, "\(label) height")
            XCTAssertEqual(
                try canonicalJSON(backgroundJSON(info.background)),
                try canonicalJSON(page.background),
                "\(label) background"
            )
            // The corpus's `null` (no bookmark) and `""` (a bookmark without a name) differ.
            XCTAssertEqual(info.bookmark?.label, page.bookmark, "\(label) bookmark")
        }

        // Every page loads, and the counts in expected.json are what the page entry holds.
        for page in notebook.document.pages {
            page.load()
        }
        for (index, page) in notebook.document.pages.enumerated() {
            let label = "\(name): page \(index + 1)"
            XCTAssertNil(page.damage, "\(label) is damaged")
            guard index < expected.pages.count else { continue }
            XCTAssertEqual(page.layers.count, expected.pages[index].layers, "\(label) layers")
            XCTAssertEqual(
                page.layers.reduce(0) { $0 + $1.elements.count },
                expected.pages[index].elements,
                "\(label) elements"
            )
        }
    }

    // MARK: - Render comparison

    private struct Renders {
        var over48 = 0.0
        var mae = 0.0
        var count = 0
    }

    /// Every `page-<n>.png` (1-based) is compared with the same page drawn at 1 px per pt.
    private func checkRenders(
        name: String,
        notebook: KallioNotebook,
        expected: CorpusExpected,
        renders folder: URL,
        scratch: URL
    ) throws -> Renders {
        var pdf: PdfDocumentHandle?
        if notebook.pdfAsset != nil {
            let pdfURL = scratch.appendingPathComponent("backdrop.pdf")
            try notebook.extractPdf(to: pdfURL)
            pdf = try PdfDocumentHandle(url: pdfURL)
        }
        var worst = Renders()
        let text = ["text", "unicode", "latex"].contains(name)
        let overLimit = text ? 0.06 : 0.015
        let maeLimit = text ? 4.0 : 2.0
        for render in expected.renders {
            guard let pageNumber = Self.pageNumber(of: render), pageNumber >= 1 else {
                XCTFail("\(name): bad render name \(render)")
                continue
            }
            let index = pageNumber - 1
            guard notebook.document.pages.indices.contains(index) else {
                XCTFail("\(name): no page \(pageNumber) for \(render)")
                continue
            }
            let page = notebook.document.pages[index]
            page.load()
            XCTAssertNil(page.damage, "\(name): page \(pageNumber) is damaged")
            let rendered = try renderPage(page, pdf: pdf)
            let referenceURL = folder.appendingPathComponent(render)
            guard let reference = Self.decode(referenceURL) else {
                XCTFail("\(name): \(render) is not a readable PNG")
                continue
            }
            XCTAssertEqual(rendered.width, reference.width, "\(name): \(render) width")
            XCTAssertEqual(rendered.height, reference.height, "\(name): \(render) height")
            guard let drawn = Self.normalized(rendered),
                  let wanted = Self.normalized(reference) else {
                XCTFail("\(name): \(render) did not convert to RGBA")
                continue
            }
            let stats = Self.compare(drawn, wanted)
            XCTAssertLessThanOrEqual(
                stats.over48, overLimit,
                String(format: "\(name): %@ over-48 pixels %.2f%% (limit %.1f%%)", render, stats.over48 * 100, overLimit * 100)
            )
            XCTAssertLessThanOrEqual(
                stats.mae, maeLimit,
                String(format: "\(name): %@ mean channel difference %.3f (limit %.1f)", render, stats.mae, maeLimit)
            )
            worst.over48 = max(worst.over48, stats.over48)
            worst.mae = max(worst.mae, stats.mae)
            worst.count += 1
        }
        return worst
    }

    private func renderPage(_ page: Page, pdf: PdfDocumentHandle?) throws -> CGImage {
        var paint: PdfPaint?
        if case .pdf(let pdfPage, _, _) = page.background, let pdf {
            guard let backdrop = PdfBackdropRenderer.renderPage(pdf, pageIndex: pdfPage, zoom: 1) else {
                throw CorpusError("page \(page.id): PDF backdrop did not render")
            }
            paint = PdfPaint(image: backdrop.image, placement: .page)
        }
        let width = max(1, Int(page.width.rounded()))
        let height = max(1, Int(page.height.rounded()))
        guard let bitmap = BitmapContext(width: width, height: height) else {
            throw CorpusError("page \(page.id): no bitmap")
        }
        PageRenderer.render(
            snapshot: PageSnapshot(page: page),
            region: CGRect(x: 0, y: 0, width: page.width, height: page.height),
            scale: 1,
            into: bitmap,
            cache: ImageCache(),
            assets: PdfAssetBag(),
            pdf: paint
        )
        guard let image = bitmap.makeImage() else {
            throw CorpusError("page \(page.id): no image")
        }
        return image
    }

    private static func pageNumber(of render: String) -> Int? {
        guard render.hasPrefix("page-"), render.hasSuffix(".png") else { return nil }
        return Int(render.dropFirst(5).dropLast(4))
    }

    private static func decode(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// A PNG may be RGB, non-premultiplied or padded: draw it into the same 8-bit
    /// premultiplied sRGB RGBA layout the renderer produced, then compare bytes.
    private static func normalized(_ image: CGImage) -> [UInt8]? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: width * 4,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let count = width * height * 4
        return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: count))
    }

    private static func compare(_ rendered: [UInt8], _ reference: [UInt8]) -> (over48: Double, mae: Double) {
        let pixels = rendered.count / 4
        guard pixels > 0, reference.count == rendered.count else { return (1, 255) }
        var over = 0
        var total = 0.0
        for index in stride(from: 0, to: rendered.count, by: 4) {
            var worst = 0
            var sum = 0
            for channel in 0..<3 {
                let difference = abs(Int(rendered[index + channel]) - Int(reference[index + channel]))
                sum += difference
                if difference > worst { worst = difference }
            }
            if worst > 48 { over += 1 }
            total += Double(sum) / 3
        }
        return (Double(over) / Double(pixels), total / Double(pixels))
    }

    private func report(name: String, expected: CorpusExpected, worst: Renders) {
        print(String(
            format: "[CORPUS] %@: pages=%d maxOver48=%.2f%% mae=%.3f",
            name, expected.pageCount, worst.over48 * 100, worst.mae
        ))
        fflush(stdout)
    }

    // MARK: - Save round trip

    /// Open + an unchanged save gives a semantically equal file (spec §9 rule 2).
    private func checkSaveRoundTrip(
        name: String,
        source: URL,
        copy: URL,
        notebook: KallioNotebook,
        expected: CorpusExpected
    ) throws {
        let input = KallioSaveInput(
            title: notebook.title,
            bookmarks: notebook.bookmarks,
            pdf: nil,
            cover: nil,
            generator: notebook.manifest.generator,
            now: ISO8601DateFormatter().date(from: "2026-12-08T00:00:00Z") ?? Date(timeIntervalSince1970: 0)
        )
        if let plan = try notebook.planSave(input) {
            let result = try plan.write()
            notebook.didSave(result, plan: plan)
        }

        let reopened = try KallioNotebook.open(copy)
        XCTAssertEqual(reopened.manifest.pages.count, expected.pageCount, "\(name): page count after save")
        XCTAssertEqual(reopened.bookmarks, notebook.bookmarks, "\(name): bookmarks after save")
        XCTAssertEqual(
            reopened.manifest.pages.map(\.id),
            notebook.manifest.pages.map(\.id),
            "\(name): page ids after save"
        )
        for (index, page) in reopened.document.pages.enumerated() {
            page.load()
            XCTAssertNil(page.damage, "\(name): page \(index + 1) after save")
            guard index < expected.pages.count else { continue }
            XCTAssertEqual(page.layers.count, expected.pages[index].layers, "\(name): page \(index + 1) layers after save")
            XCTAssertEqual(
                page.layers.reduce(0) { $0 + $1.elements.count },
                expected.pages[index].elements,
                "\(name): page \(index + 1) elements after save"
            )
        }

        try assertSemanticallyEqual(name: name, original: source, saved: copy)
    }

    private func assertSemanticallyEqual(name: String, original: URL, saved: URL) throws {
        let before = try KallioArchive.open(original)
        let after = try KallioArchive.open(saved)

        let left = stripped(try KJSON.parse(try before.read("manifest.json")))
        let right = stripped(try KJSON.parse(try after.read("manifest.json")))
        XCTAssertEqual(left, right, "\(name): the manifest changed")

        let manifest = try KallioManifest.parse(before.read("manifest.json"))
        for info in manifest.pages {
            let entry = info.entryName
            guard after.entry(entry) != nil else {
                XCTFail("\(name): page entry \(entry) is missing after the save")
                continue
            }
            XCTAssertEqual(
                try KallioPageCodec.decode(try before.read(entry)),
                try KallioPageCodec.decode(try after.read(entry)),
                "\(name): \(entry) changed"
            )
        }

        // Assets, thumbnails, caches and unknown entries: byte for byte, none lost or added.
        let beforeNames = Set(before.entries.map(\.name)).filter { !isStructural($0) }
        let afterNames = Set(after.entries.map(\.name)).filter { !isStructural($0) }
        XCTAssertEqual(beforeNames.sorted(), afterNames.sorted(), "\(name): entries other than pages differ")
        for entry in beforeNames where after.entry(entry) != nil {
            XCTAssertEqual(
                try before.read(entry), try after.read(entry),
                "\(name): entry \(entry) changed"
            )
        }
    }

    private func isStructural(_ name: String) -> Bool {
        name == "mimetype" || name == "manifest.json" || name.hasPrefix("pages/")
    }

    /// The manifest as JSON, minus the keys the spec allows a save to change.
    private func stripped(_ root: KJSON) -> KJSON {
        guard case .object(var object) = root else { return root }
        for key in ["modified", "generator", "cover"] {
            object.removeValue(forKey: key)
        }
        if case .array(let pages)? = object["pages"] {
            object["pages"] = .array(pages.map { page -> KJSON in
                guard case .object(var fields) = page else { return page }
                fields.removeValue(forKey: "thumb")
                return .object(fields)
            })
        }
        return .object(object)
    }

    private func canonicalJSON(_ object: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - Invalid notebooks

    func testInvalidNotebooks() throws {
        try requireCorpus()
        let names = try names(in: invalidFolder, extension: ".kallio")
        XCTAssertEqual(names.count, 12, "the corpus has 12 invalid notebooks")
        for name in names {
            let source = invalidFolder.appendingPathComponent("\(name).kallio")
            let expected = try CorpusExpected(contentsOf: invalidFolder.appendingPathComponent("\(name).expected.json"))
            let before = try Data(contentsOf: source)
            let (_, copy) = try self.copy(source, named: name)
            let observed = try observe(copy)
            XCTAssertEqual(observed.reaction, expected.reaction, "\(name): reaction")
            XCTAssertEqual(observed.damagedPages, expected.damagedPages, "\(name): damaged pages")
            XCTAssertEqual(try Data(contentsOf: copy), before, "\(name): the file changed on disk")
            if expected.reaction == "recovered", let state = expected.state {
                try checkRecoveredState(name: name, file: copy, state: state)
            }
        }
    }

    /// What the app does with a file: the reaction vocabulary of the corpus (spec §8).
    private func observe(_ url: URL) throws -> (reaction: String, damagedPages: [Int]) {
        do {
            let notebook = try KallioNotebook.open(url)
            if notebook.readOnly {
                return ("read-only", [])
            }
            for page in notebook.document.pages {
                page.load()
            }
            let damaged = notebook.document.pages.enumerated()
                .filter { $0.element.damage != nil }
                .map { $0.offset + 1 }
            if !damaged.isEmpty {
                return ("page-damaged", damaged)
            }
            if notebook.recovered {
                return ("recovered", [])
            }
            return ("ok", [])
        } catch let error as KallioOpenError {
            switch error {
            case .notKallio:
                return ("not-kallio", [])
            case .tooNew:
                return ("too-new", [])
            case .damaged, .invalid:
                // Spec §8: a manifest that is missing, not JSON, fails its CRC or breaks §3 is damaged.
                return ("damaged", [])
            }
        } catch KallioZipError.notKallio {
            return ("not-kallio", [])
        } catch {
            return ("damaged", [])
        }
    }

    /// `interrupted-save` must recover exactly the `appended` notebook.
    private func checkRecoveredState(name: String, file: URL, state: String) throws {
        let stateURL = validFolder.appendingPathComponent("\(state).kallio")
        guard FileManager.default.fileExists(atPath: stateURL.path) else { return }
        let recovered = try KallioNotebook.open(file)
        let reference = try KallioNotebook.open(stateURL)
        XCTAssertEqual(recovered.title, reference.title, "\(name): recovered title")
        XCTAssertEqual(
            recovered.manifest.pages.map(\.id),
            reference.manifest.pages.map(\.id),
            "\(name): recovered pages"
        )
        XCTAssertGreaterThan(recovered.archive.deadBytes, 0, "\(name): no dead bytes")
        for (index, page) in recovered.document.pages.enumerated() {
            page.load()
            XCTAssertNil(page.damage, "\(name): recovered page \(index + 1) is damaged")
        }
    }
}

// MARK: - expected.json

struct CorpusError: Error, CustomStringConvertible {
    var description: String

    init(_ description: String) {
        self.description = description
    }
}

/// One `<name>.expected.json`: valid files have a title, pages and renders; invalid ones a reaction.
struct CorpusExpected {
    struct Page {
        var id: String
        var width: Double
        var height: Double
        var background: [String: Any]
        var bookmark: String?
        var layers: Int
        var elements: Int
    }

    var title: String
    var pageCount: Int
    var pages: [Page]
    var renders: [String]
    var reaction: String
    var damagedPages: [Int]
    var state: String?

    init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CorpusError("\(url.lastPathComponent) is not a JSON object")
        }
        title = root["title"] as? String ?? ""
        pageCount = root["pageCount"] as? Int ?? 0
        renders = root["renders"] as? [String] ?? []
        reaction = root["reaction"] as? String ?? "ok"
        damagedPages = root["pages"] as? [Int] ?? []
        state = root["state"] as? String
        pages = (root["pages"] as? [[String: Any]] ?? []).compactMap { page in
            guard let id = page["id"] as? String,
                  let width = (page["width"] as? NSNumber)?.doubleValue,
                  let height = (page["height"] as? NSNumber)?.doubleValue,
                  let background = page["background"] as? [String: Any] else { return nil }
            return Page(
                id: id,
                width: width,
                height: height,
                background: background,
                bookmark: page["bookmark"] as? String,
                layers: page["layers"] as? Int ?? 0,
                elements: page["elements"] as? Int ?? 0
            )
        }
    }
}

// MARK: - JSON for expected.json

/// The manifest background as `expected.json` holds it (`KallioCorpusGenerator.backgroundJSON`).
func backgroundJSON(_ background: KBackground) -> [String: Any] {
    var object: [String: Any] = ["type": background.type]
    switch background.type {
    case "paper":
        object["style"] = background.style
        object["color"] = String(format: "#%08x", background.color)
        object["config"] = background.config
    case "pdf":
        object["asset"] = background.asset.map { $0 as Any } ?? NSNull()
        object["page"] = background.page
        if let missing = background.missing {
            object["missing"] = missing
        }
    case "image":
        object["asset"] = background.asset.map { $0 as Any } ?? NSNull()
        if let missing = background.missing {
            object["missing"] = missing
        }
    default:
        for (key, value) in background.extra {
            object[key] = jsonObject(value)
        }
    }
    return object
}

func jsonObject(_ value: KJSON) -> Any {
    switch value {
    case .null: return NSNull()
    case .bool(let flag): return flag
    case .number(let number): return number
    case .string(let text): return text
    case .array(let items): return items.map(jsonObject)
    case .object(let fields): return fields.mapValues(jsonObject)
    }
}
