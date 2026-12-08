import CoreGraphics
import Foundation
import ImageIO
import XCTest
import XoppCore
import XoppLatex
import XoppRender
import KallioKit

@testable import XoppKallio

/// Card 107. Writes the cross-platform `.kallio` conformance corpus, its `expected.json` files and the
/// reference renders into `KALLIO_CORPUS_OUT` (kallio-qa `specs/kallio-corpus`), and nothing else:
///
///     KALLIO_CORPUS_OUT="/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-corpus" \
///         "/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-107-gen \
///         scripts/test.sh --filter KallioCorpusGenerator
///
/// Everything is seeded: a SplitMix64 over a counter gives ids, etags and UUIDs that are unique and
/// random-looking but the same on every run, so two runs write the same bytes (the test checks the
/// `valid/` and `invalid/` trees against a second run). Dates are fixed and the generator string is
/// `"Kallio Notes corpus 1"`.
///
/// Files are written with `KallioKit` directly (`KallioZipWriter.writeNew`) so the notebook id, the page
/// ids, the etags and the layer/element ids are ours: `KallioNotebook.create` stamps random ones. Page
/// content comes from the real bridge where it can (`KallioSession.snapshot` + `KallioSaveJob.assemble`),
/// so what the corpus holds is what the iPad app writes; the huge benchmark pages are encoded directly so
/// a 60 MB notebook never has to exist as a model.
final class KallioCorpusGenerator: XCTestCase {
    func testWriteCorpus() throws {
        guard let path = ProcessInfo.processInfo.environment["KALLIO_CORPUS_OUT"], !path.isEmpty else {
            throw XCTSkip("set KALLIO_CORPUS_OUT to the folder to write the corpus into")
        }
        let out = URL(fileURLWithPath: path, isDirectory: true)
        try CorpusGenerator(out: out).run()
    }
}

// MARK: - Seeded determinism

/// SplitMix64, the shortest seeded generator that is good enough for fixture jitter.
struct CorpusRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A value in `0 ..< bound`.
    mutating func below(_ bound: Int) -> Int {
        guard bound > 0 else { return 0 }
        return Int(next() % UInt64(bound))
    }

    /// A value in `0 ..< 1`.
    mutating func unit() -> Double {
        Double(next() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    mutating func between(_ low: Double, _ high: Double) -> Double {
        low + (high - low) * unit()
    }
}

/// CRC-32 with the zlib polynomial: a notebook's seed is the CRC-32 of its file name.
func corpusSeed(_ name: String) -> UInt64 {
    var crc: UInt32 = 0xFFFF_FFFF
    for byte in Array(name.utf8) {
        crc ^= UInt32(byte)
        for _ in 0..<8 {
            crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
        }
    }
    return UInt64(~crc) &* 0x9E37_79B9_7F4A_7C15 | 1
}

/// Ids, etags and UUIDs from one seed. The counter steps through a bijection, so no two ids are equal.
final class SeededIDs {
    private var counter: UInt64

    init(seed: UInt64) {
        counter = seed
    }

    private static func mix(_ value: UInt64) -> UInt64 {
        var z = value &* 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    func next() -> UInt64 {
        counter &+= 0x9E37_79B9_7F4A_7C15
        let value = Self.mix(counter)
        return value == 0 ? 0x1111_1111_1111_1111 : value
    }

    func elementId() -> UInt64 {
        next()
    }

    /// 16 lowercase hex digits.
    func etag() -> String {
        String(format: "%016llx", next())
    }

    /// A version 4 UUID, lowercase, 8-4-4-4-12.
    func uuid() -> String {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(16)
        let high = next()
        let low = next()
        for index in 0..<8 {
            bytes.append(UInt8(truncatingIfNeeded: high >> UInt64(56 - index * 8)))
        }
        for index in 0..<8 {
            bytes.append(UInt8(truncatingIfNeeded: low >> UInt64(56 - index * 8)))
        }
        bytes[6] = (bytes[6] & 0x0F) | 0x40
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        let hex = Array(bytes.map { String(format: "%02x", $0) }.joined())
        func slice(_ from: Int, _ to: Int) -> String {
            String(hex[from..<to])
        }
        return "\(slice(0, 8))-\(slice(8, 12))-\(slice(12, 16))-\(slice(16, 20))-\(slice(20, 32))"
    }
}

// MARK: - Colours, paper and fixed manifest values

let corpusDate = "2026-12-08T00:00:00.000Z"
let corpusGenerator = "Kallio Notes corpus 1"

let corpusInk = Rgba(r: 0x1F, g: 0x2A, b: 0x44)
let corpusTeal = Rgba(r: 0x0F, g: 0x7C, b: 0x78)
let corpusPlum = Rgba(r: 0x7A, g: 0x3B, b: 0x8F)
let corpusAmber = Rgba(r: 0xF2, g: 0xB7, b: 0x05)
let corpusGreen = Rgba(r: 0x2E, g: 0x7D, b: 0x32)
let corpusRed = Rgba(r: 0xC0, g: 0x39, b: 0x2B)
let corpusCream = Rgba(r: 0xFF, g: 0xF8, b: 0xE7)

func corpusColor(_ color: Rgba) -> UInt32 {
    UInt32(color.r) << 24 | UInt32(color.g) << 16 | UInt32(color.b) << 8 | UInt32(color.a)
}

func corpusColorText(_ value: UInt32) -> String {
    String(format: "#%08x", value)
}

/// A page background as paper, in both the stored and the model form.
struct PaperSpec {
    var style: String = "plain"
    var color: Rgba = white
    var config: String = ""

    var stored: KBackground {
        KBackground(type: "paper", style: style, color: corpusColor(color), config: config)
    }

    var model: Background {
        .solid(color: color, style: style, config: config)
    }
}

struct CorpusError: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) {
        self.description = description
    }
}

// MARK: - Model page specs

struct ModelLayerSpec {
    var name: String? = nil
    var visible: Bool = true
    var elements: [Element]
}

struct ModelPageSpec {
    var width: Double
    var height: Double
    var paper: PaperSpec = PaperSpec()
    /// When set, the page's background is that page of the notebook's PDF instead of paper.
    var pdfPage: Int? = nil
    var layers: [ModelLayerSpec]
    var bookmark: String? = nil
}

/// One hand-built page: its manifest entry and the bytes of its entry.
struct HandPage {
    var id: String
    var width: Double
    var height: Double
    var background: KBackground
    var etag: String
    var bookmark: String? = nil
    var extra: [String: KJSON] = [:]
    var content: KPageContent

    var info: KPageInfo {
        KPageInfo(
            id: id,
            width: width,
            height: height,
            background: background,
            etag: etag,
            bookmark: bookmark.map { KBookmark(label: $0) },
            extra: extra
        )
    }
}

/// One built notebook: the entries to write, plus what `expected.json` and the renders need.
struct CorpusNotebook {
    var name: String
    var items: [KallioZipItem]
    var manifest: KallioManifest
    /// Per page, in page order.
    var layerCounts: [Int]
    var elementCounts: [Int]
    var pdf: Data?
    var pdfName: String?
    var note: String = ""
}

// MARK: - The generator

private final class CorpusGenerator {
    private let out: URL
    private let scratch: URL
    private let manager = FileManager.default

    init(out: URL) {
        self.out = out
        scratch = manager.temporaryDirectory
            .appendingPathComponent("kallio-corpus-" + UUID().uuidString, isDirectory: true)
    }

    deinit {
        try? manager.removeItem(at: scratch)
    }

    func run() throws {
        // Only these three folders belong to the generator (card 107).
        for name in ["valid", "invalid", "bench"] {
            try? manager.removeItem(at: out.appendingPathComponent(name))
        }
        try manager.createDirectory(at: out, withIntermediateDirectories: true)
        try manager.createDirectory(at: scratch, withIntermediateDirectories: true)

        try generate(into: out, includesBench: true)

        // Determinism: the small half of the corpus again, into a fresh folder, byte for byte.
        let again = scratch.appendingPathComponent("again", isDirectory: true)
        try generate(into: again, includesBench: false)
        try assertSameTree(again.appendingPathComponent("valid"), out.appendingPathComponent("valid"))
        try assertSameTree(again.appendingPathComponent("invalid"), out.appendingPathComponent("invalid"))
    }

    private func generate(into destination: URL, includesBench: Bool) throws {
        let builder = CorpusBuilder(out: destination, scratch: scratch)
        try builder.writeValid()
        try builder.writeInvalid()
        if includesBench {
            try builder.writeBench()
        }
        try builder.writeReadme()
    }

    /// Every file under `left` is under `right` too, with the same bytes, and neither has extras.
    private func assertSameTree(_ left: URL, _ right: URL) throws {
        let expected = try relativeFiles(under: left)
        let actual = try relativeFiles(under: right)
        XCTAssertEqual(expected.keys.sorted(), actual.keys.sorted(), "\(left.lastPathComponent): file list")
        for (path, data) in expected {
            guard let other = actual[path] else { continue }
            XCTAssertEqual(data.count, other.count, "\(path): size")
            XCTAssertEqual(data, other, "\(path): not byte-identical on a second run")
        }
    }

    private func relativeFiles(under root: URL) throws -> [String: Data] {
        var files: [String: Data] = [:]
        guard let walker = manager.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else {
            return files
        }
        for case let url as URL in walker {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey])
            guard values.isRegularFile == true else { continue }
            // The temporary folder is a symlink (/var → /private/var): compare resolved paths.
            let base = root.resolvingSymlinksInPath().path + "/"
            let full = url.resolvingSymlinksInPath().path
            let path = full.hasPrefix(base) ? String(full.dropFirst(base.count)) : full
            files[path] = try Data(contentsOf: url)
        }
        return files
    }
}

// MARK: - Builder

private final class CorpusBuilder {
    private let out: URL
    private let scratch: URL
    private let manager = FileManager.default

    /// What the README lists: the path, the byte count written and a one-line note.
    private var listed: [(path: String, size: Int, note: String)] = []
    private var invalidListed: [(path: String, size: Int, note: String)] = []

    /// Kept for the invalid files that are made out of a valid one.
    private var emptyItems: [KallioZipItem] = []
    private var papersItems: [KallioZipItem] = []
    private var appendedData = Data()

    private let mimetype = KallioZipItem(
        name: "mimetype", data: Data(kallioMimetype.utf8), method: .stored
    )

    init(out: URL, scratch: URL) {
        self.out = out
        self.scratch = scratch
    }

    // MARK: - valid/

    func writeValid() throws {
        try writeEmpty()
        try writePapers()
        try writeSizes()
        try writePenStyles()
        try writePressure()
        try writeHighlighter()
        try writeShapes()
        try writeText()
        try writeUnicode()
        try writeLatex()
        try writeImages()
        try writeLayers()
        try writePdf()
        try writeBookmarks()
        try writeWhiteboard()
        try writeDense()
        try writeBig()
        try writeForwardCompat()
        try writeAppended()
        try writeForeign()
    }

