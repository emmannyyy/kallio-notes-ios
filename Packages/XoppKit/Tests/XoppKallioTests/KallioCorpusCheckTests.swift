import Foundation
import XCTest
import XoppCore
import KallioKit

@testable import XoppKallio

/// Card 107: reads the conformance corpus in `kallio-qa/specs/kallio-corpus` back and checks rule 6.
///
/// Skips when the folder is missing (a checkout that never generated it). Point `KALLIO_CORPUS_OUT`
/// at another folder to check that one instead.
///
/// 1. `kallio.py check` passes for every `valid/` file (macOS only; the checker is the reference reader).
/// 2. `KallioNotebook` opens it and title, page count, page sizes, backgrounds, bookmarks and the
///    layer/element counts per page equal `<name>.expected.json`.
/// 3. Open + load every page + save to a temp copy gives a semantically equal file (spec §9 rule 2):
///    equal manifests as JSON minus `modified`, `generator`, `cover` and `thumb`; page entries that
///    decode to equal `KPageContent`; assets and unknown entries byte for byte.
/// 4. Every `invalid/` file gives the reaction in its `expected.json` and its bytes are unchanged.
final class KallioCorpusCheckTests: XCTestCase {
    // MARK: - Where the corpus is

    private var corpusFolder: URL {
        let environment = ProcessInfo.processInfo.environment
        if let path = environment["KALLIO_CORPUS_OUT"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        // Packages/XoppKit/Tests/XoppKallioTests/<this file> → the repo → wt → kallio-qa.
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return repo.deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("specs/kallio-corpus", isDirectory: true)
    }

    private var validFolder: URL { corpusFolder.appendingPathComponent("valid", isDirectory: true) }
    private var invalidFolder: URL { corpusFolder.appendingPathComponent("invalid", isDirectory: true) }

    private func requireCorpus() throws {
        guard FileManager.default.fileExists(atPath: validFolder.path) else {
            throw XCTSkip("no corpus at \(corpusFolder.path); set KALLIO_CORPUS_OUT")
        }
    }

    private func names(in folder: URL, extension suffix: String) throws -> [String] {
        let all = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        return all
            .filter { $0.hasSuffix(suffix) && !$0.hasPrefix(".") }
            .map { String($0.dropLast(suffix.count)) }
            .sorted()
    }

    // MARK: - Valid

    func testValidNotebooks() throws {
        try requireCorpus()
        let names = try names(in: validFolder, extension: ".kallio")
        XCTAssertFalse(names.isEmpty, "the corpus has no valid notebooks")
        for name in names {
            let url = validFolder.appendingPathComponent("\(name).kallio")
            let expected = try CorpusExpected(contentsOf: validFolder.appendingPathComponent("\(name).expected.json"))
            try checkValid(name: name, url: url, expected: expected)
        }
    }

    private func checkValid(name: String, url: URL, expected: CorpusExpected) throws {
        let notebook = try KallioNotebook.open(url)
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
            XCTAssertEqual(info.bookmark?.label ?? "", page.bookmark ?? "", "\(label) bookmark")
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

        for render in expected.renders {
            let png = validFolder.appendingPathComponent(name).appendingPathComponent(render)
            XCTAssertTrue(FileManager.default.fileExists(atPath: png.path), "\(name): no \(render)")
        }

        try checkSaveRoundTrip(name: name, url: url, notebook: notebook)
    }

    /// Open + save without edits gives a semantically equal file (spec §9 rule 2).
    private func checkSaveRoundTrip(name: String, url: URL, notebook: KallioNotebook) throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("kallio-corpus-check-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let copy = folder.appendingPathComponent("\(name).kallio")
        try FileManager.default.copyItem(at: url, to: copy)

        let reopened = try KallioNotebook.open(copy)
        for page in reopened.document.pages {
            page.load()
        }
        let input = KallioSaveInput(
            title: reopened.title,
            bookmarks: reopened.bookmarks,
            pdf: nil,
            cover: nil,
            generator: reopened.manifest.generator,
            now: ISO8601DateFormatter().date(from: "2026-12-08T00:00:00Z") ?? Date(timeIntervalSince1970: 0)
        )
        if let plan = try reopened.planSave(input) {
            let result = try plan.write()
            reopened.didSave(result, plan: plan)
        }

        try assertSemanticallyEqual(name: name, original: url, saved: copy)
    }

    // MARK: - Invalid

    func testInvalidNotebooks() throws {
        try requireCorpus()
        let names = try names(in: invalidFolder, extension: ".kallio")
        XCTAssertFalse(names.isEmpty, "the corpus has no invalid notebooks")
        for name in names {
            let url = invalidFolder.appendingPathComponent("\(name).kallio")
            let expected = try CorpusExpected(contentsOf: invalidFolder.appendingPathComponent("\(name).expected.json"))
            let before = try Data(contentsOf: url)
            let observed = try observe(url)
            XCTAssertEqual(observed.reaction, expected.reaction, "\(name): reaction")
            XCTAssertEqual(observed.damagedPages, expected.damagedPages, "\(name): damaged pages")
            let after = try Data(contentsOf: url)
            XCTAssertEqual(before, after, "\(name): the file changed on disk")
            if expected.reaction == "recovered", let state = expected.state {
                try checkRecoveredState(name: name, state: state)
            }
        }
    }

    /// What the app does with a file: the reaction vocabulary of the corpus.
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
    private func checkRecoveredState(name: String, state: String) throws {
        let stateURL = validFolder.appendingPathComponent("\(state).kallio")
        guard FileManager.default.fileExists(atPath: stateURL.path) else { return }
        let recovered = try KallioNotebook.open(invalidFolder.appendingPathComponent("\(name).kallio"))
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

    // MARK: - The reference checker

    func testReferenceCheckerPasses() throws {
        try requireCorpus()
        #if os(macOS)
        let python = "/usr/bin/python3"
        let tool = corpusFolder.deletingLastPathComponent()
            .appendingPathComponent("kallio-tools/kallio.py")
        guard FileManager.default.isExecutableFile(atPath: python),
              FileManager.default.fileExists(atPath: tool.path) else {
            throw XCTSkip("python3 or kallio.py is missing")
        }
        let urls = try names(in: validFolder, extension: ".kallio")
            .map { validFolder.appendingPathComponent("\($0).kallio") }
        XCTAssertFalse(urls.isEmpty)
        // One invocation for the whole corpus: it prints a line per file and exits 1 on any error.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = ["-I", tool.path, "check"] + urls.map(\.path)
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: output, as: UTF8.self)
        XCTAssertEqual(process.terminationStatus, 0, "kallio.py check failed:\n\(text)")
        print(text)
        #else
        throw XCTSkip("kallio.py check runs on macOS only")
        #endif
    }

    // MARK: - Semantic equality

    private func assertSemanticallyEqual(name: String, original: URL, saved: URL) throws {
        let before = try KallioArchive.open(original)
        let after = try KallioArchive.open(saved)

        let left = stripped(try KJSON.parse(try before.read("manifest.json")))
        let right = stripped(try KJSON.parse(try after.read("manifest.json")))
        XCTAssertEqual(left, right, "\(name): the manifest changed")

        let manifest = try KallioManifest.parse(before.read("manifest.json"))
        for info in manifest.pages {
            let entry = info.entryName
            guard let one = archiveEntry(before, entry), let two = archiveEntry(after, entry) else {
                XCTFail("\(name): page entry \(entry) is missing after the save")
                continue
            }
            XCTAssertEqual(
                try KallioPageCodec.decode(before.read(one)),
                try KallioPageCodec.decode(after.read(two)),
                "\(name): \(entry) changed"
            )
        }

        // Assets, thumbnails, caches and unknown entries: byte for byte, and none lost or added.
        let beforeNames = Set(before.entries.map(\.name)).filter { !isStructural($0) }
        let afterNames = Set(after.entries.map(\.name)).filter { !isStructural($0) }
        XCTAssertEqual(beforeNames.sorted(), afterNames.sorted(), "\(name): entries other than pages differ")
        for entry in beforeNames {
            guard after.entry(entry) != nil else { continue }
            XCTAssertEqual(
                try before.read(entry), try after.read(entry),
                "\(name): entry \(entry) changed"
            )
        }
    }

    private func archiveEntry(_ archive: KallioArchive, _ name: String) -> String? {
        archive.entry(name) == nil ? nil : name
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
}

// MARK: - expected.json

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
            let bookmark = page["bookmark"] as? String
            return Page(
                id: id,
                width: width,
                height: height,
                background: background,
                bookmark: bookmark,
                layers: page["layers"] as? Int ?? 0,
                elements: page["elements"] as? Int ?? 0
            )
        }
    }
}
