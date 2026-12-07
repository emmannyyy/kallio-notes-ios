import CoreGraphics
import Foundation
import XCTest
import XoppCore
@testable import XoppFind

/// A short pen stroke whose position makes it unique.
func inkStroke(
    _ offset: Double,
    tool: String = "pen",
    width: Double = 1.41,
    kshape: String? = nil
) -> Stroke {
    Stroke(
        tool: tool,
        color: black,
        width: width,
        points: [
            StrokePoint(x: 50 + offset, y: 80, z: noPressure),
            StrokePoint(x: 70 + offset, y: 100, z: noPressure),
        ],
        kshape: kshape
    )
}

func inkLayer(_ strokes: [Stroke], name: String? = nil, visible: Bool = true) -> Layer {
    Layer(name: name, elements: strokes.map { .stroke($0) }, node: XmlElement(name: "layer"), visible: visible)
}

func inkPage(_ layers: [Layer], width: Double = a4Width, height: Double = a4Height) -> Page {
    Page(
        width: width,
        height: height,
        background: .solid(color: white, style: "plain", config: ""),
        layers: layers,
        node: XmlElement(name: "page")
    )
}

func inkPage(_ strokes: [Stroke]) -> Page {
    inkPage([inkLayer(strokes)])
}

func handwritingDocument() throws -> XoppDocument {
    let url = try XCTUnwrap(Bundle.module.url(forResource: "handwriting", withExtension: "xopp", subdirectory: "Fixtures"))
    return try readXopp(Data(contentsOf: url))
}

func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("ink-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// A line with one box per word, words 40 pt apart, at height `y`.
func inkLine(_ readings: [String], y: Double = 100, wordBoxes: [InkBox?]? = nil) -> InkLine {
    let words = InkLine.words(of: readings[0])
    let boxes: [InkBox?] = wordBoxes ?? words.indices.map {
        InkBox(x: 50 + Double($0) * 40, y: y, width: 36, height: 20)
    }
    return InkLine(
        box: InkBox(x: 50, y: y, width: Double(words.count) * 40, height: 20),
        candidates: readings.map { InkCandidate(text: $0, confidence: 0.5) },
        wordBoxes: boxes
    )
}

/// Time that moves only when the test says so.
final class FakeInkScheduler: InkScheduler {
    private struct Task {
        let id: Int
        let due: TimeInterval
        let work: () -> Void
    }

    private(set) var now: TimeInterval = 1000
    private var tasks: [Task] = []
    private var nextID = 0

    func schedule(after delay: TimeInterval, _ work: @escaping () -> Void) -> () -> Void {
        nextID += 1
        let id = nextID
        tasks.append(Task(id: id, due: now + delay, work: work))
        return { [weak self] in self?.tasks.removeAll { $0.id == id } }
    }

    func advance(_ seconds: TimeInterval) {
        let end = now + seconds
        while let task = tasks.filter({ $0.due <= end + 1e-9 }).min(by: { ($0.due, $0.id) < ($1.due, $1.id) }) {
            tasks.removeAll { $0.id == task.id }
            now = max(now, task.due)
            task.work()
        }
        now = end
    }
}

/// Records what it was asked to read. A "line" names the page by where its ink starts.
final class FakeInkRecognizer: InkRecognizer, @unchecked Sendable {
    struct Failure: Error {}

    let engine: String
    let languages: [String]
    private let lock = NSLock()
    private var count = 0
    var fails = false

    init(engine: String = "fake-1", languages: [String] = ["en-US"]) {
        self.engine = engine
        self.languages = languages
    }

    var calls: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func recognize(_ raster: InkRaster) throws -> [InkLine] {
        lock.lock()
        count += 1
        lock.unlock()
        XCTAssertFalse(Thread.isMainThread, "recognition must never run on the main thread")
        if fails { throw Failure() }
        return [inkLine(["fake words"])]
    }
}