    private func writeEmpty() throws {
        let ids = SeededIDs(seed: corpusSeed("empty"))
        let notebook = try modelNotebook(
            name: "empty",
            title: "Empty",
            ids: ids,
            pages: [ModelPageSpec(
                width: a4Width, height: a4Height,
                layers: [ModelLayerSpec(elements: [])]
            )],
            note: "1 blank A4 page, plain white"
        )
        emptyItems = notebook.items
        try publish(notebook)
    }

    private func writePapers() throws {
        let ids = SeededIDs(seed: corpusSeed("papers"))
        let papers: [(style: String, color: Rgba, config: String)] = [
            ("plain", white, ""),
            ("ruled", corpusCream, ""),
            ("lined", white, ""),
            ("graph", white, "r1=14,lw=1.5"),
            ("dotted", white, ""),
            ("staves", white, ""),
            ("isograph", white, ""),
            ("isodotted", white, ""),
        ]
        var pages: [ModelPageSpec] = []
        for (index, paper) in papers.enumerated() {
            let y = a4Height * 0.45
            pages.append(ModelPageSpec(
                width: a4Width,
                height: a4Height,
                paper: PaperSpec(style: paper.style, color: paper.color, config: paper.config),
                layers: [ModelLayerSpec(elements: [
                    strokeElement(
                        [(64, y), (a4Width * 0.5, y - 40), (a4Width - 64, y + 26)],
                        color: index.isMultiple(of: 2) ? corpusInk : corpusPlum,
                        width: 3,
                        id: ids.elementId()
                    ),
                ])]
            ))
        }
        let notebook = try modelNotebook(
            name: "papers",
            title: "Papers",
            ids: ids,
            pages: pages,
            note: "8 A4 pages: plain, ruled (cream), lined, graph (r1=14,lw=1.5), dotted, staves, isograph, isodotted"
        )
        papersItems = notebook.items
        try publish(notebook)
    }

    private func writeSizes() throws {
        let ids = SeededIDs(seed: corpusSeed("sizes"))
        let sizes: [(width: Double, height: Double)] = [
            (612, 792),
            (a4Height, a4Width),
            (419.53, 595.28),
            (300, 300),
            (2000, 400),
        ]
        let pages = sizes.map { size -> ModelPageSpec in
            let y = size.height * 0.5
            return ModelPageSpec(
                width: size.width,
                height: size.height,
                layers: [ModelLayerSpec(elements: [
                    strokeElement(
                        [(size.width * 0.1, y), (size.width * 0.9, y - size.height * 0.12)],
                        color: corpusTeal,
                        width: 2.5,
                        id: ids.elementId()
                    ),
                ])]
            )
        }
        try publish(try modelNotebook(
            name: "sizes",
            title: "Sizes",
            ids: ids,
            pages: pages,
            note: "Letter portrait, A4 landscape, A5, 300 x 300 and a 2000 x 400 strip"
        ))
    }

    private func writePenStyles() throws {
        let ids = SeededIDs(seed: corpusSeed("pen-styles"))
        var elements: [Element] = []
        let colors: [Rgba] = [corpusInk, corpusTeal, corpusPlum, corpusAmber, corpusGreen, corpusRed]
        let widths: [Double] = [0.5, 2, 6]
        var y = 90.0
        for width in widths {
            for color in colors {
                elements.append(strokeElement(
                    [(56, y), (300, y + 6), (539, y)], color: color, width: width, id: ids.elementId()
                ))
                y += 26
            }
        }
        y += 12
        for cap in [CapStyle.round, CapStyle.butt, CapStyle.square] {
            elements.append(strokeElement(
                [(70, y), (240, y)], color: corpusPlum, width: 11, cap: cap, id: ids.elementId()
            ))
            y += 30
        }
        y += 12
        let patterns: [(String, [Double])] = [
            ("dash", [6, 3]),
            ("dashdot", [6, 3, 0.5, 3]),
            ("dot", [0.5, 3]),
            ("custom", [4, 2, 1, 2]),
        ]
        for pattern in patterns {
            elements.append(strokeElement(
                [(56, y), (539, y)], color: corpusInk, width: 2, dashes: pattern.1, id: ids.elementId()
            ))
            y += 28
        }
        try publish(try modelNotebook(
            name: "pen-styles",
            title: "Pen styles",
            ids: ids,
            pages: [ModelPageSpec(
                width: a4Width, height: a4Height,
                layers: [ModelLayerSpec(elements: elements)]
            )],
            note: "6 colours x 3 widths; round, butt and square caps; dash, dashdot, dot and a custom [4, 2, 1, 2]"
        ))
    }

    private func writePressure() throws {
        let ids = SeededIDs(seed: corpusSeed("pressure"))
        var random = CorpusRandom(seed: corpusSeed("pressure-jitter"))
        var elements: [Element] = []
        for index in 0..<10 {
            let y = 90.0 + Double(index) * 62
            let count = 24 + index * 6
            var points: [StrokePoint] = []
            points.reserveCapacity(count)
            for step in 0..<count {
                let t = Double(step) / Double(count - 1)
                let swell = 0.4 + (1 - t) * Double(index + 1) * 0.9 + sin(t * Double.pi * 4) * 0.6
                points.append(StrokePoint(
                    x: 60 + 470 * t,
                    y: y + sin(t * Double.pi * 3) * 9 + random.between(-0.4, 0.4),
                    z: step == count - 1 ? noPressure : max(0.2, swell)
                ))
            }
            elements.append(.stroke(Stroke(
                tool: index.isMultiple(of: 3) ? "highlighter" : "pen",
                color: index.isMultiple(of: 2) ? corpusInk : corpusTeal,
                width: 0.6 + Double(index) * 0.25,
                points: points,
                id: ids.elementId()
            )))
        }
        // A two-point pressure stroke: one width, and the last point has none.
        elements.append(.stroke(Stroke(
            tool: "pen",
            color: corpusRed,
            width: 1.4,
            points: [
                StrokePoint(x: 80, y: 760, z: 4.5),
                StrokePoint(x: 500, y: 770, z: noPressure),
            ],
            id: ids.elementId()
        )))
        try publish(try modelNotebook(
            name: "pressure",
            title: "Pressure",
            ids: ids,
            pages: [ModelPageSpec(
                width: a4Width, height: a4Height,
                layers: [ModelLayerSpec(elements: elements)]
            )],
            note: "10 strokes with a per-point width, and one 2-point pressure stroke"
        ))
    }

    private func writeHighlighter() throws {
        let ids = SeededIDs(seed: corpusSeed("highlighter"))
        let marker = Rgba(r: 0xF2, g: 0xB7, b: 0x05, a: 0x7F)
        let blueMarker = Rgba(r: 0x40, g: 0xA0, b: 0xFF, a: 0x7F)
        var elements: [Element] = [
            textElement("Highlighted words", x: 70, y: 118, size: 26, color: corpusInk, id: ids.elementId()),
            textElement("and a second line under the marker", x: 70, y: 168, size: 18,
                        color: corpusInk, id: ids.elementId()),
            strokeElement([(64, 140), (500, 140)], color: corpusInk, width: 2, id: ids.elementId()),
            strokeElement([(64, 190), (420, 190)], color: corpusTeal, width: 2, id: ids.elementId()),
        ]
        // Highlighter over the text and the ink.
        elements.append(strokeElement(
            [(60, 134), (510, 138)], tool: "highlighter", color: marker, width: 26,
            id: ids.elementId()
        ))
        elements.append(strokeElement(
            [(60, 186), (430, 189)], tool: "highlighter", color: blueMarker, width: 22,
            id: ids.elementId()
        ))
        // A closed highlighter outline with fill 128: the inside is tinted.
        elements.append(strokeElement(
            [(90, 280), (430, 286), (426, 420), (86, 414), (90, 280)],
            tool: "highlighter",
            color: marker,
            width: 3,
            fill: 128,
            id: ids.elementId()
        ))
        try publish(try modelNotebook(
            name: "highlighter",
            title: "Highlighter",
            ids: ids,
            pages: [ModelPageSpec(
                width: a4Width, height: a4Height,
                layers: [ModelLayerSpec(elements: elements)]
            )],
            note: "a highlighter over text and ink, and a highlighter rectangle with fill 128"
        ))
    }

    private func writeShapes() throws {
        let ids = SeededIDs(seed: corpusSeed("shapes"))
        let elements: [Element] = [
            strokeElement([(80, 120), (500, 160)], width: 2, shape: "line", id: ids.elementId()),
            strokeElement([(80, 230), (500, 200)], color: corpusTeal, shape: "arrow", id: ids.elementId()),
            strokeElement([(500, 280), (80, 310)], color: corpusPlum, shape: "darrow", id: ids.elementId()),
            strokeElement([(90, 360), (470, 380), (450, 520), (100, 500), (90, 360)],
                          color: corpusRed, fill: 64, shape: "poly", id: ids.elementId()),
            strokeElement([(90, 560), (470, 670)], color: corpusGreen, shape: "ellipse", id: ids.elementId()),
            strokeElement([(120, 700), (220, 760), (320, 700), (420, 770)],
                          color: corpusAmber, width: 2.5, shape: "curve", id: ids.elementId()),
            strokeElement([(120, 800), (470, 800)], width: 2, shape: "line", id: ids.elementId()),
        ]
        try publish(try modelNotebook(
            name: "shapes",
            title: "Shapes",
            ids: ids,
            pages: [ModelPageSpec(
                width: a4Width, height: a4Height,
                layers: [ModelLayerSpec(elements: elements)]
            )],
            note: "line, arrow, double arrow, rectangle, ellipse, polygon and curve hints; the polygon is filled"
        ))
    }

    private func writeText() throws {
        let ids = SeededIDs(seed: corpusSeed("text"))
        let turn = 12 * Double.pi / 180
        let elements: [Element] = [
            textElement("Left aligned, 12 pt", x: 64, y: 100, size: 12, id: ids.elementId()),
            textElement("Centred inside a wrap width of 200 points, so these words run onto two lines.",
                        x: 64, y: 150, size: 14, color: corpusTeal, wrap: 200, align: .center,
                        id: ids.elementId()),
            textElement("Right aligned inside 200 points.\nTwo lines here.",
                        x: 64, y: 260, size: 13, color: corpusPlum, wrap: 200, align: .right,
                        id: ids.elementId()),
            textElement("Justified words stretch so that both edges of the paragraph line up neatly, "
                        + "which needs a second line to show.",
                        x: 64, y: 380, size: 12, wrap: 260, justify: true, id: ids.elementId()),
            textElement("A link text box", x: 64, y: 500, size: 16,
                        color: Rgba(r: 0x1A, g: 0x56, b: 0xDB),
                        url: "https://example.com/notes", id: ids.elementId()),
            textElement("8 pt serif", x: 64, y: 560, size: 8, font: "Serif", id: ids.elementId()),
            textElement("36 pt", x: 64, y: 620, size: 36, font: "Serif", color: corpusRed,
                        id: ids.elementId()),
            textElement("Monospace 11 pt: let total = a + b", x: 64, y: 720, size: 11,
                        font: "Monospace", id: ids.elementId()),
            textElement("café π ≈ 3.14 && <b>", x: 330, y: 720, size: 12, color: corpusGreen,
                        id: ids.elementId()),
            textElement("Turned twelve degrees", x: 80, y: 780, size: 15,
                        matrix: Matrix(
                            xx: cos(turn), yx: sin(turn), xy: -sin(turn), yy: cos(turn),
                            x: 80, y: 780
                        ),
                        id: ids.elementId()),
        ]
        try publish(try modelNotebook(
            name: "text",
            title: "Text",
            ids: ids,
            pages: [ModelPageSpec(
                width: a4Width, height: a4Height,
                paper: PaperSpec(style: "lined"),
                layers: [ModelLayerSpec(elements: elements)]
            )],
            note: "left, centre and right, a wrap of 200, justified, a link with a URL, sizes 8 to 36, colours"
        ))
    }

