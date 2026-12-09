import AppKit
import ImageIO
import XCTest
import KallioKit
import XoppCore
import XoppKallio
import XoppRender

@testable import KallioMac

/// Card 014 (IMG-01): insert an image from disk — the header check, the upright 2400 px cap, the
/// page-relative sizing, one undo step, and the read-only and damaged-page guards — plus the
/// damaged-page note over the canvas (spec §8).
final class ImageInsertTests: XCTestCase {
    private static let suite = "ImageInsertTests"
    private var window: NSWindow!
    private var canvas: CanvasViewController!
    private var state: EditorState!
    private var notebook: NotebookDocument!
    private var board: NSPasteboard!
    private var clipboard: MacClipboard!
    private var folder: URL!
    private let insert = ImageInsertController()

    override func setUpWithError() throws {
        try super.setUpWithError()
        UserDefaults.standard.removePersistentDomain(forName: Self.suite)
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("image-insert-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        state = EditorState(defaults: UserDefaults(suiteName: Self.suite)!)
        board = NSPasteboard.withUniqueName()
        clipboard = MacClipboard(pasteboard: board)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        canvas = CanvasViewController()
        window.contentViewController = canvas
        window.setContentSize(NSSize(width: 800, height: 600))
        canvas.attachInput(state: state, clipboard: clipboard)
        window.layoutIfNeeded()
        notebook = NotebookDocument(model: blankLinedDocument())
        canvas.load(notebook)
        window.layoutIfNeeded()
        state.tool = .select
    }

    override func tearDownWithError() throws {
        canvas?.unload()
        window?.contentViewController = nil
        window = nil
        canvas = nil
        state = nil
        notebook = nil
        clipboard = nil
        board?.releaseGlobally()
        board = nil
        UserDefaults.standard.removePersistentDomain(forName: Self.suite)
        try? FileManager.default.removeItem(at: folder)
        try super.tearDownWithError()
    }

    // MARK: Fixtures

    private var page: Page { notebook.model.pages[0] }

    private var elementCount: Int {
        page.layers.reduce(0) { $0 + $1.elements.count }
    }

    private func png(width: Int, height: Int) throws -> Data {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: width * 4,
            bitsPerPixel: 32
        ) else { throw TestError("no bitmap \(width)x\(height)") }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(srgbRed: 0.2, green: 0.4, blue: 0.9, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw TestError("no PNG")
        }
        return data
    }

    // MARK: Normalisation

    func testNormalisationFromDataAndURLAndCap() throws {
        let small = try png(width: 40, height: 30)
        let fromData = try XCTUnwrap(ImageInsertController.normalizedImage(data: small))
        XCTAssertEqual(fromData.width, 40)
        XCTAssertEqual(fromData.height, 30)
        XCTAssertTrue(fromData.data.starts(with: [0x89, 0x50, 0x4E, 0x47]), "the result is a PNG")

        let url = folder.appendingPathComponent("small.png")
        try small.write(to: url)
        let fromURL = try XCTUnwrap(ImageInsertController.normalizedImage(at: url))
        XCTAssertEqual(fromURL.width, 40)
        XCTAssertEqual(fromURL.height, 30)

        // A 4800 px long edge is decoded upright and capped at 2400, keeping its aspect ratio.
        let wide = try png(width: 4800, height: 100)
        let capped = try XCTUnwrap(ImageInsertController.normalizedImage(data: wide))
        XCTAssertEqual(max(capped.width, capped.height), 2400)
        XCTAssertEqual(capped.width, 2400)
        XCTAssertEqual(capped.height, 50)
    }

