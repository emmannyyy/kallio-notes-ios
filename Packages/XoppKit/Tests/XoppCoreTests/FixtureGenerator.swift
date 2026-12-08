import CoreGraphics
import Foundation
import ImageIO
import XCTest
@testable import XoppCore
import XoppRender

/// Writes the test notebooks in `Tests/Fixtures/kallio`, their reference renders and goldens, and
/// the app's sample notebook. All content here is made up for Kallio Notes.
///
/// Does nothing unless `XOPP_REGEN_FIXTURES=1`:
///
///     XOPP_REGEN_FIXTURES=1 swift test --package-path Packages/XoppKit --filter FixtureGenerator
///
/// Most notebooks are built with the model and saved by `XoppWriter`. The forms the writer does
/// not produce (fileversion 5 matrices, relative paths) are written as literal XML.
/// Layer visibility is not part of the file format, so no fixture has a hidden layer.
/// Reference renders (`<id>/ref`) are the app's own page renderer at one pixel per point, which
/// is what `FixtureRenderTests` compares with.
final class FixtureGenerator: XCTestCase {
    func testRegenerateFixtures() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["XOPP_REGEN_FIXTURES"] == "1",
            "set XOPP_REGEN_FIXTURES=1 to rewrite the fixtures"
        )
        let fixtures: [(id: String, bytes: Data, sidecars: [String: Data])] = [
            ("strokes", try write(try strokesDocument()), [:]),
            ("layers", try write(try layersDocument()), [:]),
            ("pages", try write(try pagesDocument()), [
                "doc.xopp.bg.pdf": handoutPDF(),
                "doc.xopp.swatch.png": try swatchPNG(),
            ]),
            ("text-v4", try write(try textDocument()), [:]),
            ("text-v5", try encodeXopp(Data(textV5XML.utf8)), [:]),
            ("images-v4", try write(try imageDocument()), [:]),
            ("images-v5", try encodeXopp(Data(try imagesV5XML().utf8)), [:]),
            ("latex-v4", try write(try latexDocument()), [:]),
            ("latex-v5", try encodeXopp(Data(latexV5XML().utf8)), [:]),
            ("latex-multiline", try write(try multilineLatexDocument()), [:]),
            ("links", try encodeXopp(Data(linksXML.utf8)), [:]),
            ("relative-paths", try encodeXopp(Data(try relativePathsXML().utf8)), [
                "assets/tile.png": try tilePNG(),
            ]),
        ]

        let kallio = testsRoot.appendingPathComponent("Fixtures/kallio")
        let goldens = testsRoot.appendingPathComponent("Fixtures/goldens")
        let expected = goldens.appendingPathComponent("expected")
        try? FileManager.default.removeItem(at: expected)
        var entries: [[String: Any]] = []
        for fixture in fixtures.sorted(by: { $0.id < $1.id }) {
            let folder = kallio.appendingPathComponent(fixture.id)
            try save(fixture.bytes, folder.appendingPathComponent("doc.xopp"))
            for (name, data) in fixture.sidecars {
                try save(data, folder.appendingPathComponent(name))
            }
            let document = try readXopp(fixture.bytes)
            try renderReferences(document, in: folder, sidecars: fixture.sidecars)
            try save(serializeXml(document.xml), expected.appendingPathComponent("\(fixture.id).xml"))
            entries.append(goldenEntry(fixture.id, document))
        }
        try saveJSON(["fixtures": entries], goldens.appendingPathComponent("m2a.json"))
        try saveJSON(try editMetadata(fixtureCount: entries.count), goldens.appendingPathComponent("m2b.json"))

        let sample = repoRoot.appendingPathComponent("App/Resources/Sample/doc.xopp")
        try save(try write(try sampleDocument()), sample)
    }

    // MARK: - Paths and output

    private var testsRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    /// `Tests` → `XoppKit` → `Packages` → the repository.
    private var repoRoot: URL {
        testsRoot.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func save(_ data: Data, _ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url)
    }

    private func saveJSON(_ object: [String: Any], _ url: URL) throws {
        var data = try JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        data.append(0x0A)
        try save(data, url)
    }

    // MARK: - Reference renders

    /// `ref/p.png`, or `ref/p-1.png` onwards for a notebook of several pages.
    private func renderReferences(_ document: XoppDocument, in folder: URL, sidecars: [String: Data]) throws {
        let ref = folder.appendingPathComponent("ref")
        try? FileManager.default.removeItem(at: ref)
        for (index, page) in document.pages.enumerated() {
            var pdf: PdfPaint?
            if case .pdf(let pageIndex, let filename, let domain) = page.background,
               let url = PdfLookup.fileURL(
                   beside: folder.appendingPathComponent("doc.xopp"),
                   filename: filename,
                   domain: domain
               ) {
                let handle = try PdfDocumentHandle(url: url)
                let backdrop = try XCTUnwrap(PdfBackdropRenderer.renderPage(handle, pageIndex: pageIndex, zoom: 1))
                pdf = PdfPaint(image: backdrop.image, placement: .page)
            }
            let canvas = try XCTUnwrap(BitmapContext(
                width: max(1, Int(page.width.rounded())),
                height: max(1, Int(page.height.rounded()))
            ))
            PageRenderer.render(
                snapshot: PageSnapshot(page: page),
                region: CGRect(x: 0, y: 0, width: page.width, height: page.height),
                scale: 1,
                into: canvas,
                cache: ImageCache(),
                assets: PdfAssetBag(files: sidecars, xoppName: "doc.xopp"),
                pdf: pdf
            )
            let name = document.pages.count == 1 ? "p.png" : "p-\(index + 1).png"
            let png = try encode(try XCTUnwrap(canvas.makeImage()), as: "public.png")
            try save(png, ref.appendingPathComponent(name))
        }
    }

    // MARK: - Goldens

    private func goldenEntry(_ id: String, _ document: XoppDocument) -> [String: Any] {
        var elements = ["stroke": 0, "text": 0, "link": 0, "image": 0, "teximage": 0, "unknown": 0]
        var backgrounds = ["solid": 0, "pdf": 0, "pixmap": 0]
        var layers = 0
        for page in document.pages {
            layers += page.layers.count
            for layer in page.layers {
                for element in layer.elements { elements[element.kind, default: 0] += 1 }
            }
            switch page.background {
            case .solid: backgrounds["solid", default: 0] += 1
            case .pdf: backgrounds["pdf", default: 0] += 1
            case .pixmap: backgrounds["pixmap", default: 0] += 1
            }
        }
        return [
            "id": id,
            "pages": document.pages.count,
            "layers": layers,
            "fileversion": document.fileversion,
            "elements": elements,
            "backgrounds": backgrounds,
            "signature": jsonObject(modelSignature(document)),
        ]
    }

    private func jsonObject(_ value: JSONValue) -> Any {
        switch value {
        case .null: return NSNull()
        case .bool(let flag): return flag
        case .number(let number): return number
        case .string(let text): return text
        case .array(let list): return list.map(jsonObject)
        case .object(let fields): return fields.mapValues(jsonObject)
        }
    }

    /// Where an edit lands in the frozen documents of `goldens/edits`, as `DocumentEditTests` reads it.
    private func editMetadata(fixtureCount: Int) throws -> [String: Any] {
        func before(_ name: String) throws -> XoppDocument {
            let url = testsRoot.appendingPathComponent("Fixtures/goldens/edits/\(name).xml")
            return try model(from: try parseXml(Data(contentsOf: url)))
        }

        let between = try before("insert-between-before")
        let contentIndex = 1
        let stroke = sampleHistoryStroke()
        applyEdit(between, Edit(
            pageIndex: 0,
            layerIndex: 0,
            index: contentIndex,
            removed: [],
            inserted: [Piece(model: .stroke(stroke), node: strokeToNode(stroke))]
        ))
        let childIndex = contentChildIndex(between.pages[0].layers[0], contentIndex)

        let replaced = try before("replace-text-before")
        guard case .text(let box) = replaced.pages[0].layers[0].elements[0] else {
            throw XoppFormatError("replace-text-before has no text")
        }
        let (x, y) = (30.0, 40.0)
        let moved = TextBox(
            kind: box.kind,
            font: box.font,
            size: box.size,
            color: box.color,
            matrix: .translation(x: x, y: y),
            text: box.text
        )
        return [
            "fixtures": fixtureCount,
            "insertBetween": ["contentIndex": contentIndex, "childIndex": childIndex],
            "replaceText": [
                "elementIndex": 0,
                "x": x,
                "y": y,
                "attributeOrder": textToNode(moved).attrs.map(\.name),
            ],
            "removeText": ["elementIndex": 0],
        ]
    }

    // MARK: - Building with the model

    /// A page with one background and empty layers, named or not.
    private func page(
        _ width: Double,
        _ height: Double,
        background: [(String, String)],
        layers: [String?] = [nil]
    ) throws -> Page {
        var children: [XmlNode] = [
            .text(XmlText("\n")),
            .element(XmlElement(name: "background", attrs: background.map { XmlAttr(name: $0.0, value: $0.1) })),
        ]
        for name in layers {
            children.append(.text(XmlText("\n")))
            let attrs = name.map { [XmlAttr(name: "name", value: $0)] } ?? []
            children.append(.element(XmlElement(name: "layer", attrs: attrs)))
        }
        children.append(.text(XmlText("\n")))
        let node = XmlElement(
            name: "page",
            attrs: [
                XmlAttr(name: "width", value: formatXoppNumber(width)),
                XmlAttr(name: "height", value: formatXoppNumber(height)),
            ],
            children: children
        )
        return try parsePage(node)
    }

    private func solid(_ style: String, _ color: String = "#ffffffff") -> [(String, String)] {
        [("type", "solid"), ("color", color), ("style", style)]
    }

    /// A new notebook holding exactly `pages`.
    private func notebook(_ pages: [Page]) throws -> XoppDocument {
        let document = blankDocument(style: .plain)
        _ = appendPages(document, pages)
        _ = deletePage(document, 0)
        return document
    }

    private func add(_ document: XoppDocument, _ elements: [Element], page: Int = 0, layer: Int = 0) throws {
        _ = try insertElements(document, pageIndex: page, elements: elements, preferredLayer: layer)
    }

    private func line(
        _ tool: String,
        _ color: Rgba,
        _ width: Double,
        _ coords: [(Double, Double)],
        fill: Int = -1,
        cap: CapStyle = .round,
        dashes: [Double] = [],
        ts: String? = nil,
        fn: String? = nil
    ) -> Element {
        .stroke(Stroke(
            tool: tool,
            color: color,
            width: width,
            points: coords.map { StrokePoint(x: $0.0, y: $0.1, z: noPressure) },
            fill: fill,
            cap: cap,
            dashes: dashes,
            fn: fn,
            ts: ts
        ))
    }

    private func text(
        _ string: String,
        _ x: Double,
        _ y: Double,
        font: String = "Sans",
        size: Double = 12,
        color: Rgba = ink,
        matrix: Matrix? = nil,
        wrap: Double? = nil,
        align: Align = .left,
        justify: Bool = false
    ) -> Element {
        .text(TextBox(
            kind: .text,
            font: font,
            size: size,
            color: color,
            matrix: matrix ?? .translation(x: x, y: y),
            text: string,
            wrap: wrap,
            align: align,
            justify: justify
        ))
    }

    // MARK: - Notebooks

    private func strokesDocument() throws -> XoppDocument {
        let document = try notebook([try page(420, 520, background: solid("plain"))])
        let wave: [(Double, Double)] = (0...16).map { (index: Int) -> (Double, Double) in
            let t = Double(index)
            let x: Double = 40 + t * 18
            let y: Double = 60 + 14 * sin(t * 0.7)
            return (x, y)
        }
        let pressure = (0...12).map { index -> StrokePoint in
            let t = Double(index) / 12
            let swell: Double = 0.6 + 3.4 * sin(t * Double.pi)
            let x: Double = 40 + 300 * t
            let y: Double = 110 + 18 * sin(t * 5)
            return StrokePoint(x: x, y: y, z: index == 12 ? noPressure : swell)
        }
        var elements: [Element] = [
            line("pen", ink, 1.6, wave),
            .stroke(Stroke(tool: "pen", color: teal, width: 2.4, points: pressure)),
            line("highlighter", amber, 14, [(44, 150), (190, 153), (336, 148)]),
            line("pen", ink, 2, [(40, 180), (340, 180)], dashes: [6, 3]),
            line("pen", ink, 2, [(40, 196), (340, 196)], dashes: [0.5, 3]),
            line("pen", ink, 2, [(40, 212), (340, 212)], dashes: [6, 3, 0.5, 3]),
            line("pen", teal, 2, [(40, 228), (340, 228)], dashes: [11, 4, 2, 4]),
            line("pen", plum, 9, [(50, 256), (130, 256)], cap: .round),
            line("pen", plum, 9, [(160, 256), (240, 256)], cap: .butt),
            line("pen", plum, 9, [(270, 256), (350, 256)], cap: .square),
            line("pen", teal, 1.8, [(60, 290), (130, 360), (40, 355), (60, 290)], fill: 96),
            line("highlighter", amber, 3, [(160, 292), (250, 296), (232, 352), (166, 344), (160, 292)], fill: 140),
            line("eraser", white, 11, [(70, 52), (96, 70)]),
            line("pen", ink, 1.2, [(280, 300), (352, 348)], ts: "2500", fn: "lesson.m4a"),
        ]
        elements.append(.stroke(shapeStroke(.rect, Pt(x: 44, y: 386), Pt(x: 124, y: 436), ink, 1.5)))
        elements.append(.stroke(shapeStroke(.ellipse, Pt(x: 150, y: 386), Pt(x: 246, y: 446), teal, 1.5, 80)))
        elements.append(.stroke(shapeStroke(.arrow, Pt(x: 268, y: 442), Pt(x: 366, y: 392), plum, 2)))
        elements.append(.stroke(shapeStroke(.line, Pt(x: 44, y: 476), Pt(x: 360, y: 488), ink, 1, dashes: [6, 3])))
        try add(document, elements)
        return document
    }

    private func layersDocument() throws -> XoppDocument {
        let document = try notebook([
            try page(360, 300, background: solid("graph"), layers: ["Axes", "Curve", nil, "Remarks & <ticks>"]),
        ])
        try add(document, [
            line("pen", ink, 1.8, [(50, 40), (50, 240), (320, 240)]),
            text("price", 18, 20, size: 11),
        ], layer: 0)
        let curve: [(Double, Double)] = (0...20).map { (index: Int) -> (Double, Double) in
            let x: Double = 60 + Double(index) * 12
            let y: Double = 220 - Double(index * index) * 0.4
            return (x, y)
        }
        try add(document, [line("pen", plum, 2.2, curve)], layer: 1)
        try add(document, [
            line("highlighter", amber, 12, [(150, 190), (230, 150)]),
            text("turning point", 190, 196, font: "Serif", size: 14, color: teal),
        ], layer: 3)
        return document
    }

    private func pagesDocument() throws -> XoppDocument {
        let sheets: [(name: String, width: Double, height: Double, background: [(String, String)])] = [
            ("plain", 595.275591, 841.889764, solid("plain")),
            ("ruled", 420, 595, solid("ruled", "#fffbe6ff")),
            ("lined", 612, 792, solid("lined")),
            ("graph", 640, 480, solid("graph") + [("config", "m1=40,rm=1")]),
            ("dotted", 400, 400, solid("dotted", "#eef7f4ff")),
            ("staves", 500, 700, solid("staves")),
            ("isodotted", 520, 360, solid("isodotted")),
            ("isograph", 360, 520, solid("isograph")),
            ("pdf", 300, 200, [("type", "pdf"), ("domain", "attach"), ("filename", "bg.pdf"), ("pageno", "1")]),
            ("pixmap", 320, 240, [("type", "pixmap"), ("domain", "attach"), ("filename", "swatch.png")]),
        ]
        let document = try notebook(try sheets.map { try page($0.width, $0.height, background: $0.background) })
        for (index, sheet) in sheets.enumerated() {
            let y = sheet.height * 0.55
            try add(document, [
                text("Sheet \(index + 1): \(sheet.name)", 36, 40, size: 18),
                line("pen", ink, 3, [(36, y), (sheet.width * 0.5, y - 24), (sheet.width - 48, y + 12)]),
            ], page: index)
        }
        return document
    }

    private func textDocument() throws -> XoppDocument {
        let document = try notebook([try page(460, 520, background: solid("lined"))])
        let turn = 12.0 * .pi / 180
        try add(document, [
            text("Kallio text sample", 40, 36, size: 22),
            text("Serif, centred, wrapped to a narrow column of words.", 40, 84,
                 font: "Serif", size: 14, color: teal, wrap: 180, align: .center),
            text("Monospace 11 pt: let total = a + b", 40, 150, font: "Monospace", size: 11),
            text("Right aligned\nover two lines", 260, 180, size: 13, color: plum, wrap: 150, align: .right),
            text("Justified words stretch so that both edges of the paragraph line up neatly.", 40, 240,
                 size: 12, wrap: 220, justify: true),
            text("Symbols: a < b && c > d, café, π ≈ 3.14", 40, 330, size: 13),
            text("Scaled by a half again", 40, 370, size: 10, matrix: Matrix(xx: 1.5, yx: 0, xy: 0, yy: 1.5, x: 40, y: 370)),
            text("Turned twelve degrees", 60, 420, size: 15, matrix: Matrix(
                xx: cos(turn), yx: sin(turn), xy: -sin(turn), yy: cos(turn), x: 60, y: 420
            )),
        ])
        return document
    }

    private func imageDocument() throws -> XoppDocument {
        let document = try notebook([try page(320, 240, background: solid("plain"))])
        let png = try photoPNG()
        try add(document, [
            .image(ImageBox(
                kind: .image,
                matrix: nil,
                legacy: LegacyFrame(left: 48, top: 36, right: 240, bottom: 180, naturalWidth: 64, naturalHeight: 48),
                payload: PayloadRef(XmlText(png.base64EncodedString()))
            )),
        ])
        return document
    }

    private func latexDocument() throws -> XoppDocument {
        let document = try notebook([try page(300, 200, background: solid("plain"))])
        try add(document, [try formula("v = u + at", left: 60, top: 70, bars: 4)])
        return document
    }

    private func multilineLatexDocument() throws -> XoppDocument {
        let document = try notebook([try page(320, 300, background: solid("plain"))])
        try add(document, [
            try formula("p = mv\n\\quad (1)", left: 40, top: 40, bars: 3),
            try formula("E = hf\r\\quad (2)", left: 40, top: 120, bars: 5),
            try formula("V = IR\r\n\\quad (3)", left: 40, top: 200, bars: 6),
        ])
        return document
    }

    /// A formula in the legacy form, with a PNG standing in for the typeset result.
    private func formula(_ latex: String, left: Double, top: Double, bars: Int) throws -> Element {
        let png = try formulaPNG(bars: bars)
        return .image(ImageBox(
            kind: .teximage,
            matrix: nil,
            legacy: LegacyFrame(left: left, top: top, right: left + 120, bottom: top + 40),
            payload: PayloadRef(XmlText(png.base64EncodedString())),
            latex: latex
        ))
    }

    /// The app's bundled sample: one page, seven strokes, one text box. `LibraryTests` and
    /// `XournalImportAndPdfFlowTests` count the page and the strokes.
    private func sampleDocument() throws -> XoppDocument {
        let document = try notebook([try page(a4Width, a4Height, background: solid("lined"))])
        let smile: [(Double, Double)] = (0...12).map { (index: Int) -> (Double, Double) in
            let angle: Double = Double.pi * (0.2 + 0.6 * Double(index) / 12)
            let x: Double = 297 + 52 * cos(angle)
            let y: Double = 348 + 52 * sin(angle)
            return (x, y)
        }
        let underline: [(Double, Double)] = (0...20).map { (index: Int) -> (Double, Double) in
            let t = Double(index)
            let x: Double = 88 + t * 15.5
            let y: Double = 166 + 4 * sin(t)
            return (x, y)
        }
        try add(document, [
            line("highlighter", amber, 18, [(86, 142), (404, 142)]),
            line("pen", teal, 2.2, underline),
            .stroke(shapeStroke(.ellipse, Pt(x: 222, y: 284), Pt(x: 372, y: 434), ink, 2.2)),
            line("pen", ink, 6, [(274, 336), (274, 346)]),
            line("pen", ink, 6, [(320, 336), (320, 346)]),
            line("pen", ink, 2.2, smile),
            .stroke(shapeStroke(.arrow, Pt(x: 140, y: 490), Pt(x: 236, y: 428), plum, 2)),
            text("This is the Kallio Notes sample", 88, 128, size: 22),
            text("Write, highlight, and draw shapes.", 88, 506, size: 14, color: teal),
        ])
        return document
    }

    // MARK: - Literal XML (forms the writer does not produce)

    private var textV5XML: String {
        """
        <?xml version="1.0" standalone="no"?>
        <xournal creator="Kallio Notes fixtures" fileversion="5">
        <title>Text with matrices</title>
        <page width="440" height="460">
        <background type="solid" color="#ffffffff" style="plain"/>
        <layer>
        <text font="Sans" size="20" matrix="1 0 0 1 40 40" color="#1f2a44ff">Placed by a matrix</text>
        <text font="Serif" size="12" matrix="1.75 0 0 1.75 40 90" color="#0f7c78ff">Scaled by its matrix</text>
        <text font="Monospace" size="13" matrix="0.9396926 0.3420201 -0.3420201 0.9396926 60 150" color="#7a3b8fff">turned twenty degrees</text>
        <text font="Sans" size="12" matrix="1 0 0 1 40 270" color="#1f2a44ff" wrap="160" align="center">Centred lines inside a wrap width of one hundred and sixty points.</text>
        <text font="Sans" size="12" matrix="1 0 0 1 240 270" color="#1f2a44ff" wrap="150" align="right">Right edge &amp; &lt;angle&gt; brackets</text>
        <text font="Serif" size="12" matrix="1 0 0 1 40 380" color="#1f2a44ff" wrap="300" justify="true">A justified paragraph in the newer form, long enough to break onto a second line so the spacing has something to do.</text>
        </layer>
        </page>
        </xournal>

        """
    }

    private var linksXML: String {
        """
        <?xml version="1.0" standalone="no"?>
        <xournal creator="Kallio Notes fixtures" fileversion="5">
        <title>Links</title>
        <page width="400" height="240">
        <background type="solid" color="#ffffffff" style="plain"/>
        <layer>
        <link align="left" font="Sans" size="16" matrix="1 0 0 1 40 40" color="#1a56dbff" url="https://example.com/notes">Reading list</link>
        <link align="center" font="Serif" size="14" matrix="1 0 0 1 40 100" color="#1a56dbff" url="https://example.org/search?topic=waves&amp;level=2">Waves &amp; optics</link>
        <link align='right' font='Sans' size='12' matrix='1.25 0 0 1.25 40 160' color='#7a3b8fff' url='mailto:tutor@example.com'>Ask a question</link>
        <!-- a comment the writer must keep -->
        </layer>
        </page>
        </xournal>

        """
    }

    private func imagesV5XML() throws -> String {
        let png = try photoPNG().base64EncodedString()
        let jpeg = try photoJPEG().base64EncodedString()
        return """
        <?xml version="1.0" standalone="no"?>
        <xournal creator="Kallio Notes fixtures" fileversion="5">
        <title>Images with matrices</title>
        <preview>\(try tilePNG().base64EncodedString())</preview>
        <page width="360" height="300">
        <background type="solid" color="#ffffffff" style="plain"/>
        <layer>
        <image matrix="2 0 0 2 30 30">\(png)</image>
        <image matrix="1.2990381 0.75 -0.75 1.2990381 210 130">\(jpeg)</image>
        </layer>
        </page>
        </xournal>

        """
    }

    private func latexV5XML() -> String {
        // A hand-written one-page PDF: a fraction bar, a slanted stroke and two blocks.
        let pdf = miniPDF(width: 90, height: 40, content: """
        0.12 0.16 0.27 rg 6 18 40 3 re f 14 26 22 9 re f 16 5 18 9 re f
        0.12 0.16 0.27 RG 3 w 56 6 m 80 34 l S
        """)
        return """
        <?xml version="1.0" standalone="no"?>
        <xournal creator="Kallio Notes fixtures" fileversion="5">
        <title>Formula with a matrix</title>
        <page width="300" height="200">
        <background type="solid" color="#ffffffff" style="plain"/>
        <layer>
        <teximage text="\\frac{s}{t} \\neq 0" matrix="1.5 0 0 1.5 70 60">\(pdf.base64EncodedString())</teximage>
        </layer>
        </page>
        </xournal>

        """
    }

    private func relativePathsXML() throws -> String {
        """
        <?xml version="1.0" standalone="no"?>
        <xournal creator="Kallio Notes fixtures" fileversion="4">
        <title>Relative paths</title>
        <page width="240" height="180">
        <background type="pixmap" domain="absolute" filename="assets/tile.png"/>
        <layer>
        <image left="30" top="30" right="94" bottom="78">\(try photoPNG().base64EncodedString())</image>
        <image left="120" top="40" right="168" bottom="88"><attachment path="assets/tile.png"/></image>
        <stroke tool="pen" color="#1f2a44ff" width="2" capStyle="round">24 140 112 128 208 150</stroke>
        </layer>
        </page>
        <page width="240" height="180">
        <background type="pdf" domain="absolute" filename="../handouts/week 3.pdf" pageno="2"/>
        <layer></layer>
        </page>
        </xournal>

        """
    }

    // MARK: - Pictures

    private func bitmap(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        draw(context)
        return try XCTUnwrap(context.makeImage())
    }

    private func encode(_ image: CGImage, as type: String) throws -> Data {
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, type as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func fill(_ context: CGContext, _ color: Rgba, _ rect: CGRect) {
        context.setFillColor(
            red: CGFloat(color.r) / 255,
            green: CGFloat(color.g) / 255,
            blue: CGFloat(color.b) / 255,
            alpha: CGFloat(color.a) / 255
        )
        context.fill(rect)
    }

    /// 64 × 48: colour blocks with a speckle so the payload does not compress to nothing.
    private func photo() throws -> CGImage {
        try bitmap(64, 48) { context in
            fill(context, teal, CGRect(x: 0, y: 0, width: 64, height: 48))
            fill(context, amber, CGRect(x: 8, y: 8, width: 24, height: 32))
            fill(context, plum, CGRect(x: 36, y: 14, width: 20, height: 20))
            for index in 0..<420 {
                let shade = UInt8((index * 53) % 200)
                let spot = CGRect(x: (index * 37) % 64, y: (index * 29) % 48, width: 1, height: 1)
                fill(context, Rgba(r: shade, g: 255 - shade, b: 90), spot)
            }
        }
    }

    private func photoPNG() throws -> Data { try encode(try photo(), as: "public.png") }

    private func photoJPEG() throws -> Data { try encode(try photo(), as: "public.jpeg") }

    /// Dark bars on a clear ground, like typeset symbols.
    private func formulaPNG(bars: Int) throws -> Data {
        let image = try bitmap(120, 40) { context in
            for index in 0..<bars {
                let x = 6 + index * 18
                fill(context, ink, CGRect(x: x, y: 8, width: 4, height: 24))
                fill(context, ink, CGRect(x: x, y: index % 2 == 0 ? 28 : 18, width: 12, height: 4))
            }
        }
        return try encode(image, as: "public.png")
    }

    /// The pixmap page's paper: one flat apricot with a band across the middle.
    private func swatchPNG() throws -> Data {
        let image = try bitmap(80, 60) { context in
            fill(context, Rgba(r: 244, g: 176, b: 122), CGRect(x: 0, y: 0, width: 80, height: 60))
            fill(context, Rgba(r: 250, g: 226, b: 196), CGRect(x: 0, y: 22, width: 80, height: 12))
        }
        return try encode(image, as: "public.png")
    }

    private func tilePNG() throws -> Data {
        let image = try bitmap(48, 36) { context in
            fill(context, Rgba(r: 226, g: 238, b: 250), CGRect(x: 0, y: 0, width: 48, height: 36))
            fill(context, Rgba(r: 180, g: 205, b: 235), CGRect(x: 0, y: 0, width: 24, height: 18))
            fill(context, Rgba(r: 180, g: 205, b: 235), CGRect(x: 24, y: 18, width: 24, height: 18))
        }
        return try encode(image, as: "public.png")
    }

    /// The paper of the PDF-background page: a header band and three rules.
    private func handoutPDF() -> Data {
        miniPDF(width: 300, height: 200, content: """
        0.86 0.92 0.98 rg 0 170 300 30 re f
        0.45 0.55 0.70 RG 1 w 30 130 m 270 130 l 30 90 m 270 90 l 30 50 m 270 50 l S
        """)
    }

    /// A one-page PDF with no fonts, dates or identifiers, so it is the same on every run.
    private func miniPDF(width: Int, height: Int, content: String) -> Data {
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 \(width) \(height)] /Contents 4 0 R /Resources << >> >>",
            "<< /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream",
        ]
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
}

private let ink = Rgba(r: 0x1f, g: 0x2a, b: 0x44)
private let teal = Rgba(r: 0x0f, g: 0x7c, b: 0x78)
private let plum = Rgba(r: 0x7a, g: 0x3b, b: 0x8f)
private let amber = Rgba(r: 0xf2, g: 0xb7, b: 0x05)