    private func writeUnicode() throws {
        let ids = SeededIDs(seed: corpusSeed("unicode"))
        let elements: [Element] = [
            textElement("English: the quick brown fox", x: 64, y: 120, size: 16, id: ids.elementId()),
            textElement("中文：经济学笔记，需求与供给。", x: 64, y: 180, size: 18,
                        id: ids.elementId()),
            textElement("العربية: الطلب والعرض في السوق", x: 64, y: 250, size: 18,
                        color: corpusTeal, id: ids.elementId()),
            textElement("हिन्दी: मांग और आपूर्ति", x: 64, y: 320, size: 18,
                        color: corpusPlum, id: ids.elementId()),
            textElement("Emoji: 📚 ✏️ 🎉 🇸🇬", x: 64, y: 390, size: 22, id: ids.elementId()),
            textElement("Combining: e\u{0301} a\u{0308} n\u{0303} o\u{0308} — and precomposed é ä ñ ö",
                        x: 64, y: 460, size: 16, color: corpusGreen, id: ids.elementId()),
            textElement("左右中 Mixed 行", x: 64, y: 530, size: 16, wrap: 240, align: .center,
                        id: ids.elementId()),
        ]
        try publish(try modelNotebook(
            name: "unicode",
            title: "Unicode — 汉字 العربية हिन्दी 🎉",
            ids: ids,
            pages: [ModelPageSpec(
                width: a4Width, height: a4Height,
                layers: [ModelLayerSpec(elements: elements)]
            )],
            note: "text in English, Chinese, Arabic, Hindi, emoji and combining accents; the title has emoji"
        ))
    }

    private func writeLatex() throws {
        let ids = SeededIDs(seed: corpusSeed("latex"))
        let formulas: [(source: String, x: Double, y: Double)] = [
            ("v = u + at", 90, 90),
            ("\\frac{s}{t} = \\bar{v}", 90, 170),
            ("x = \\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}", 90, 250),
            ("\\begin{aligned} p &= mv \\\\ E_k &= \\frac{1}{2} m v^2 \\end{aligned}", 90, 400),
            ("F = G \\frac{m_1 m_2}{r^2}", 90, 570),
        ]
        var elements: [Element] = []
        for formula in formulas {
            elements.append(try latexElement(formula.source, x: formula.x, y: formula.y, ids: ids))
        }
        try publish(try modelNotebook(
            name: "latex",
            title: "Formulas",
            ids: ids,
            pages: [ModelPageSpec(
                width: a4Width, height: a4Height,
                layers: [ModelLayerSpec(elements: elements)]
            )],
            note: "5 formulas typeset by XoppLatex, one of them multi-line (aligned)"
        ))
    }

    private func writeImages() throws {
        let ids = SeededIDs(seed: corpusSeed("images"))
        let png = try photoPNG(seed: corpusSeed("images-png"))
        let jpeg = try photoJPEG(seed: corpusSeed("images-jpeg"))
        let turn = 15 * Double.pi / 180
        let elements: [Element] = [
            imageElement(png, matrix: Matrix(xx: 2, yx: 0, xy: 0, yy: 2, x: 40, y: 60),
                         id: ids.elementId()),
            imageElement(jpeg, matrix: Matrix(
                xx: 1.6 * cos(turn), yx: 1.6 * sin(turn),
                xy: -1.6 * sin(turn), yy: 1.6 * cos(turn),
                x: 300, y: 80
            ), id: ids.elementId()),
            // The same PNG, turned a quarter turn.
            imageElement(png, matrix: Matrix(xx: 0, yx: 1.5, xy: -1.5, yy: 0, x: 460, y: 300),
                         id: ids.elementId()),
            imageElement(png, frame: LegacyFrame(
                left: 60, top: 400, right: 300, bottom: 580,
                naturalWidth: 64, naturalHeight: 48
            ), id: ids.elementId()),
            imageElement(png, matrix: Matrix(xx: 1, yx: 0, xy: 0, yy: 1, x: 360, y: 460),
                         id: ids.elementId()),
        ]
        try publish(try modelNotebook(
            name: "images",
            title: "Images",
            ids: ids,
            pages: [ModelPageSpec(
                width: a4Width, height: a4Height,
                layers: [ModelLayerSpec(elements: elements)]
            )],
            note: "a PNG, a JPEG, a rotated matrix, a legacy frame, and the same PNG twice (two assets)"
        ))
    }

    private func writeLayers() throws {
        let ids = SeededIDs(seed: corpusSeed("layers"))
        let pages: [ModelPageSpec] = [ModelPageSpec(
            width: a4Width,
            height: a4Height,
            paper: PaperSpec(style: "graph"),
            layers: [
                ModelLayerSpec(name: "Ink", elements: [
                    strokeElement([(80, 120), (500, 150)], width: 2, id: ids.elementId()),
                ]),
                ModelLayerSpec(elements: [
                    strokeElement([(80, 240), (500, 260)], color: corpusTeal, width: 3,
                                  id: ids.elementId()),
                ]),
                // Hidden: kept and written back, not drawn and not exported.
                ModelLayerSpec(name: "Notes", visible: false, elements: [
                    textElement("Hidden notes are still saved", x: 90, y: 330, size: 14,
                                color: corpusPlum, id: ids.elementId()),
                ]),
                ModelLayerSpec(name: "Tape", elements: [
                    strokeElement([(200, 420), (420, 440)], tool: "highlighter",
                                  color: Rgba(r: 0xBD, g: 0xBD, b: 0xBD, a: 0xB0), width: 24,
                                  id: ids.elementId()),
                ]),
            ]
        )]
        try publish(try modelNotebook(
            name: "layers",
            title: "Layers",
            ids: ids,
            pages: pages,
            note: "4 layers: named, unnamed, a hidden one named Notes, and one named Tape"
        ))
    }

    private func writePdf() throws {
        let ids = SeededIDs(seed: corpusSeed("pdf"))
        let pdfName = "lecture.pdf"
        let bytes = lecturePDF()
        let key = KallioHash.sha256(bytes)
        let url = try writeScratch(bytes, "pdf/\(pdfName)")
        let sizes: [(Double, Double)] = [
            (a4Width, a4Height),
            (a4Width, a4Height),
            (a4Height, a4Width),
            (a4Width, a4Height),
        ]
        var pages: [ModelPageSpec] = []
        for (index, size) in sizes.enumerated() {
            var elements: [Element] = []
            if index == 0 || index == 2 {
                elements.append(strokeElement(
                    [(80, 120), (size.0 * 0.6, 200), (size.0 - 80, 260)],
                    color: corpusRed, width: 2.4, id: ids.elementId()
                ))
            }
            pages.append(ModelPageSpec(
                width: size.0, height: size.1, pdfPage: index,
                layers: [ModelLayerSpec(elements: elements)]
            ))
        }
        try publish(try modelNotebook(
            name: "pdf",
            title: "Lecture",
            ids: ids,
            pages: pages,
            pdf: (url: url, name: pdfName, key: key, size: bytes.count),
            note: "an embedded 4-page PDF (A4, one page landscape); ink on pages 1 and 3"
        ))
    }

    private func writeBookmarks() throws {
        let ids = SeededIDs(seed: corpusSeed("bookmarks"))
        let labels: [String?] = ["Intro", nil, nil, "", nil, "Chapter 3 — Végétaux"]
        let pages = labels.enumerated().map { index, label -> ModelPageSpec in
            ModelPageSpec(
                width: a4Width,
                height: a4Height,
                paper: PaperSpec(style: "lined"),
                layers: [ModelLayerSpec(elements: [
                    textElement("Page \(index + 1)", x: 72, y: 120, size: 22, id: ids.elementId()),
                ])],
                bookmark: label
            )
        }
        try publish(try modelNotebook(
            name: "bookmarks",
            title: "Bookmarks",
            ids: ids,
            pages: pages,
            note: "6 pages; bookmarks on 1 (Intro), 4 (empty label) and 6 (Chapter 3 — Végétaux)"
        ))
    }

    private func writeWhiteboard() throws {
        let ids = SeededIDs(seed: corpusSeed("whiteboard"))
        var random = CorpusRandom(seed: corpusSeed("whiteboard-ink"))
        var elements: [Element] = []
        // Ink spread over 3,000 x 2,000 points, so the saved page grows past its start size.
        for index in 0..<14 {
            let startX = random.between(180, 2600)
            let startY = random.between(180, 1500)
            let runX = random.between(140, 360)
            let runY = random.between(60, 240)
            var points: [StrokePoint] = []
            let count = 26
            for step in 0..<count {
                let t = Double(step) / Double(count - 1)
                points.append(StrokePoint(
                    x: startX + t * runX + sin(t * 6 + Double(index)) * 18,
                    y: startY + t * runY + cos(t * 5 + Double(index)) * 22,
                    z: noPressure
                ))
            }
            elements.append(.stroke(Stroke(
                tool: index.isMultiple(of: 5) ? "highlighter" : "pen",
                color: [corpusInk, corpusTeal, corpusPlum, corpusRed][index % 4],
                width: 1.6 + Double(index % 3),
                points: points,
                id: ids.elementId()
            )))
        }
        // The saved size comes from the ink, exactly as the app computes it on save.
        let board = Page(
            width: Whiteboard.startWidth,
            height: Whiteboard.startHeight,
            background: PaperSpec().model,
            layers: [Layer(name: Whiteboard.layerName, elements: elements,
                           node: XmlElement(name: "layer"), visible: true, id: ids.elementId())],
            node: XmlElement(name: "page"),
            id: ids.uuid()
        )
        let saved = Whiteboard.savedSize(board, measure: XoppWriter.boardTextMeasure)
        let notebook = try modelNotebook(
            name: "whiteboard",
            title: "Whiteboard",
            ids: ids,
            pages: [ModelPageSpec(
                width: saved.width,
                height: saved.height,
                layers: [ModelLayerSpec(name: Whiteboard.layerName, elements: elements)]
            )],
            manifestExtra: ["whiteboard": .bool(true)],
            note: "one page of ink over 3,000 x 2,000 pt, saved at its content size "
                + "(\(Int(saved.width)) x \(Int(saved.height)))"
        )
        XCTAssertEqual(notebook.manifest.pages[0].width, saved.width, accuracy: 0.001)
        try publish(notebook)
    }