    func testPixelBombIsRefusedFromTheHeader() throws {
        // 20,000 × 6,001 = 120,020,000 pixels: just over the decoder's 120 MP limit.
        let bomb = try Self.bombPNG(width: 20_000, height: 6_001)
        // The header is readable and declares the size: more than the decoder accepts.
        let source = try XCTUnwrap(CGImageSourceCreateWithData(bomb as CFData, nil))
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        XCTAssertEqual((properties?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, 20_000)
        XCTAssertEqual((properties?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue, 6_001)
        XCTAssertNil(ImageInsertController.normalizedImage(data: bomb))

        // The insert path refuses the same declared size even with rows already decoded.
        XCTAssertFalse(insert.insert(
            data: try png(width: 4, height: 4), width: 20_000, height: 6_001, into: canvas
        ))
        XCTAssertEqual(elementCount, 0)
    }

    // MARK: Sizing and selection

    func testInsertSizesCentredAndSelects() throws {
        let data = try png(width: 120, height: 60)
        XCTAssertTrue(insert.insert(data: data, width: 120, height: 60, into: canvas))
        XCTAssertEqual(elementCount, 1)

        let selection = try XCTUnwrap(canvas.selection?.selection)
        XCTAssertEqual(selection.indexes, [0])
        XCTAssertEqual(selection.pageIndex, 0)
        XCTAssertEqual(state.tool, .select, "the tool switches to Select to show the new picture")

        let element = page.layers[selection.layerIndex].elements[selection.indexes[0]]
        guard case .image(let image) = element else {
            return XCTFail("the inserted element is not an image")
        }
        XCTAssertEqual(image.legacy?.naturalWidth ?? 0, 120, accuracy: 0.001)
        XCTAssertEqual(image.legacy?.naturalHeight ?? 0, 60, accuracy: 0.001)
        let box = try XCTUnwrap(elementBox(Element.image(image), measure: measureTextBox))
        XCTAssertEqual(box.maxX - box.minX, 120, accuracy: 0.001)
        XCTAssertEqual(box.maxY - box.minY, 60, accuracy: 0.001)
        // Centred on the visible part of page 1, which is what a paste uses too.
        let frame = canvas.pageFrame(0)
        let visible = canvas.visibleRect.offsetBy(dx: -frame.minX, dy: -frame.minY)
        let shown = visible.intersection(CGRect(x: 0, y: 0, width: page.width, height: page.height))
        XCTAssertEqual((box.minX + box.maxX) / 2, shown.midX, accuracy: 0.5)
        XCTAssertEqual((box.minY + box.maxY) / 2, shown.midY, accuracy: 0.5)
    }

    func testLargeImageFitsThePageAndUndoRedoIsOneStep() throws {
        // A 600 px square on the A4 page: the frame fits 80 % of the page's shorter side.
        let data = try png(width: 600, height: 600)
        XCTAssertTrue(insert.insert(data: data, width: 600, height: 600, into: canvas))
        XCTAssertEqual(elementCount, 1)
        XCTAssertTrue(canvas.ink?.canUndo ?? false)
        let first = try XCTUnwrap(page.layers[0].elements.first)
        guard case .image(let image) = first else {
            return XCTFail("the inserted element is not an image")
        }
        let box = try XCTUnwrap(elementBox(Element.image(image), measure: measureTextBox))
        let side = min(page.width, page.height) * 0.8
        XCTAssertEqual(box.maxX - box.minX, side, accuracy: 0.5)
        XCTAssertEqual(box.maxY - box.minY, side, accuracy: 0.5)

        canvas.ink?.undo()
        XCTAssertEqual(elementCount, 0)
        XCTAssertTrue(canvas.ink?.canRedo ?? false)
        canvas.ink?.redo()
        XCTAssertEqual(elementCount, 1)
    }

    func testInsertOnAnotherPageAndMissingPage() throws {
        _ = appendPages(notebook.model, [Page(
            width: 595.275591,
            height: 841.889764,
            background: .solid(color: white, style: "plain", config: ""),
            layers: [],
            node: XmlElement(name: "page")
        )])
        canvas.reloadLayout()
        XCTAssertTrue(insert.insert(
            data: try png(width: 20, height: 20), width: 20, height: 20, into: canvas, pageIndex: 1
        ))
        XCTAssertEqual(canvas.selection?.selection?.pageIndex, 1)
        XCTAssertEqual(notebook.model.pages[0].layers.reduce(0) { $0 + $1.elements.count }, 0)
        XCTAssertFalse(insert.insert(
            data: try png(width: 20, height: 20), width: 20, height: 20, into: canvas, pageIndex: 5
        ))
    }

    // MARK: Guards

    func testReadOnlyNotebookRefusesInsert() throws {
        let readOnlyURL = folder.appendingPathComponent("read-only.kallio")
        try Self.writeReadOnlyNotebook(at: readOnlyURL, scratch: folder)
        let document = try NotebookDocument(contentsOf: readOnlyURL, ofType: NotebookDocument.kallioType)
        canvas.unload()
        canvas.load(document)
        window.layoutIfNeeded()
        XCTAssertTrue(canvas.isReadOnly)
        XCTAssertFalse(insert.insert(data: try png(width: 20, height: 20), width: 20, height: 20, into: canvas))
        XCTAssertEqual(document.model.pages[0].layers.reduce(0) { $0 + $1.elements.count }, 0)
        canvas.unload()
        document.updateChangeCount(.changeCleared)
        document.close()
    }

    func testDamagedPageShowsNoteAndRefusesInsert() throws {
        let damaged = Page(
            lazyId: "00000000-0000-4000-8000-000000000001",
            width: 595.275591,
            height: 841.889764,
            background: .solid(color: white, style: "plain", config: ""),
            backgroundNode: XmlElement(name: "background"),
            loader: DamageLoader()
        )
        let document = XoppDocument(
            creator: "ImageInsertTests",
            fileversion: 4,
            title: "Damaged",
            pages: [damaged],
            xml: XmlDocument(declaration: nil, root: XmlElement(name: "xournal"))
        )
        let workbook = NotebookDocument(model: document)
        var notices = 0
        canvas.onDamagedPageSeen = { notices += 1 }
        canvas.unload()
        canvas.load(workbook)
        window.layoutIfNeeded()
        // A second layout pass with the same page must not announce again.
        canvas.pageDidChange(0)
        window.layoutIfNeeded()

        XCTAssertNotNil(damaged.damage)
        XCTAssertEqual(notices, 1, "the damaged page is announced once")
        let overlay = try XCTUnwrap(
            canvas.documentView.subviews.compactMap { $0 as? MacDamagedPageOverlayView }.first
        )
        XCTAssertNil(overlay.hitTest(NSPoint(x: 10, y: 10)), "the note never takes the pointer")
        XCTAssertFalse(insert.insert(
            data: try png(width: 20, height: 20), width: 20, height: 20, into: canvas, pageIndex: 0
        ))
        canvas.unload()
        XCTAssertTrue(canvas.documentView.subviews.compactMap { $0 as? MacDamagedPageOverlayView }.isEmpty)
    }

    // MARK: - A read-only `.kallio`

    /// Makes a one-page notebook whose manifest requires a feature this app does not know.
    private static func writeReadOnlyNotebook(at url: URL, scratch: URL) throws {
        let original = scratch.appendingPathComponent("original.kallio")
        _ = try KallioNotebook.create(
            at: original,
            from: blankLinedDocument(),
            notebookId: nil,
            input: KallioSaveInput(title: "Read only", generator: "test")
        )
        let archive = try KallioArchive.open(original)
        guard let manifestEntry = archive.entry("manifest.json") else {
            throw TestError("no manifest")
        }
        var manifest = try KallioManifest.parse(archive.read("manifest.json"))
        manifest.requires = ["holograms"]
        var items: [KallioZipItem] = [
            KallioZipItem(name: "mimetype", data: Data(kallioMimetype.utf8), method: .stored),
            KallioZipItem(name: "manifest.json", data: manifest.serialized(), method: .deflate),
        ]
        for entry in archive.entries where entry.name != "mimetype" && entry.name != manifestEntry.name {
            items.append(KallioZipItem(
                name: entry.name, data: try archive.read(entry.name), method: entry.method
            ))
        }
        _ = try KallioZipWriter.writeNew(items, to: url)
    }

    // MARK: - A PNG whose header declares a huge size

    /// A real 1-bit PNG (a uniform picture, so it compresses to a few KB) whose header declares
    /// more pixels than the decoder accepts: the header check must refuse it before any decode.
    private static func bombPNG(width: Int, height: Int) throws -> Data {
        let rowBytes = 1 + (width + 7) / 8
        let raw = Data(count: rowBytes * height)
        let compressed = try (raw as NSData).compressed(using: .zlib) as Data
        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        var header = Data(bigEndian32(UInt32(width)))
        header.append(Data(bigEndian32(UInt32(height))))
        // Bit depth 1, greyscale, no compression/filter/interlace: the smallest valid header.
        header.append(contentsOf: [1, 0, 0, 0, 0])
        png.append(chunk("IHDR", header))
        png.append(chunk("IDAT", compressed))
        png.append(chunk("IEND", Data()))
        return png
    }

    private static func chunk(_ type: String, _ payload: Data) -> Data {
        var body = Data(type.utf8)
        body.append(payload)
        var out = Data(bigEndian32(UInt32(payload.count)))
        out.append(body)
        out.append(Data(bigEndian32(crc32(body))))
        return out
    }

    private static func bigEndian32(_ value: UInt32) -> [UInt8] {
        [
            UInt8((value >> 24) & 0xFF), UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF),
        ]
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}

/// A page whose entry throws when it loads, as a corrupt `pages/<id>.kpage` does.
private final class DamageLoader: PageContentLoader {
    func loadLayers(for page: Page) throws -> [Layer] {
        throw TestError("page \(page.id) is damaged")
    }
}

struct TestError: Error, CustomStringConvertible {
    var description: String

    init(_ description: String) {
        self.description = description
    }
}
