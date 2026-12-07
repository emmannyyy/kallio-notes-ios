import XCTest
import XoppCore
@testable import XoppFind

final class InkIndexStoreTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = try temporaryDirectory()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func sample() -> InkIndex {
        var index = InkIndex(engine: "vision-3", langs: ["en-US"])
        index.insert([inkLine(["hello world", "hallo world"], wordBoxes: [InkBox(x: 1.5, y: 2.5, width: 3, height: 4), nil])], for: "abc")
        return index
    }

    func testRoundTrip() throws {
        let store = InkIndexStore(directory: directory.appendingPathComponent("space"), notebookID: "nb1")
        try store.save(sample())
        XCTAssertEqual(store.load(engine: "vision-3", langs: ["en-US"]), sample())
        XCTAssertEqual(store.fileURL.lastPathComponent, "nb1.json")
        let json = try String(contentsOf: store.fileURL, encoding: .utf8)
        XCTAssertTrue(json.contains("\"v\":1"))
        XCTAssertTrue(json.contains("\"engine\":\"vision-3\""))
        XCTAssertTrue(json.contains("\"langs\":[\"en-US\"]"))
        XCTAssertTrue(json.contains("[1.5,2.5,3,4]"), json)
        store.delete()
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    func testDiscardsOtherEngineLanguagesVersionAndGarbage() throws {
        let store = InkIndexStore(directory: directory, notebookID: "nb")
        for (engine, langs) in [("vision-4", ["en-US"]), ("vision-3", ["fr-FR"]), ("vision-3", ["en-US", "fr-FR"])] {
            try store.save(sample())
            let loaded = store.load(engine: engine, langs: langs)
            XCTAssertTrue(loaded.pages.isEmpty)
            XCTAssertEqual(loaded.engine, engine)
            XCTAssertEqual(loaded.langs, langs)
            XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
        }
        var old = sample()
        old.v = InkIndex.currentVersion + 1
        try store.save(old)
        XCTAssertTrue(store.load(engine: "vision-3", langs: ["en-US"]).pages.isEmpty)

        try Data("not json".utf8).write(to: store.fileURL)
        XCTAssertTrue(store.load(engine: "vision-3", langs: ["en-US"]).pages.isEmpty)
    }

    func testPruneKeepsPagesInUseAndTheNewestUnused() {
        var index = InkIndex(engine: "e", langs: [])
        index.insert([], for: "used-old")
        for i in 0..<250 {
            index.insert([], for: "k\(i)")
        }
        index.prune(keeping: ["used-old"])
        XCTAssertEqual(index.pages.count, 201)
        XCTAssertNotNil(index.pages["used-old"])
        XCTAssertNil(index.pages["k49"])
        XCTAssertNotNil(index.pages["k50"])
        XCTAssertNotNil(index.pages["k249"])
    }

    func testTouchedEntryOutlivesOlderOnes() {
        var index = InkIndex(engine: "e", langs: [])
        index.insert([], for: "a")
        index.insert([], for: "b")
        index.insert([], for: "c")
        index.touch(["a"])
        index.prune(keeping: [], unusedLimit: 2)
        XCTAssertEqual(Set(index.pages.keys), ["a", "c"])
    }

    func testNeverWritesNextToTheNotebook() throws {
        let notebooks = directory.appendingPathComponent("notebooks")
        let caches = directory.appendingPathComponent("Caches/FindIndex/local")
        try FileManager.default.createDirectory(at: notebooks, withIntermediateDirectories: true)
        let xopp = notebooks.appendingPathComponent("nb.xopp")
        let source = try XCTUnwrap(Bundle.module.url(forResource: "handwriting", withExtension: "xopp", subdirectory: "Fixtures"))
        try FileManager.default.copyItem(at: source, to: xopp)
        let before = try Data(contentsOf: xopp)

        // An id that looks like a path must not leave the index folder.
        let store = InkIndexStore(directory: caches, notebookID: "../../notebooks/nb")
        try store.save(sample())

        XCTAssertEqual(store.fileURL.deletingLastPathComponent().standardizedFileURL.path, caches.standardizedFileURL.path)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: notebooks.path), ["nb.xopp"])
        XCTAssertEqual(try Data(contentsOf: xopp), before)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: caches.path), [store.fileURL.lastPathComponent])
    }

    func testSizePerFullPageIsWithinBudget() throws {
        // A dense page: 30 lines of 8 words, 3 readings each.
        let reading = "the price elasticity of demand is greater than"
        var index = InkIndex(engine: "vision-3", langs: ["en-US"])
        index.insert((0..<30).map { inkLine([reading, reading, reading], y: Double($0 * 25)) }, for: String(repeating: "a", count: 64))
        let store = InkIndexStore(directory: directory, notebookID: "big")
        try store.save(index)
        let bytes = try Data(contentsOf: store.fileURL).count
        print("FIND-TIMING sidecar densePage=\(bytes) bytes (30 lines)")
        // Far denser than a usual page (spec §8: 6 KB average).
        XCTAssertLessThan(bytes, 20_000)
    }
}