    private func writeDense() throws {
        let ids = SeededIDs(seed: corpusSeed("dense"))
        var random = CorpusRandom(seed: corpusSeed("dense-ink"))
        let pageId = ids.uuid()
        let content = densePage(pageId: pageId, strokes: 5000, points: 100, ids: ids, random: &random)
        try publish(handNotebook(
            name: "dense",
            title: "Dense",
            notebookId: ids.uuid(),
            pages: [HandPage(
                id: pageId, width: a4Width, height: a4Height,
                background: PaperSpec().stored, etag: ids.etag(), content: content
            )],
            note: "1 page, 5,000 strokes x 100 points with pressure (the same content as bench-dense)"
        ), renders: [1])
    }

    private func writeBig() throws {
        let ids = SeededIDs(seed: corpusSeed("big-500"))
        var random = CorpusRandom(seed: corpusSeed("big-500-ink"))
        var pages: [HandPage] = []
        pages.reserveCapacity(500)
        for index in 0..<500 {
            let pageId = ids.uuid()
            var elements: [KElement] = []
            for _ in 0..<5 {
                elements.append(KElement(
                    id: ids.elementId(),
                    body: .stroke(squiggleStroke(random: &random, x: 60, y: 90 + Double(index % 20) * 30))
                ))
            }
            var bookmark: String?
            if index == 0 {
                bookmark = "Start"
            } else if index % 50 == 49 {
                bookmark = "Page \(index + 1)"
            }
            pages.append(HandPage(
                id: pageId,
                width: a4Width,
                height: a4Height,
                background: PaperSpec(style: "lined").stored,
                etag: ids.etag(),
                bookmark: bookmark,
                content: KPageContent(
                    pageId: pageId,
                    layers: [KLayer(id: ids.elementId(), name: "", hidden: false, elements: elements)]
                )
            ))
        }
        try publish(handNotebook(
            name: "big-500",
            title: "Five hundred pages",
            notebookId: ids.uuid(),
            pages: pages,
            note: "500 pages, 5 strokes each, a different etag on every page, a bookmark every 50 pages"
        ), renders: [1, 2])
    }

    private func writeForwardCompat() throws {
        let ids = SeededIDs(seed: corpusSeed("forward-compat"))
        let first = ids.uuid()
        let second = ids.uuid()
        let stroke = KStroke(
            color: corpusColor(corpusInk),
            width: 2000,
            points: [4000, 4000, 12000, 14000, 24000, 9000],
            // Field 111, wire type 0, value 42: a field this version does not know.
            unknown: Data([0xF8, 0x06, 0x2A])
        )
        let text = KText(
            text: "Unknown keys and fields survive an open and a save.",
            font: "Sans",
            size: 16,
            color: corpusColor(corpusInk),
            matrix: KMatrix(x: 72, y: 120)
        )
        let firstContent = KPageContent(pageId: first, layers: [KLayer(
            id: ids.elementId(),
            name: "Ink",
            hidden: false,
            elements: [
                KElement(id: ids.elementId(), body: .stroke(stroke)),
                // A body this version does not know: field 14, an empty message.
                KElement(id: ids.elementId(), body: .none, unknown: Data([0x72, 0x00])),
                KElement(id: ids.elementId(), body: .text(text)),
            ]
        )])
        let secondContent = KPageContent(
            pageId: second,
            layers: [KLayer(id: ids.elementId(), name: "", hidden: false, elements: [])]
        )
        var notebook = handNotebook(
            name: "forward-compat",
            title: "Future",
            notebookId: ids.uuid(),
            pages: [
                HandPage(
                    id: first, width: a4Width, height: a4Height,
                    background: PaperSpec(style: "lined").stored,
                    etag: ids.etag(),
                    extra: ["future": .object(["x": .number(1)])],
                    content: firstContent
                ),
                HandPage(
                    id: second, width: a4Width, height: a4Height,
                    background: KBackground(type: "hologram", extra: ["power": .number(9)]),
                    etag: ids.etag(),
                    content: secondContent
                ),
            ],
            extra: ["future": .object(["x": .number(1)])],
            minorVersion: 7,
            note: "unknown manifest and page keys, a hologram background, extensions/notes.txt, unknown stroke "
                + "field 111, an unknown element body (14), minorVersion 7, cache/find-ink.json"
        )
        // Unknown entries are kept as they are (spec §7).
        notebook.items.append(KallioZipItem(
            name: "extensions/notes.txt", data: Data("kept as found\n".utf8), method: .deflate
        ))
        notebook.items.append(KallioZipItem(
            name: "cache/find-ink.json",
            data: findInkCache(ids: ids, pageIds: [first, second]),
            method: .deflate
        ))
        try publish(notebook)
    }

    private func writeAppended() throws {
        // Ruled paper with ink, then three append saves: the file keeps dead bytes from replaced entries.
        let ids = SeededIDs(seed: corpusSeed("appended"))
        var random = CorpusRandom(seed: corpusSeed("appended-ink"))
        let pageId = ids.uuid()
        let layerId = ids.elementId()
        var elements: [KElement] = [
            KElement(
                id: ids.elementId(),
                body: .stroke(squiggleStroke(random: &random, x: 70, y: 120))
            ),
        ]
        var manifest = handManifest(
            title: "Appended",
            notebookId: ids.uuid(),
            pages: [KPageInfo(
                id: pageId, width: a4Width, height: a4Height,
                background: PaperSpec(style: "ruled").stored, etag: ids.etag()
            )]
        )
        func manifestItem() -> KallioZipItem {
            KallioZipItem(name: "manifest.json", data: manifest.serialized(), method: .deflate)
        }
        func pageItem() -> KallioZipItem {
            KallioZipItem(
                name: "pages/\(pageId).kpage",
                data: KallioPageCodec.encode(KPageContent(
                    pageId: pageId, layers: [KLayer(id: layerId, name: "", hidden: false, elements: elements)]
                )),
                method: .deflate
            )
        }
        let url = out.appendingPathComponent("valid/appended.kallio")
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var archive = try KallioZipWriter.writeNew([mimetype, manifestItem(), pageItem()], to: url)
        for save in 1...3 {
            elements.append(KElement(
                id: ids.elementId(),
                body: .stroke(squiggleStroke(random: &random, x: 70, y: 120 + Double(save) * 140))
            ))
            manifest.pages[0].etag = ids.etag()
            let changed = [manifestItem(), pageItem()]
            let order = kallioEntryOrder(manifest, names: archive.entries.map(\.name) + changed.map(\.name))
            archive = try KallioZipWriter.append(
                to: url, base: archive, changed: changed, removed: [], order: order
            )
        }
        XCTAssertGreaterThan(archive.deadBytes, 0, "three append saves leave dead bytes")
        appendedData = try Data(contentsOf: url)

        let layers = [KLayer(id: layerId, name: "", hidden: false, elements: elements)]
        let notebook = CorpusNotebook(
            name: "appended",
            items: [manifestItem(), pageItem()],
            manifest: manifest,
            layerCounts: [layers.count],
            elementCounts: [elements.count],
            pdf: nil,
            pdfName: nil,
            note: "ruled paper with ink after 3 append saves: the file holds dead bytes"
        )
        try writeExpected(notebook, renders: [1], to: expectedURL("appended"))
        try render(
            url: url, pdf: nil, pdfName: nil, indexes: [1],
            into: out.appendingPathComponent("valid/appended", isDirectory: true)
        )
        record("valid/appended", bytes: appendedData.count, note: notebook.note)
    }

    private func writeForeign() throws {
        // Imported from a `.xopp` that holds an element this app does not draw.
        let xml = """
        <?xml version="1.0" standalone="no"?>
        <xournal creator="Kallio Notes corpus" fileversion="4">
        <title>Foreign</title>
        <page width="595.275591" height="841.889764">
        <background type="solid" color="#ffffffff" style="lined"/>
        <layer>
        <stroke tool="pen" color="#1f2a44ff" width="2">80 120 300 160 520 140</stroke>
        <audio fn="x.mp3"/>
        </layer>
        </page>
        </xournal>

        """
        let document = try read(data: Data(xml.utf8))
        try publish(try modelNotebook(
            name: "foreign",
            title: "Foreign",
            ids: SeededIDs(seed: corpusSeed("foreign")),
            document: document,
            note: "imported from a .xopp with <audio fn=\"x.mp3\"/> in a layer: kept as Foreign, not drawn"
        ))
    }

    // MARK: - invalid/

    func writeInvalid() throws {
        let png = try photoPNG(seed: corpusSeed("not-zip"))
        try writeInvalidFile("not-zip", "not-kallio", [], bytes: png,
                             note: "a PNG renamed to .kallio")

        let wrongMimetype = try zipData(
            [KallioZipItem(name: "manifest.json", data: Data("{}".utf8), method: .deflate)],
            mimetype: KallioZipItem(name: "mimetype", data: Data("text/plain".utf8), method: .stored)
        )
        try writeInvalidFile("wrong-mimetype", "not-kallio", [], bytes: wrongMimetype,
                             note: "mimetype holds text/plain")

        XCTAssertFalse(emptyItems.isEmpty, "empty.kallio was not built")
        let empty = try zipData(emptyItems)
        try writeInvalidFile("no-eocd", "damaged", [], bytes: Data(empty.dropLast(30)),
                             note: "empty.kallio with its last 30 bytes cut; no earlier EOCD exists")

        XCTAssertFalse(appendedData.isEmpty, "appended.kallio was not built")
        var interrupted = appendedData
        interrupted.append(partialLocalEntry(seed: corpusSeed("interrupted-save")))
        try writeInvalidFile("interrupted-save", "recovered", [], bytes: interrupted,
                             extra: ["state": "appended"],
                             note: "appended.kallio plus 3,000 bytes of a partial entry, no EOCD")

        var badManifest = papersItems
        badManifest = try replacingInItems(badManifest, name: "manifest.json") { _ in
            KallioZipItem(name: "manifest.json", data: Data("{\"format\":\"kallio\"".utf8), method: .deflate)
        }
        try writeInvalidFile("bad-manifest", "damaged", [], bytes: try zipData(badManifest),
                             note: "manifest.json is cut short, and it is the only state")

        let newer = try replacingManifest(in: papersItems) { $0.version = 2 }
        try writeInvalidFile("newer-major", "too-new", [], bytes: try zipData(newer),
                             note: "manifest version 2")

        let requires = try replacingManifest(in: papersItems) { $0.requires = ["holograms"] }
        try writeInvalidFile("requires-unknown", "read-only", [], bytes: try zipData(requires),
                             note: "requires [\"holograms\"]")

        let papersManifest = try manifest(of: papersItems)
        // papers with page 3's entry removed from the directory.
        let third = papersManifest.pages[2].entryName
        try writeInvalidFile("missing-page", "page-damaged", [3],
                             bytes: try zipData(papersItems.filter { $0.name != third }),
                             note: "papers with pages/<page 3>.kpage missing")

        // papers with one byte of page 5's compressed data flipped.
        var corrupt = try zipData(papersItems)
        let fifth = papersManifest.pages[4]
        let offset = try dataOffset(of: fifth.entryName, in: corrupt)
        XCTAssertGreaterThan(offset, 0)
        corrupt[offset + 3] ^= 0xFF
        try writeInvalidFile("bad-page-crc", "page-damaged", [5], bytes: corrupt,
                             note: "papers with one byte of page 5's data flipped")

        // papers with page 2's entry claiming another page.
        var mismatch = papersItems
        mismatch = try replacingInItems(mismatch, name: papersManifest.pages[1].entryName) { item in
            var content = try KallioPageCodec.decode(item.data)
            content.pageId = "00000000-0000-4000-8000-000000000000"
            return KallioZipItem(name: item.name, data: KallioPageCodec.encode(content), method: .deflate)
        }
        try writeInvalidFile("page-id-mismatch", "page-damaged", [2], bytes: try zipData(mismatch),
                             note: "page 2's entry has another page_id")

        // Two manifest pages with the same id.
        let duplicate = try replacingManifest(in: papersItems) {
            $0.pages[1].id = $0.pages[0].id
        }
        try writeInvalidFile("duplicate-page-id", "damaged", [], bytes: try zipData(duplicate),
                             note: "two manifest pages with the same id")

        // An asset whose path leaves the folder.
        let badPath = try replacingManifest(in: papersItems) { manifest in
            let key = String(repeating: "ab", count: 32)
            manifest.assets[key] = KAsset(
                path: "assets/../x.pdf", type: "application/pdf", size: 4, name: "x.pdf"
            )
            manifest.pages[0].background = KBackground(type: "pdf", asset: key, page: 0)
        }
        try writeInvalidFile("bad-asset-path", "damaged", [], bytes: try zipData(badPath),
                             note: "an asset whose path is assets/../x.pdf")
    }

