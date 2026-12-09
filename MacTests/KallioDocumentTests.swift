import AppKit
import KallioKit
import XCTest
import XoppCore
import XoppKallio
@testable import KallioMac

/// `.kallio` documents: lazy open, append save, import, Save As, errors and compaction.
final class KallioDocumentTests: XCTestCase {
    private var folder: URL!
    private var documents: [NotebookDocument] = []
    private var savedCacheRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("KallioDocumentTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        savedCacheRoot = NotebookDocument.pdfCacheRoot
        NotebookDocument.pdfCacheRoot = folder.appendingPathComponent("pdf-cache", isDirectory: true)
    }

    override func tearDownWithError() throws {
        for document in documents {
            document.updateChangeCount(.changeCleared)
            document.close()
            document.saver.drain()
        }
        documents = []
        NotebookDocument.pdfCacheRoot = savedCacheRoot
        try? FileManager.default.removeItem(at: folder)
        try super.tearDownWithError()
    }

    // MARK: - Helpers

    private func resource(_ name: String, _ ext: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: ext))
    }

    private func copy(_ name: String, _ ext: String, as fileName: String? = nil) throws -> URL {
        let target = folder.appendingPathComponent(fileName ?? "\(name).\(ext)")
        try FileManager.default.copyItem(at: resource(name, ext), to: target)
        return target
    }

    private func track(_ document: NotebookDocument) -> NotebookDocument {
        documents.append(document)
        return document
    }

    private func open(_ url: URL) throws -> NotebookDocument {
        track(try NotebookDocument(contentsOf: url, ofType: NotebookDocument.kallioType))
    }

    @discardableResult
    private func save(
        _ document: NotebookDocument,
        to url: URL,
        _ operation: NSDocument.SaveOperationType = .saveOperation
    ) -> Error? {
        let done = expectation(description: "save")
        var failure: Error?
        document.save(to: url, ofType: NotebookDocument.kallioType, for: operation) { error in
            failure = error
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
        return failure
    }

    @discardableResult
    private func addStroke(to document: NotebookDocument, page: Int = 0, y: Double = 100) throws -> UInt64 {
        let stroke = Stroke(
            tool: "pen",
            color: Rgba(r: 10, g: 20, b: 30),
            width: 1.5,
            points: [StrokePoint(x: 20, y: y, z: -1), StrokePoint(x: 200, y: y + 30, z: -1)]
        )
        let edit = try insertElements(document.model, pageIndex: page, elements: [.stroke(stroke)])
        document.history.push([edit])
        document.noteEdit()
        return stroke.id
    }

    private func ids(onPage page: Int, of url: URL) throws -> [UInt64] {
        let notebook = try KallioNotebook.open(url)
        return notebook.document.pages[page].layers.flatMap(\.elements).compactMap(\.id)
    }

    private func bytes(_ url: URL) throws -> Data {
        try Data(contentsOf: url)
    }

    private func assertKallioMagic(_ url: URL, line: UInt = #line) throws {
        let data = try bytes(url)
        XCTAssertGreaterThan(data.count, 73, line: line)
        XCTAssertEqual(data.prefix(4), Data([0x50, 0x4B, 0x03, 0x04]), line: line)
        XCTAssertEqual(
            String(decoding: data.subdata(in: 30..<73), as: UTF8.self),
            "mimetypeapplication/vnd.kallio.notebook+zip",
            line: line
        )
    }

    /// A copy of `example.kallio` with its manifest changed.
    private func variant(_ name: String, _ change: (inout KallioManifest) -> Void) throws -> URL {
        let archive = try KallioArchive.open(resource("example", "kallio"))
        var manifest = try KallioManifest.parse(archive.read("manifest.json"))
        change(&manifest)
        var items = [
            KallioZipItem(name: "mimetype", data: Data(kallioMimetype.utf8), method: .stored),
            KallioZipItem(name: "manifest.json", data: manifest.serialized(), method: .deflate),
        ]
        for entry in archive.entries where entry.name.hasPrefix("pages/") {
            items.append(KallioZipItem(name: entry.name, data: try archive.read(entry.name), method: .deflate))
        }
        let url = folder.appendingPathComponent(name)
        _ = try KallioZipWriter.writeNew(items, to: url)
        return url
    }

    private func waitForPDF(_ document: NotebookDocument) {
        let arrived = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in document.extractedPDFURL != nil },
            object: nil
        )
        wait(for: [arrived], timeout: 20)
    }

    // MARK: - Types

    func testKallioIsTheOnlyNativeAndWritableType() {
        XCTAssertEqual(NotebookDocument.writableTypes, [NotebookDocument.kallioType])
        XCTAssertTrue(NotebookDocument.isNativeType(NotebookDocument.kallioType))
        XCTAssertFalse(NotebookDocument.isNativeType(NotebookDocument.xoppType))
        XCTAssertFalse(NotebookDocument.preservesVersions)
        let url = URL(fileURLWithPath: "/tmp/a.kallio")
        XCTAssertEqual(try NSDocumentController.shared.typeForContents(of: url), NotebookDocument.kallioType)
        XCTAssertTrue(NSDocumentController.shared is NotebookDocumentController)
    }

    // MARK: - Open

    func testOpeningLoadsNoPageUntilItIsRead() throws {
        let url = try copy("example", "kallio")
        let archive = try KallioArchive.open(url)
        let manifest = try KallioManifest.parse(archive.read("manifest.json"))

        let document = try open(url)

        // First, before anything (like `isWhiteboard`) touches layers.
        XCTAssertTrue(document.model.pages.allSatisfy { !$0.isLoaded })
        XCTAssertEqual(document.model.pages.count, manifest.pages.count)
        XCTAssertFalse(document.isReadOnly)
        XCTAssertEqual(document.openNotices, [])
        XCTAssertFalse(document.model.pages[0].layers.isEmpty)
        XCTAssertTrue(document.model.pages[0].isLoaded)
    }

    // MARK: - Save in place

    func testSaveInPlaceAppendsToTheFile() throws {
        let url = try copy("example", "kallio")
        let document = try open(url)
        let before = try bytes(url)
        let pages = document.model.pages.count
        let stroke = try addStroke(to: document)

        XCTAssertNil(save(document, to: url))

        let after = try bytes(url)
        XCTAssertEqual(after.prefix(before.count), before, "an append never changes what was there")
        XCTAssertGreaterThan(after.count, before.count)
        XCTAssertLessThanOrEqual(after.count - before.count, 256 * 1024)
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertTrue(try ids(onPage: 0, of: url).contains(stroke))
        XCTAssertEqual(try KallioNotebook.open(url).document.pages.count, pages)
        let modified = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        XCTAssertEqual(document.fileModificationDate, modified)

        // Nothing changed: nothing is written.
        XCTAssertNil(save(document, to: url, .autosaveInPlaceOperation))
        XCTAssertEqual(try bytes(url), after)
    }

    func testEditsMadeWhileSavingStayUnsaved() throws {
        let url = try copy("example", "kallio")
        let document = try open(url)
        let first = try addStroke(to: document)
        let before = try bytes(url)

        // Hold the writer queue, so the write cannot finish before the second edit.
        document.saver.queue.suspend()
        var held = true
        defer { if held { document.saver.queue.resume() } }
        var finished = false
        let done = expectation(description: "save")
        document.save(to: url, ofType: NotebookDocument.kallioType, for: .saveOperation) { error in
            XCTAssertNil(error)
            finished = true
            done.fulfill()
        }
        // AppKit may grant file access on a later turn of the run loop; the plan is made then.
        let planned = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in document.saver.lastPlanSeconds > 0 },
            object: nil
        )
        wait(for: [planned], timeout: 20)
        XCTAssertFalse(finished)
        XCTAssertEqual(try bytes(url), before, "the write is still in flight")

        let second = try addStroke(to: document, y: 300)
        document.saver.queue.resume()
        held = false
        wait(for: [done], timeout: 30)

        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertTrue(try ids(onPage: 0, of: url).contains(first))
        XCTAssertFalse(try ids(onPage: 0, of: url).contains(second), "made after the plan")
        XCTAssertNil(save(document, to: url))
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertTrue(try ids(onPage: 0, of: url).contains(second))
    }

    /// A write that fails part way (the file may not grow past a limit) loses nothing.
    func testAWriteErrorMidSaveKeepsThePreviousFileReadable() throws {
        let url = try copy("example", "kallio")
        let document = try open(url)
        let original = try ids(onPage: 0, of: url)
        let before = try bytes(url)
        let stroke = try addStroke(to: document)

        signal(SIGXFSZ, SIG_IGN)
        var normal = rlimit()
        XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &normal), 0)
        var tight = normal
        tight.rlim_cur = rlim_t(before.count + 64)
        XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &tight), 0)
        let failure = save(document, to: url)
        XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &normal), 0)

        XCTAssertNotNil(failure)
        XCTAssertTrue(document.isDocumentEdited)
        let after = try bytes(url)
        XCTAssertEqual(after.count, before.count + 64, "the write really stopped part way")
        XCTAssertEqual(after.prefix(before.count), before)
        XCTAssertEqual(try ids(onPage: 0, of: url), original)

        // The next save drops the leftovers and writes the change.
        XCTAssertNil(save(document, to: url))
        let reopened = try KallioNotebook.open(url)
        XCTAssertFalse(reopened.recovered)
        XCTAssertTrue(try ids(onPage: 0, of: url).contains(stroke))
    }

    func testAFailedFullWriteKeepsTheFileThatWasThere() throws {
        let target = try copy("example", "kallio", as: "kept.kallio")
        let before = try bytes(target)
        let document = track(NotebookDocument())

        signal(SIGXFSZ, SIG_IGN)
        var normal = rlimit()
        XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &normal), 0)
        var tight = normal
        tight.rlim_cur = 100
        XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &tight), 0)
        XCTAssertThrowsError(
            try document.writeSafely(to: target, ofType: NotebookDocument.kallioType, for: .saveAsOperation)
        )
        XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &normal), 0)

        XCTAssertEqual(try bytes(target), before)
        XCTAssertNil(document.kallioNotebook)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertFalse(names.contains { $0.contains("kallio-tmp") }, "\(names)")
    }

    // MARK: - Import

    func testXoppImportIsAnUntitledKallioAndTheXoppIsNeverWritten() throws {
        let source = try copy("doc", "xopp")
        let before = try bytes(source)
        let made = try NSDocumentController.shared.makeDocument(
            withContentsOf: source,
            ofType: NotebookDocument.xoppType
        )
        let document = track(try XCTUnwrap(made as? NotebookDocument))

        XCTAssertNil(document.fileURL)
        XCTAssertEqual(document.fileType, NotebookDocument.kallioType)
        XCTAssertEqual(document.displayName, "doc")
        XCTAssertTrue(document.isDocumentEdited)

        let target = folder.appendingPathComponent("a.kallio")
        XCTAssertNil(save(document, to: target, .saveAsOperation))

        try assertKallioMagic(target)
        let reopened = try KallioNotebook.open(target)
        XCTAssertEqual(reopened.document.pages.count, document.model.pages.count)
        XCTAssertEqual(reopened.title, "a")
        XCTAssertEqual(document.fileURL?.standardizedFileURL, target.standardizedFileURL)
        XCTAssertEqual(try bytes(source), before)
        XCTAssertThrowsError(
            try document.writeSafely(to: source, ofType: NotebookDocument.kallioType, for: .saveAsOperation)
        )
        XCTAssertEqual(try bytes(source), before)
    }

    func testPDFImportEmbedsThePDFAndSaveAsKeepsIt() throws {
        let pdf = try resource("three-pages", "pdf")
        let document = track(try NotebookDocument(importingPDF: pdf))
        let notes = folder.appendingPathComponent("notes", isDirectory: true)
        try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
        let target = notes.appendingPathComponent("lecture.kallio")

        XCTAssertNil(save(document, to: target, .saveAsOperation))

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: notes.path), ["lecture.kallio"])
        XCTAssertEqual(try KallioNotebook.open(target).pdfAsset?.name, "three-pages.pdf")

        // Reopened, the PDF comes out of the file into the cache.
        let reopened = try open(target)
        waitForPDF(reopened)
        let cached = try XCTUnwrap(reopened.backgroundPDFURL)
        XCTAssertTrue(cached.path.hasPrefix(NotebookDocument.pdfCacheRoot.path), cached.path)
        XCTAssertEqual(try bytes(cached), try bytes(pdf))

        // Save As straight after opening, before the extraction may have run, keeps PDF and name.
        let again = try open(target)
        let copyURL = notes.appendingPathComponent("copy.kallio")
        XCTAssertNil(save(again, to: copyURL, .saveAsOperation))
        let copy = try KallioNotebook.open(copyURL)
        XCTAssertEqual(copy.pdfAsset?.name, "three-pages.pdf")
        XCTAssertNotEqual(copy.notebookId, try KallioNotebook.open(target).notebookId)

        // An append after a stroke keeps the same PDF entry.
        let sha = copy.pdfAsset?.sha
        try addStroke(to: again)
        let size = try bytes(copyURL).count
        XCTAssertNil(save(again, to: copyURL))
        XCTAssertLessThan(try bytes(copyURL).count - size, 4 * 1024, "the PDF is not written again")
        XCTAssertEqual(try KallioNotebook.open(copyURL).pdfAsset?.sha, sha)
    }

    // MARK: - Save As, Save To and moves

    func testSaveAsMovesTheSessionAndLaterSavesAppendThere() throws {
        let first = try copy("example", "kallio")
        let original = try bytes(first)
        let document = try open(first)
        let second = folder.appendingPathComponent("second.kallio")

        XCTAssertNil(save(document, to: second, .saveAsOperation))
        let written = try bytes(second)
        try addStroke(to: document)
        XCTAssertNil(save(document, to: second))

        let appended = try bytes(second)
        XCTAssertGreaterThan(appended.count, written.count)
        XCTAssertEqual(appended.prefix(written.count), written)
        XCTAssertEqual(try bytes(first), original)
    }

    /// Duplicate reads the original's file into a document that has no URL of its own yet.
    func testTheFirstSaveOfADuplicateIsANewNotebook() throws {
        let url = try copy("example", "kallio")
        let original = try bytes(url)
        let duplicate = try open(url)
        duplicate.fileURL = nil
        let id = duplicate.kallioNotebook?.notebookId
        let target = folder.appendingPathComponent("duplicate.kallio")

        XCTAssertNil(save(duplicate, to: target))

        XCTAssertNotEqual(try KallioNotebook.open(target).notebookId, id)
        XCTAssertEqual(duplicate.fileURL?.standardizedFileURL, target.standardizedFileURL)
        XCTAssertEqual(try bytes(url), original)
    }

    func testSaveToWritesACopyAndKeepsTheSession() throws {
        let url = try copy("example", "kallio")
        let document = try open(url)
        let session = document.kallioNotebook
        let target = folder.appendingPathComponent("to.kallio")

        XCTAssertNil(save(document, to: target, .saveToOperation))

        XCTAssertTrue(document.kallioNotebook === session)
        XCTAssertEqual(document.fileURL?.standardizedFileURL, url.standardizedFileURL)
        XCTAssertNotEqual(try KallioNotebook.open(target).notebookId, session?.notebookId)
    }

    func testSavingAfterAMoveWritesTheNotebookAtItsNewPlaceWithTheSameId() throws {
        let url = try copy("example", "kallio")
        let earlier = try ids(onPage: 0, of: url)
        let document = try open(url)
        let id = document.kallioNotebook?.notebookId
        let moved = folder.appendingPathComponent("moved.kallio")
        try FileManager.default.moveItem(at: url, to: moved)
        document.fileURL = moved
        let stroke = try addStroke(to: document)

        XCTAssertNil(save(document, to: moved))

        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(try KallioNotebook.open(moved).notebookId, id)
        // The page was never loaded before the move, and nothing on it was lost.
        XCTAssertEqual(try ids(onPage: 0, of: moved), earlier + [stroke])
        XCTAssertEqual(document.kallioNotebook?.url.standardizedFileURL, moved.standardizedFileURL)
    }

    func testAMovedFileFromANewerMinorVersionIsAppendedToSoNothingIsDropped() throws {
        let url = try variant("newer.kallio") { manifest in
            manifest.minorVersion = 7
            manifest.extra["futureThing"] = .string("kept")
        }
        let document = try open(url)
        let moved = folder.appendingPathComponent("moved-newer.kallio")
        try FileManager.default.moveItem(at: url, to: moved)
        document.fileURL = moved
        let before = try bytes(moved)
        let stroke = try addStroke(to: document)

        XCTAssertNil(save(document, to: moved))

        XCTAssertEqual(try bytes(moved).prefix(before.count), before)
        let reopened = try KallioNotebook.open(moved)
        XCTAssertEqual(reopened.manifest.extra["futureThing"], .string("kept"))
        XCTAssertEqual(reopened.manifest.minorVersion, 7)
        XCTAssertTrue(try ids(onPage: 0, of: moved).contains(stroke))
    }

    // MARK: - Revert

    func testRevertReadsTheFileAgain() throws {
        let url = try copy("example", "kallio")
        let document = try open(url)
        let original = try ids(onPage: 0, of: url)
        try addStroke(to: document)

        try document.revert(toContentsOf: url, ofType: NotebookDocument.kallioType)

        XCTAssertFalse(document.history.canUndo)
        XCTAssertTrue(document.model === document.kallioNotebook?.document)
        XCTAssertEqual(document.model.pages[0].layers.flatMap(\.elements).compactMap(\.id), original)
    }

    // MARK: - Errors

    private func assertOpening(_ url: URL, fails message: String, line: UInt = #line) throws {
        let before = try bytes(url)
        XCTAssertThrowsError(
            try NotebookDocument(contentsOf: url, ofType: NotebookDocument.kallioType),
            line: line
        ) { error in
            XCTAssertEqual((error as NSError).localizedDescription, message, line: line)
        }
        XCTAssertEqual(try bytes(url), before, line: line)
    }

    func testOpenErrorsUseTheWordsOfTheSpecAndChangeNothing() throws {
        let random = folder.appendingPathComponent("x.kallio")
        try Data((0..<4096).map { UInt8(truncatingIfNeeded: $0 &* 131 &+ 7) }).write(to: random)
        try assertOpening(random, fails: "This file isn't a Kallio notebook.")

        let cut = folder.appendingPathComponent("cut.kallio")
        try bytes(resource("example", "kallio")).prefix(120).write(to: cut)
        try assertOpening(cut, fails: "This notebook is damaged and can't be opened.")

        let newer = try variant("newer-major.kallio") { $0.version = 99 }
        try assertOpening(
            newer,
            fails: "This notebook was made with a newer version of Kallio Notes. Update the app to open it."
        )
    }

    func testAReadOnlyNotebookIsNeverWritten() throws {
        let url = try variant("locked.kallio") { $0.requires = ["something-new"] }
        let before = try bytes(url)
        let document = try open(url)

        XCTAssertTrue(document.isReadOnly)
        XCTAssertEqual(document.openNotices, ["Made with a newer version of Kallio Notes; update to edit."])
        XCTAssertNotNil(save(document, to: url))
        XCTAssertNil(save(document, to: url, .autosaveInPlaceOperation))
        XCTAssertNotNil(save(document, to: folder.appendingPathComponent("other.kallio"), .saveAsOperation))
        let saveItem = NSMenuItem(title: "Save", action: #selector(NSDocument.save(_:)), keyEquivalent: "")
        XCTAssertFalse(document.validateUserInterfaceItem(saveItem))
        XCTAssertEqual(try bytes(url), before)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("other.kallio").path))
    }

    func testARecoveredNotebookSaysSo() throws {
        let url = try copy("example", "kallio")
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(repeating: 0x55, count: 500))
        try handle.close()

        let document = try open(url)

        XCTAssertEqual(
            document.openNotices,
            ["This notebook was recovered from an interrupted save. Your last few seconds of changes may be missing."]
        )
    }

    // MARK: - Ink

    /// A pen down in the middle of page 0 of `document`, through the real canvas and controller.
    private func penDown(on document: NotebookDocument) throws -> Bool {
        let suite = "KallioDocumentTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        let canvas = CanvasViewController()
        window.contentViewController = canvas
        window.setContentSize(NSSize(width: 800, height: 600))
        canvas.attachInput(state: EditorState(defaults: defaults))
        window.layoutIfNeeded()
        canvas.load(document)
        window.layoutIfNeeded()
        defer {
            canvas.ink?.cancel()
            canvas.unload()
            window.contentViewController = nil
            defaults.removePersistentDomain(forName: suite)
        }
        let frame = canvas.pageFrame(0)
        let point = canvas.documentView.convert(NSPoint(x: frame.midX, y: frame.minY + 100), to: nil)
        return try XCTUnwrap(canvas.ink).feed(
            locationInWindow: point,
            timestamp: 1,
            pointer: .mouse,
            pressure: 0.5,
            phase: .down
        )
    }

    func testInkStartsOnlyWhereItCanBeSaved() throws {
        XCTAssertTrue(try penDown(on: open(copy("example", "kallio"))))

        let locked = try variant("locked-ink.kallio") { $0.requires = ["something-new"] }
        XCTAssertFalse(try penDown(on: open(locked)))

        // The manifest names a page whose entry is not in the file.
        let broken = try variant("damaged-page.kallio") { $0.pages[0].id = UUID().uuidString.lowercased() }
        let document = try open(broken)
        XCTAssertFalse(try penDown(on: document))
        XCTAssertNotNil(document.model.pages[0].damage)
    }

    // MARK: - Compaction

    func testCompactionDropsDeadBytesAndSavesStillWork() throws {
        let url = try copy("example", "kallio")
        let document = try open(url)
        var strokes: [UInt64] = []
        for index in 0..<4 {
            strokes.append(try addStroke(to: document, y: 100 + Double(index) * 50))
            XCTAssertNil(save(document, to: url))
        }
        let grown = try bytes(url).count

        let done = expectation(description: "compact")
        document.compact(force: true) { compacted in
            XCTAssertTrue(compacted)
            done.fulfill()
        }
        // A save asked for during the compaction waits for it.
        strokes.append(try addStroke(to: document, y: 400))
        XCTAssertNil(save(document, to: url))
        wait(for: [done], timeout: 30)

        XCTAssertLessThan(try bytes(url).count, grown)
        let found = try ids(onPage: 0, of: url)
        XCTAssertTrue(strokes.allSatisfy(found.contains))
        XCTAssertFalse(document.isDocumentEdited)
    }

    /// Revert and Save As wait for file access, so they cannot run into a compaction.
    func testACompactionHoldsTheDocumentsFileAccess() throws {
        let url = try copy("example", "kallio")
        let document = try open(url)
        try addStroke(to: document)
        XCTAssertNil(save(document, to: url))

        var compacted: Bool?
        document.compact(force: true) { compacted = $0 }
        let granted = expectation(description: "file access")
        document.performAsynchronousFileAccess { release in
            XCTAssertEqual(compacted, true)
            release()
            granted.fulfill()
        }
        wait(for: [granted], timeout: 30)
    }

    /// A duplicate reads from the original's file and must never rewrite it.
    func testADocumentOnlyCompactsItsOwnFile() throws {
        let url = try copy("example", "kallio")
        let document = try open(url)
        try addStroke(to: document)
        XCTAssertNil(save(document, to: url))
        let before = try bytes(url)
        document.fileURL = nil

        let done = expectation(description: "compact")
        document.compact(force: true) { compacted in
            XCTAssertFalse(compacted)
            done.fulfill()
        }
        wait(for: [done], timeout: 30)

        XCTAssertEqual(try bytes(url), before)
    }

    // MARK: - Notes panel

    func testTheNotesPanelMakesAKallioNotebook() throws {
        let suite = "KallioDocumentTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let library = NotesLibrary(defaults: defaults)

        let url = try library.createNotebook(in: folder, whiteboard: false)

        XCTAssertEqual(url.lastPathComponent, "Untitled.kallio")
        try assertKallioMagic(url)
        XCTAssertEqual(try open(url).model.pages.count, 1)
    }
}