    // MARK: - bench/

    func writeBench() throws {
        try writeBench500()
        try writeBenchPdf()
        try writeBenchDense()
        try writeBenchImages()
    }

    private func writeBench500() throws {
        let ids = SeededIDs(seed: corpusSeed("bench-500"))
        var random = CorpusRandom(seed: corpusSeed("bench-500-ink"))
        var infos: [KPageInfo] = []
        infos.reserveCapacity(500)
        for index in 0..<500 {
            infos.append(KPageInfo(
                id: ids.uuid(),
                width: a4Width,
                height: a4Height,
                background: PaperSpec(style: index % 2 == 0 ? "lined" : "plain").stored,
                etag: ids.etag(),
                bookmark: index % 50 == 49 ? KBookmark(label: "Page \(index + 1)") : nil
            ))
        }
        let manifest = handManifest(title: "Benchmark 500", notebookId: ids.uuid(), pages: infos)
        var items: [KallioZipItem] = [
            KallioZipItem(name: "manifest.json", data: manifest.serialized(), method: .deflate),
        ]
        for (index, info) in infos.enumerated() {
            let dense = index % 5 == 4
            let content = densePage(
                pageId: info.id,
                strokes: dense ? 2000 : 40,
                points: dense ? 80 : 20,
                ids: ids,
                random: &random
            )
            items.append(KallioZipItem(
                name: info.entryName, data: KallioPageCodec.encode(content), method: .deflate
            ))
        }
        try writeBenchFile(
            "bench-500",
            items: items,
            note: "500 A4 pages; every 5th page is 2,000 strokes x 80 points with pressure and the rest 40 "
                + "strokes; a bookmark every 50 pages"
        )
    }

    private func writeBenchPdf() throws {
        let ids = SeededIDs(seed: corpusSeed("bench-pdf-300"))
        var random = CorpusRandom(seed: corpusSeed("bench-pdf-300-ink"))
        let pdfName = "vector.pdf"
        let bytes = benchmarkPDF(pages: 300)
        let key = KallioHash.sha256(bytes)
        var infos: [KPageInfo] = []
        var pages: [KallioZipItem] = []
        infos.reserveCapacity(300)
        pages.reserveCapacity(300)
        for index in 0..<300 {
            let id = ids.uuid()
            infos.append(KPageInfo(
                id: id,
                width: a4Width,
                height: a4Height,
                background: KBackground(type: "pdf", asset: key, page: index),
                etag: ids.etag()
            ))
            var elements: [KElement] = []
            for _ in 0..<10 {
                elements.append(KElement(
                    id: ids.elementId(),
                    body: .stroke(squiggleStroke(
                        random: &random, x: 70, y: 140 + Double(index % 30) * 20
                    ))
                ))
            }
            pages.append(KallioZipItem(
                name: "pages/\(id).kpage",
                data: KallioPageCodec.encode(KPageContent(
                    pageId: id,
                    layers: [KLayer(id: ids.elementId(), name: "", hidden: false, elements: elements)]
                )),
                method: .deflate
            ))
        }
        let manifest = handManifest(
            title: "Benchmark PDF 300",
            notebookId: ids.uuid(),
            pages: infos,
            assets: [key: KAsset(
                path: "assets/\(key).pdf", type: "application/pdf", size: bytes.count, name: pdfName
            )]
        )
        try writeBenchFile(
            "bench-pdf-300",
            items: [KallioZipItem(name: "manifest.json", data: manifest.serialized(), method: .deflate)]
                + pages
                + [KallioZipItem(name: "assets/\(key).pdf", data: bytes, method: .stored)],
            note: "a 300-page generated vector PDF (\(bytes.count / 1_048_576) MB) with 10 strokes on every page"
        )
    }

    private func writeBenchDense() throws {
        let ids = SeededIDs(seed: corpusSeed("bench-dense"))
        var random = CorpusRandom(seed: corpusSeed("bench-dense-ink"))
        let id = ids.uuid()
        let content = densePage(pageId: id, strokes: 5000, points: 100, ids: ids, random: &random)
        let manifest = handManifest(
            title: "Benchmark dense",
            notebookId: ids.uuid(),
            pages: [KPageInfo(
                id: id, width: a4Width, height: a4Height,
                background: PaperSpec().stored, etag: ids.etag()
            )]
        )
        try writeBenchFile("bench-dense", items: [
            KallioZipItem(name: "manifest.json", data: manifest.serialized(), method: .deflate),
            KallioZipItem(name: "pages/\(id).kpage", data: KallioPageCodec.encode(content), method: .deflate),
        ], note: "1 page, 5,000 strokes x 100 points (500,000 points), pressure")
    }

    private func writeBenchImages() throws {
        let ids = SeededIDs(seed: corpusSeed("bench-images"))
        var random = CorpusRandom(seed: corpusSeed("bench-images-photos"))
        let id = ids.uuid()
        var elements: [KElement] = []
        var assets: [String: KAsset] = [:]
        var assetItems: [KallioZipItem] = []
        for index in 0..<20 {
            let data = try photoJPEG(width: 2000, height: 1500, quality: 0.6, seed: random.next())
            let key = KallioHash.sha256(data)
            assets[key] = KAsset(path: "assets/\(key).jpg", type: "image/jpeg", size: data.count)
            assetItems.append(KallioZipItem(name: "assets/\(key).jpg", data: data, method: .stored))
            elements.append(KElement(
                id: ids.elementId(),
                body: .image(KImage(
                    asset: key,
                    matrix: KMatrix(
                        xx: 0.12, yy: 0.12,
                        x: 40 + Double(index % 4) * 132,
                        y: 40 + Double(index / 4) * 150
                    )
                ))
            ))
        }
        let formulas = [
            "v = u + at", "E = mc^2", "F = ma", "p = mv", "W = Fd",
            "\\frac{1}{2} m v^2", "\\sqrt{x^2 + y^2}", "a^2 + b^2 = c^2",
        ]
        for index in 0..<60 {
            let source = formulas[index % formulas.count]
            guard case .image(let raster) = LatexRenderer.render(source, color: corpusInk) else {
                throw CorpusError("XoppLatex could not render \(source)")
            }
            let key = KallioHash.sha256(raster.png)
            if assets[key] == nil {
                assets[key] = KAsset(path: "assets/\(key).png", type: "image/png", size: raster.png.count)
                assetItems.append(KallioZipItem(name: "assets/\(key).png", data: raster.png, method: .stored))
            }
            elements.append(KElement(
                id: ids.elementId(),
                body: .image(KImage(
                    asset: key,
                    matrix: KMatrix(
                        xx: raster.pointWidth / Double(raster.pixelWidth),
                        yy: raster.pointHeight / Double(raster.pixelHeight),
                        x: 40 + Double(index % 6) * 96,
                        y: 800 + Double(index / 6) * 44
                    ),
                    latex: source
                ))
            ))
        }
        let manifest = handManifest(
            title: "Benchmark images",
            notebookId: ids.uuid(),
            pages: [KPageInfo(
                id: id, width: 1800, height: 1300,
                background: PaperSpec().stored, etag: ids.etag()
            )],
            assets: assets
        )
        try writeBenchFile("bench-images", items: [
            KallioZipItem(name: "manifest.json", data: manifest.serialized(), method: .deflate),
            KallioZipItem(
                name: "pages/\(id).kpage",
                data: KallioPageCodec.encode(KPageContent(
                    pageId: id, layers: [KLayer(id: ids.elementId(), name: "", hidden: false, elements: elements)]
                )),
                method: .deflate
            ),
        ] + assetItems.sorted(by: { $0.name < $1.name }),
        note: "1 page, 20 photos of 2,000 x 1,500 JPEG and 60 LaTeX formulas")
    }

    // MARK: - README

    func writeReadme() throws {
        func table(_ rows: [(path: String, size: Int, note: String)], size: Bool) -> String {
            rows.map { row in
                size
                    ? "| `\(row.path).kallio` | \(formatBytes(row.size)) | \(row.note) |"
                    : "| `\(row.path).kallio` | \(row.note) |"
            }.joined(separator: "\n")
        }
        let valid = table(listed.filter { $0.path.hasPrefix("valid/") }, size: true)
        let invalid = table(invalidListed, size: false)
        let bench = table(listed.filter { $0.path.hasPrefix("bench/") }, size: true)
        let text = """
        # .kallio conformance corpus (v1)

        Generated by the iPad app's `KallioCorpusGenerator` (kallio-notes-ios, `Tests/XoppKallioTests`) from spec
        `../kallio-format.md` v1.0. Do not edit by hand; regenerate.

        ## Pass rules (every platform)
        1. Every `valid/*.kallio` opens; title, page count, page sizes, backgrounds, bookmarks, and layer/element counts per
           page equal `<name>.expected.json`.
        2. Open + save without edits gives a semantically equal file (spec §9 rule 2). `forward-compat` must keep every
           unknown key, field, entry and the unknown background.
        3. Render every page at 1 px per pt and compare with `<name>/page-<n>.png`: per-pixel max channel difference ≤ 48
           allowed on at most 1.5 % of pixels, and mean absolute difference ≤ 2.0 (0–255). Text boxes may differ more (fonts
           differ by platform): for `text`, `unicode` and `latex` the limits are 6 % and 4.0. Report the numbers.
        4. Every `invalid/*.kallio` gives the `reaction` in its `expected.json`, and the file's bytes are unchanged.
        5. Files your app writes pass `python3 ../kallio-tools/kallio.py check`.

        ## Files

        ### `valid/`
        Each file comes with `<name>.expected.json` and `<name>/page-<n>.png` reference renders, one pixel per page
        point. `big-500` and `dense` have renders for their first pages only.

        | File | Size | What it holds |
        |---|---|---|
        \(valid)

        ### `invalid/`
        Each file comes with `<name>.expected.json`: `{"reaction": ..., "pages": [...]}`, where `pages` lists the 1-based
        pages that must open as damaged ("This page is damaged") while every other page still works. `interrupted-save`
        also has `"state": "appended"`: the recovered state must be the `valid/appended` notebook.

        | File | How it is made | Reaction |
        |---|---|---|
        \(invalid)

        ### `bench/`
        The notebooks of `../performance-targets.md` "The benchmark notebooks". No renders, no `expected.json`.

        | File | Size | What it holds |
        |---|---|---|
        \(bench)
        """
        try Data((text + "\n").utf8).write(to: out.appendingPathComponent("README.md"))
        invalidListed.removeAll()
    }

    // MARK: - Writing files

    private func publish(_ notebook: CorpusNotebook, renders: [Int]? = nil) throws {
        let directory = out.appendingPathComponent("valid", isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(notebook.name).kallio")
        _ = try KallioZipWriter.writeNew([mimetype] + notebook.items, to: url)
        let count = notebook.manifest.pages.count
        let indexes = renders ?? Array(1...max(1, count))
        try writeExpected(notebook, renders: indexes, to: expectedURL(notebook.name))
        try render(
            url: url,
            pdf: notebook.pdf,
            pdfName: notebook.pdfName,
            indexes: indexes,
            into: directory.appendingPathComponent(notebook.name, isDirectory: true)
        )
        let size = (try manager.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        record("valid/\(notebook.name)", bytes: size, note: notebook.note)
    }

    private func writeBenchFile(_ name: String, items: [KallioZipItem], note: String) throws {
        let directory = out.appendingPathComponent("bench", isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(name).kallio")
        _ = try KallioZipWriter.writeNew([mimetype] + items, to: url)
        let size = (try manager.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        record("bench/\(name)", bytes: size, note: note)
    }

    private func writeInvalidFile(
        _ name: String,
        _ reaction: String,
        _ pages: [Int],
        bytes: Data,
        extra: [String: Any] = [:],
        note: String
    ) throws {
        let directory = out.appendingPathComponent("invalid", isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try bytes.write(to: directory.appendingPathComponent("\(name).kallio"))
        var object: [String: Any] = ["reaction": reaction, "pages": pages]
        for (key, value) in extra {
            object[key] = value
        }
        var data = try JSONSerialization.data(
            withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        data.append(0x0A)
        try data.write(to: directory.appendingPathComponent("\(name).expected.json"))
        invalidListed.append(("invalid/\(name)", bytes.count, "\(note) → `\(reaction)`"))
    }

    private func record(_ path: String, bytes: Int, note: String) {
        listed.append((path, bytes, note))
    }

    private func expectedURL(_ name: String) -> URL {
        out.appendingPathComponent("valid/\(name).expected.json")
    }

    private func writeExpected(_ notebook: CorpusNotebook, renders: [Int], to url: URL) throws {
        var pages: [[String: Any]] = []
        for (index, info) in notebook.manifest.pages.enumerated() {
            var page: [String: Any] = [
                "id": info.id,
                "width": info.width,
                "height": info.height,
                "background": backgroundJSON(info.background),
                "layers": index < notebook.layerCounts.count ? notebook.layerCounts[index] : 0,
                "elements": index < notebook.elementCounts.count ? notebook.elementCounts[index] : 0,
            ]
            page["bookmark"] = info.bookmark.map { $0.label as Any } ?? NSNull()
            pages.append(page)
        }
        let object: [String: Any] = [
            "title": notebook.manifest.title,
            "pageCount": notebook.manifest.pages.count,
            "pages": pages,
            "renders": renders.map { "page-\($0).png" },
        ]
        var data = try JSONSerialization.data(
            withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        data.append(0x0A)
        try data.write(to: url)
    }

    private func write(_ data: Data, _ url: URL) throws {
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    private func formatBytes(_ count: Int) -> String {
        if count >= 1_048_576 {
            return String(format: "%.1f MB", Double(count) / 1_048_576)
        }
        if count >= 1024 {
            return String(format: "%.1f KB", Double(count) / 1024)
        }
        return "\(count) B"
    }

    // MARK: - Rendering

    /// One pixel per page point, through the app's own renderer, from the file just written.
    private func render(url: URL, pdf: Data?, pdfName: String?, indexes: [Int], into folder: URL) throws {
        let notebook = try KallioNotebook.open(url)
        var handle: PdfDocumentHandle?
        if let pdf {
            let pdfURL = try writeScratch(pdf, "render/\(pdfName ?? "backdrop.pdf")")
            handle = try PdfDocumentHandle(url: pdfURL)
        }
        var bagFiles: [String: Data] = [:]
        if let pdf, let pdfName {
            bagFiles[pdfName] = pdf
        }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        for index in indexes {
            guard notebook.document.pages.indices.contains(index - 1) else {
                XCTFail("\(url.lastPathComponent): no page \(index)")
                continue
            }
            let page = notebook.document.pages[index - 1]
            page.load()
            XCTAssertNil(page.damage, "\(url.lastPathComponent) page \(index) is damaged")
            var paint: PdfPaint?
            if case .pdf(let pdfPage, _, _) = page.background, let handle {
                guard let backdrop = PdfBackdropRenderer.renderPage(handle, pageIndex: pdfPage, zoom: 1) else {
                    throw CorpusError("\(url.lastPathComponent): page \(index) backdrop did not render")
                }
                paint = PdfPaint(image: backdrop.image, placement: .page)
            }
            let width = max(1, Int(page.width.rounded()))
            let height = max(1, Int(page.height.rounded()))
            guard let canvas = BitmapContext(width: width, height: height) else {
                throw CorpusError("\(url.lastPathComponent): no bitmap for page \(index)")
            }
            PageRenderer.render(
                snapshot: PageSnapshot(page: page),
                region: CGRect(x: 0, y: 0, width: page.width, height: page.height),
                scale: 1,
                into: canvas,
                cache: ImageCache(),
                assets: PdfAssetBag(files: bagFiles, xoppName: nil),
                pdf: paint
            )
            guard let image = canvas.makeImage(), let png = pngData(image) else {
                throw CorpusError("\(url.lastPathComponent): page \(index) did not encode")
            }
            try png.write(to: folder.appendingPathComponent("page-\(index).png"))
        }
    }

    // MARK: - Notebook assembly (through the bridge)

    private func modelNotebook(
        name: String,
        title: String,
        ids: SeededIDs,
        pages: [ModelPageSpec],
        pdf: (url: URL, name: String, key: String, size: Int)? = nil,
        manifestExtra: [String: KJSON] = [:],
        note: String = ""
    ) throws -> CorpusNotebook {
        var modelPages: [Page] = []
        var infos: [KPageInfo] = []
        for spec in pages {
            let pageId = ids.uuid()
            var layers: [Layer] = []
            for layerSpec in spec.layers {
                layers.append(Layer(
                    name: layerSpec.name,
                    elements: layerSpec.elements,
                    node: XmlElement(name: "layer"),
                    visible: layerSpec.visible,
                    id: ids.elementId()
                ))
            }
            let background: Background
            let stored: KBackground
            if let pdfPage = spec.pdfPage, let pdf {
                background = .pdf(pageIndex: pdfPage, filename: pdf.name, domain: "absolute")
                stored = KBackground(type: "pdf", asset: pdf.key, page: pdfPage)
            } else {
                background = spec.paper.model
                stored = spec.paper.stored
            }
            modelPages.append(Page(
                width: spec.width,
                height: spec.height,
                background: background,
                layers: layers,
                node: XmlElement(name: "page"),
                id: pageId
            ))
            infos.append(KPageInfo(
                id: pageId,
                width: spec.width,
                height: spec.height,
                background: stored,
                etag: ids.etag(),
                bookmark: spec.bookmark.map { KBookmark(label: $0) }
            ))
        }
        let document = XoppDocument(
            creator: "Kallio Notes corpus",
            fileversion: 4,
            title: title,
            pages: modelPages,
            xml: XmlDocument(declaration: xoppDeclaration, root: XmlElement(name: "xournal"))
        )
        return try modelNotebook(
            name: name, title: title, ids: ids, document: document,
            pageInfos: infos, pdf: pdf, manifestExtra: manifestExtra, note: note
        )
    }

    /// An imported document: every page and every element gets an id from our seed, so two runs agree.
    private func modelNotebook(
        name: String,
        title: String,
        ids: SeededIDs,
        document: XoppDocument,
        note: String = ""
    ) throws -> CorpusNotebook {
        var infos: [KPageInfo] = []
        for page in document.pages {
            page.load()
            page.id = ids.uuid()
            for layer in page.layers {
                layer.id = ids.elementId()
                layer.elements = layer.elements.map { $0.withId(ids.elementId()) }
            }
            infos.append(KPageInfo(
                id: page.id,
                width: page.width,
                height: page.height,
                background: page.background.kallioStored,
                etag: ids.etag()
            ))
        }
        return try modelNotebook(
            name: name, title: title, ids: ids, document: document,
            pageInfos: infos, note: note
        )
    }

    private func modelNotebook(
        name: String,
        title: String,
        ids: SeededIDs,
        document: XoppDocument,
        pageInfos: [KPageInfo],
        pdf: (url: URL, name: String, key: String, size: Int)? = nil,
        manifestExtra: [String: KJSON] = [:],
        note: String = ""
    ) throws -> CorpusNotebook {
        let assets: [String: KAsset]
        var pdfAssetInfo: (key: String, url: URL, size: Int)?
        if let pdf {
            assets = [pdf.key: KAsset(
                path: "assets/\(pdf.key).pdf",
                type: "application/pdf",
                size: pdf.size,
                name: pdf.name
            )]
            pdfAssetInfo = (key: pdf.key, url: pdf.url, size: pdf.size)
        } else {
            assets = [:]
        }
        let manifest = handManifest(
            title: title,
            notebookId: ids.uuid(),
            pages: pageInfos,
            assets: assets,
            extra: manifestExtra
        )
        let session = KallioSession(source: KallioEntrySource(nil))
        var used = Set<UInt64>()
        var snapshots: [KallioSnapshotPage] = []
        snapshots.reserveCapacity(document.pages.count)
        for page in document.pages {
            let made = session.snapshot(page, used: &used)
            snapshots.append(reseeded(made.page, ids: ids))
        }
        let job = KallioSaveJob(
            manifest: manifest,
            pages: snapshots,
            unknowns: session.unknowns,
            pdf: pdfAssetInfo,
            cover: nil,
            retained: [],
            keepAllAssets: true,
            removed: []
        )
        let built = try job.assemble(base: nil, source: session.source, store: session.assets)
        var pdfBytes: Data?
        if let pdf {
            pdfBytes = try? Data(contentsOf: pdf.url)
        }
        return CorpusNotebook(
            name: name,
            items: built.items,
            manifest: built.manifest,
            layerCounts: snapshots.map { $0.layers.count },
            elementCounts: snapshots.map { page in page.layers.reduce(0) { $0 + $1.elements.count } },
            pdf: pdfBytes,
            pdfName: pdf?.name,
            note: note
        )
    }

    /// An element kept as its own bytes (a `Foreign`) gets a random id in the bridge: give it ours,
    /// so two runs write the same file.
    private func reseeded(_ page: KallioSnapshotPage, ids: SeededIDs) -> KallioSnapshotPage {
        var out = page
        for layerIndex in out.layers.indices {
            for elementIndex in out.layers[layerIndex].elements.indices {
                if case .ready(var element) = out.layers[layerIndex].elements[elementIndex] {
                    element.id = ids.elementId()
                    out.layers[layerIndex].elements[elementIndex] = .ready(element)
                }
            }
        }
        return out
    }

    // MARK: - Notebook assembly (hand built)

    private func handNotebook(
        name: String,
        title: String,
        notebookId: String,
        pages: [HandPage],
        extra: [String: KJSON] = [:],
        minorVersion: Int = 0,
        note: String = ""
    ) -> CorpusNotebook {
        let manifest = handManifest(
            title: title,
            notebookId: notebookId,
            pages: pages.map(\.info),
            extra: extra,
            minorVersion: minorVersion
        )
        var items: [KallioZipItem] = [
            KallioZipItem(name: "manifest.json", data: manifest.serialized(), method: .deflate),
        ]
        for page in pages {
            items.append(KallioZipItem(
                name: "pages/\(page.id).kpage",
                data: KallioPageCodec.encode(page.content),
                method: .deflate
            ))
        }
        return CorpusNotebook(
            name: name,
            items: items,
            manifest: manifest,
            layerCounts: pages.map { $0.content.layers.count },
            elementCounts: pages.map { page in page.content.layers.reduce(0) { $0 + $1.elements.count } },
            pdf: nil,
            pdfName: nil,
            note: note
        )
    }

    private func handManifest(
        title: String,
        notebookId: String,
        pages: [KPageInfo],
        assets: [String: KAsset] = [:],
        extra: [String: KJSON] = [:],
        minorVersion: Int = 0,
        requires: [String] = [],
        version: Int = 1
    ) -> KallioManifest {
        KallioManifest(
            version: version,
            minorVersion: minorVersion,
            requires: requires,
            id: notebookId,
            title: title,
            created: corpusDate,
            modified: corpusDate,
            generator: corpusGenerator,
            pages: pages,
            assets: assets,
            extra: extra
        )
    }

    // MARK: - Small helpers

    private func writeScratch(_ data: Data, _ relative: String) throws -> URL {
        let url = scratch.appendingPathComponent(relative)
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }

    /// The `mimetype` entry plus these entries, written to a scratch file and read back as bytes.
    private func zipData(_ items: [KallioZipItem], mimetype: KallioZipItem? = nil) throws -> Data {
        let url = try writeScratch(Data(), "zip/\(UUID().uuidString).kallio")
        do {
            _ = try KallioZipWriter.writeNew([mimetype ?? self.mimetype] + items, to: url)
        } catch KallioZipError.notKallio, KallioZipError.damaged {
            // `writeNew` renames the file into place, then re-opens it to check it. A deliberately invalid
            // file (wrong mimetype) fails that check; its bytes are already written, which is all we want.
            guard mimetype != nil else { throw KallioZipError.notKallio }
        }
        let data = try Data(contentsOf: url)
        try? manager.removeItem(at: url)
        return data
    }

    private func manifest(of items: [KallioZipItem]) throws -> KallioManifest {
        guard let item = items.first(where: { $0.name == "manifest.json" }) else {
            throw CorpusError("no manifest.json")
        }
        return try KallioManifest.parse(item.data)
    }

    private func replacingManifest(
        in items: [KallioZipItem],
        _ change: (inout KallioManifest) -> Void
    ) throws -> [KallioZipItem] {
        var manifest = try manifest(of: items)
        change(&manifest)
        return try replacingInItems(items, name: "manifest.json") { _ in
            KallioZipItem(name: "manifest.json", data: manifest.serialized(), method: .deflate)
        }
    }

    private func replacingInItems(
        _ items: [KallioZipItem],
        name: String,
        _ change: (KallioZipItem) throws -> KallioZipItem
    ) throws -> [KallioZipItem] {
        guard let index = items.firstIndex(where: { $0.name == name }) else {
            throw CorpusError("no entry \(name)")
        }
        var out = items
        out[index] = try change(items[index])
        return out
    }

    /// Where an entry's data starts, in a written file.
    private func dataOffset(of name: String, in data: Data) throws -> Int {
        let url = try writeScratch(data, "offset/\(UUID().uuidString).kallio")
        let archive = try KallioArchive.open(url)
        guard let entry = archive.entry(name) else { throw CorpusError("no entry \(name)") }
        let header = Int(entry.localHeaderOffset)
        let nameLength = Int(data[header + 26]) | Int(data[header + 27]) << 8
        let extraLength = Int(data[header + 28]) | Int(data[header + 29]) << 8
        return header + 30 + nameLength + extraLength
    }

    /// A local header and the first bytes of an entry whose save was interrupted: no EOCD follows.
    private func partialLocalEntry(seed: UInt64) -> Data {
        var random = CorpusRandom(seed: seed)
        let name = "pages/00000000-0000-4000-8000-000000000000.kpage"
        var bytes: [UInt8] = [0x50, 0x4B, 0x03, 0x04]
        bytes += [20, 0]                                  // version needed to extract
        bytes += [0x00, 0x08]                             // UTF-8 names
        bytes += [8, 0]                                   // Deflate
        bytes += [0, 0, 0x21, 0]                          // DOS time and date
        bytes += [0, 0, 0, 0]                             // CRC, never written
        bytes += [0, 0, 0, 0]                             // compressed size
        bytes += [0, 0, 0, 0]                             // uncompressed size
        bytes += [UInt8(name.utf8.count), 0]              // name length
        bytes += [0, 0]                                   // extra length
        bytes += Array(name.utf8)
        while bytes.count < 3000 {
            // No 0x50 anywhere, so the recovery scanner cannot see a stray EOCD signature.
            var byte = UInt8(truncatingIfNeeded: random.next() >> 56)
            if byte == 0x50 { byte = 0x51 }
            bytes.append(byte)
        }
        return Data(bytes.prefix(3000))
    }

    private func findInkCache(ids: SeededIDs, pageIds: [String]) -> Data {
        var pages: [String: KJSON] = [:]
        for (index, id) in pageIds.enumerated() {
            pages[id] = .object([
                "etag": .string(String(format: "%016llx", ids.next())),
                "data": .array([.object([
                    "box": .array([.number(40), .number(80), .number(400), .number(30)]),
                    "candidates": .array([.object([
                        "t": .string(index == 0 ? "future" : "hologram"),
                        "c": .number(0.93),
                    ])]),
                    "words": .array([.null]),
                ])]),
            ])
        }
        return KJSON.object([
            "cache": .string("find-ink"),
            "version": .number(1),
            "pages": .object(pages),
        ]).serialized()
    }

    // MARK: - Content helpers

    private func strokeElement(
        _ points: [(Double, Double)],
        tool: String = "pen",
        color: Rgba = corpusInk,
        width: Double = 2,
        fill: Int = -1,
        cap: CapStyle = .round,
        dashes: [Double] = [],
        shape: String? = nil,
        id: UInt64
    ) -> Element {
        .stroke(Stroke(
            tool: tool,
            color: color,
            width: width,
            points: points.map { StrokePoint(x: $0.0, y: $0.1, z: noPressure) },
            fill: fill,
            cap: cap,
            dashes: dashes,
            kshape: shape,
            id: id
        ))
    }

    private func textElement(
        _ text: String,
        x: Double,
        y: Double,
        size: Double = 12,
        font: String = "Sans",
        color: Rgba = corpusInk,
        wrap: Double? = nil,
        align: Align = .left,
        justify: Bool = false,
        url: String? = nil,
        matrix: Matrix? = nil,
        id: UInt64
    ) -> Element {
        .text(TextBox(
            kind: url == nil ? .text : .link,
            font: font,
            size: size,
            color: color,
            matrix: matrix ?? .translation(x: x, y: y),
            text: text,
            wrap: wrap,
            align: align,
            justify: justify,
            url: url,
            id: id
        ))
    }

    private func latexElement(_ source: String, x: Double, y: Double, ids: SeededIDs) throws -> Element {
        let raster: LatexRaster
        switch LatexRenderer.render(source, color: corpusInk) {
        case .failure(let message):
            throw CorpusError("XoppLatex could not render \(source): \(message)")
        case .image(let made):
            raster = made
        }
        return .image(ImageBox(
            kind: .teximage,
            matrix: Matrix(
                xx: raster.pointWidth / Double(raster.pixelWidth),
                yx: 0,
                xy: 0,
                yy: raster.pointHeight / Double(raster.pixelHeight),
                x: x,
                y: y
            ),
            legacy: nil,
            payload: PayloadRef(XmlText(raster.png.base64EncodedString())),
            latex: source,
            id: ids.elementId()
        ))
    }

    private func imageElement(
        _ data: Data,
        matrix: Matrix? = nil,
        frame: LegacyFrame? = nil,
        latex: String? = nil,
        id: UInt64
    ) -> Element {
        .image(ImageBox(
            kind: latex == nil ? .image : .teximage,
            matrix: matrix,
            legacy: frame,
            payload: PayloadRef(XmlText(data.base64EncodedString())),
            latex: latex,
            id: id
        ))
    }

    /// Thousands of squiggles, encoded straight to a page entry: a 60 MB notebook never holds a model.
    private func densePage(
        pageId: String,
        strokes: Int,
        points: Int,
        ids: SeededIDs,
        random: inout CorpusRandom
    ) -> KPageContent {
        var elements: [KElement] = []
        elements.reserveCapacity(strokes)
        let palette: [UInt32] = [
            corpusColor(corpusInk), corpusColor(corpusTeal),
            corpusColor(corpusPlum), corpusColor(corpusRed),
        ]
        for index in 0..<strokes {
            let startX = 24 + Double(index % 25) * 22 + random.between(-6, 6)
            let startY = 26 + Double((index / 25) % 40) * 20 + random.between(-5, 5)
            var xy: [Int32] = []
            var pressure: [Int32] = []
            xy.reserveCapacity(points * 2)
            pressure.reserveCapacity(points - 1)
            var x = startX
            var y = startY
            for step in 0..<points {
                if step > 0 {
                    let t = Double(step) / Double(points - 1)
                    x += random.between(0.4, 1.6)
                    y += sin(t * Double.pi * 2) * 1.1 + random.between(-0.5, 0.5)
                }
                xy.append(KallioQuant.centi(x))
                xy.append(KallioQuant.centi(y))
                if step < points - 1 {
                    pressure.append(KallioQuant.milli(0.5 + random.between(0, 3.4)))
                }
            }
            elements.append(KElement(
                id: ids.elementId(),
                body: .stroke(KStroke(
                    color: palette[index % palette.count],
                    width: 1600,
                    points: xy,
                    pressure: pressure
                ))
            ))
        }
        return KPageContent(
            pageId: pageId,
            layers: [KLayer(id: ids.elementId(), name: "", hidden: false, elements: elements)]
        )
    }

    /// A short pressure-free squiggle for the big and benchmark notebooks.
    private func squiggleStroke(random: inout CorpusRandom, x: Double, y: Double) -> KStroke {
        var xy: [Int32] = []
        var currentX = x + random.between(0, 40)
        var currentY = y + random.between(0, 12)
        for step in 0..<16 {
            if step > 0 {
                currentX += random.between(4, 12)
                currentY += random.between(-4, 5)
            }
            xy.append(KallioQuant.centi(currentX))
            xy.append(KallioQuant.centi(currentY))
        }
        let palette = [corpusColor(corpusInk), corpusColor(corpusTeal), corpusColor(corpusPlum)]
        return KStroke(color: palette[random.below(palette.count)], width: 2000, points: xy)
    }

    // MARK: - Pictures

    private func bitmap(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) throws -> CGImage {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            throw CorpusError("no bitmap context")
        }
        draw(context)
        guard let image = context.makeImage() else { throw CorpusError("no image") }
        return image
    }

    private func pngData(_ image: CGImage) -> Data? {
        encode(image, as: "public.png")
    }

    private func encode(_ image: CGImage, as type: String, quality: Double = 0.85) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, type as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// 64 x 48: flat blocks and a seeded speckle, so the bytes do not compress to nothing.
    private func photo(seed: UInt64) throws -> CGImage {
        var random = CorpusRandom(seed: seed)
        var speckle: [(Int, Int, UInt8)] = []
        for index in 0..<420 {
            speckle.append(((index * 37) % 64, (index * 29) % 48, UInt8((index * 53) % 200)))
            _ = random.next()
        }
        return try bitmap(64, 48) { context in
            context.setFillColor(red: 0.06, green: 0.49, blue: 0.47, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
            context.setFillColor(red: 0.95, green: 0.72, blue: 0.02, alpha: 1)
            context.fill(CGRect(x: 8, y: 8, width: 24, height: 32))
            context.setFillColor(red: 0.48, green: 0.23, blue: 0.56, alpha: 1)
            context.fill(CGRect(x: 36, y: 14, width: 20, height: 20))
            for spot in speckle {
                let shade = CGFloat(spot.2) / 255
                context.setFillColor(red: shade, green: 1 - shade, blue: 0.35, alpha: 1)
                context.fill(CGRect(x: spot.0, y: spot.1, width: 1, height: 1))
            }
        }
    }

    private func photoPNG(seed: UInt64) throws -> Data {
        guard let data = pngData(try photo(seed: seed)) else {
            throw CorpusError("no PNG")
        }
        return data
    }

    private func photoJPEG(seed: UInt64) throws -> Data {
        guard let data = encode(try photo(seed: seed), as: "public.jpeg") else {
            throw CorpusError("no JPEG")
        }
        return data
    }

    /// A 2,000 x 1,500 photo for the images benchmark: a banded gradient with seeded detail.
    private func photoJPEG(width: Int, height: Int, quality: Double, seed: UInt64) throws -> Data {
        var random = CorpusRandom(seed: seed)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let band = Double(y) / Double(height)
            for x in 0..<width {
                let index = (y * width + x) * 4
                let wave = sin(Double(x) * 0.01 + band * 6) * 0.5 + 0.5
                let noise = random.unit()
                pixels[index] = UInt8(clamping: Int(band * 180 + wave * 60 + noise * 12))
                pixels[index + 1] = UInt8(clamping: Int(wave * 150 + noise * 20 + 60))
                pixels[index + 2] = UInt8(clamping: Int((1 - band) * 160 + noise * 30))
                pixels[index + 3] = 255
            }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: width * 4,
                  space: space,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: true,
                  intent: .defaultIntent
              ),
              let data = encode(image, as: "public.jpeg", quality: quality)
        else {
            throw CorpusError("no JPEG")
        }
        return data
    }

    // MARK: - Generated PDFs

    private struct PDFPage {
        var width: Int
        var height: Int
        var content: String
    }

    /// Four pages of text and a diagram, one of them landscape, written by hand: Core Graphics PDF
    /// contexts stamp dates and document ids, so their bytes are not reproducible.
    private func lecturePDF() -> Data {
        var pages: [PDFPage] = []
        for index in 0..<4 {
            let landscape = index == 2
            let width = landscape ? 842 : 595
            let height = landscape ? 595 : 842
            var body = """
            0.86 0.92 0.98 rg 0 740 \(width - 10) 60 re f
            0.12 0.16 0.27 RG 2 w 60 700 m \(width - 60) 700 l S
            BT /F1 22 Tf 0.12 0.16 0.27 rg 60 748 Td (Lecture \(index + 1): waves) Tj ET
            BT /F1 12 Tf 0.20 0.24 0.35 rg 60 664 Td (A transverse wave carries energy, not matter.) Tj ET
            """
            for line in 0..<6 {
                let y = 620 - line * 22
                body += "\nBT /F1 11 Tf 0.20 0.24 0.35 rg 60 \(y) Td "
                    + "(Rule \(line + 1): displacement is measured from rest.) Tj ET"
            }
            body += "\n0.45 0.55 0.70 RG 1 w 80 380 m \(width - 80) 380 l 80 380 m 80 180 l S"
            body += "\n1.0 0.35 0.2 RG 2.5 w 80 340 m"
            var x = 80.0
            while x <= Double(width - 80) {
                body += " \(two(340 + 90 * sin((x - 80) / 70))) l"
                x += 20
            }
            body += " S\n0.1 0.1 0.1 rg 300 330 6 6 re f"
            if landscape {
                body += "\n0.9 0.9 0.95 rg 600 120 200 200 re f"
                body += "\n0.3 0.3 0.4 RG 2 w 650 160 m 790 280 l S"
            }
            pages.append(PDFPage(width: width, height: height, content: body))
        }
        return handPDF(pages)
    }

    /// A 300-page vector PDF of text and diagrams, about 40 MB, like the one in the performance targets.
    private func benchmarkPDF(pages count: Int) -> Data {
        var random = CorpusRandom(seed: 0x5EED_0BEE)
        var pages: [PDFPage] = []
        pages.reserveCapacity(count)
        for index in 0..<count {
            var body = """
            0.94 0.95 0.98 rg 0 760 595 82 re f
            BT /F1 20 Tf 0.10 0.13 0.20 rg 48 786 Td (Unit \(index + 1)) Tj ET
            BT /F1 10 Tf 0.25 0.28 0.34 rg 48 762 Td (Practice set: demand, supply and elasticity) Tj ET
            0.35 0.40 0.55 RG 1.2 w 48 700 m 547 700 l S
            """
            // A grid of real vector segments, so the page is not one big flat fill.
            for row in 0..<40 {
                let y = 680 - Double(row) * 15
                body += "\n0.80 0.83 0.88 RG 0.5 w 48 \(two(y)) m 547 \(two(y)) l S"
            }
            for column in 0..<36 {
                let x = 48 + Double(column) * 14
                body += "\n0.80 0.83 0.88 RG 0.5 w \(two(x)) 90 m \(two(x)) 680 l S"
            }
            body += "\n0.85 0.20 0.15 RG 2 w 48 400 m"
            var x = 48.0
            var y = 400.0
            for step in 0..<120 {
                x += 4 + random.between(0, 0.6)
                y += sin(Double(step) * 0.12) * 7 + random.between(-2.5, 2.5)
                body += " \(two(x)) \(two(y)) l"
            }
            body += " S"
            for marker in 0..<80 {
                let mx = 50 + Double(marker) * 6.2
                let my = 120 + Double((marker * 37) % 60) * 4
                body += "\n0.10 0.35 0.75 rg \(two(mx)) \(two(my)) 3 3 re f"
            }
            pages.append(PDFPage(width: 595, height: 842, content: body))
        }
        return handPDF(pages)
    }

    /// A PDF with a Helvetica font, one page object per page, and no dates or ids.
    private func handPDF(_ pages: [PDFPage]) -> Data {
        var objects: [String] = []
        objects.append("<< /Type /Catalog /Pages 2 0 R >>")
        let kids = (0..<pages.count).map { "\(4 + $0 * 2) 0 R" }.joined(separator: " ")
        objects.append("<< /Type /Pages /Kids [\(kids)] /Count \(pages.count) >>")
        objects.append("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
        for (index, page) in pages.enumerated() {
            objects.append(
                "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 \(page.width) \(page.height)] "
                    + "/Resources << /Font << /F1 3 0 R >> >> /Contents \(5 + index * 2) 0 R >>"
            )
            objects.append("<< /Length \(page.content.utf8.count) >>\nstream\n\(page.content)\nendstream")
        }
        var pdf = "%PDF-1.4\n"
        var offsets: [Int] = []
        for (index, body) in objects.enumerated() {
            offsets.append(pdf.utf8.count)
            pdf += "\(index + 1) 0 obj\n\(body)\nendobj\n"
        }
        let xref = pdf.utf8.count
        pdf += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for offset in offsets {
            pdf += String(format: "%010d 00000 n \n", offset)
        }
        pdf += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return Data(pdf.utf8)
    }

    private func two(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}

// MARK: - JSON for expected.json

func backgroundJSON(_ background: KBackground) -> [String: Any] {
    var object: [String: Any] = ["type": background.type]
    switch background.type {
    case "paper":
        object["style"] = background.style
        object["color"] = corpusColorText(background.color)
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

extension Background {
    /// The manifest background for a model background that has no asset.
    var kallioStored: KBackground {
        switch self {
        case .solid(let color, let style, let config):
            return KBackground(type: "paper", style: style, color: corpusColor(color), config: config)
        case .pdf(let index, let filename, _):
            return KBackground(type: "pdf", page: index, missing: filename)
        case .pixmap(let filename, _):
            return KBackground(type: "image", missing: filename ?? "")
        }
    }
}
