import Foundation
import XoppRender

/// One hit on a scanned PDF page.
public struct ScanMatch: Equatable, Sendable {
    /// PDF page number, from 0. Not the model page: a moved or duplicated page keeps its text.
    public var pdfPage: Int
    /// The space the boxes are in: the page's displayed size (rotated crop box), top-left origin.
    public var pageSize: PdfPageSize
    public var match: InkMatch
}

/// What has been read of a PDF's scanned pages, as a value: search it on any queue. A long scan
/// holds thousands of lines, so do not search it on the main thread while the user types.
public struct ScanText: Sendable {
    struct Page: Sendable {
        let number: Int
        let size: PdfPageSize
        let key: String
        let entry: InkPageEntry
    }

    let pages: [Page]

    /// Hits in PDF page order, top to bottom. Exact words only: printed text needs no typo tolerance.
    public func matches(query: String) -> [ScanMatch] {
        var byKey: [String: Page] = [:]
        for page in pages { byKey[page.key] = page }
        let searched = pages.map { (key: $0.key, entry: $0.entry) }
        return InkMatcher.matches(query: query, pages: searched, typoTolerance: false).compactMap { match in
            guard let page = byKey[match.pageKey] else { return nil }
            return ScanMatch(pdfPage: page.number, pageSize: page.size, match: match)
        }
    }
}

/// Reads the scanned pages of one PDF in the background (spec §6, `FND-09`): finds the pages with
/// no text layer, then recognises them one at a time, nearest the visible PDF page first. The
/// result is cached per PDF, so every notebook using the file shares it.
///
/// Main thread only: call every method there. Opening the PDF, reading the cache, rendering and
/// recognition all happen on a background queue. Callbacks arrive on the main queue.
public final class ScanIndexer {
    /// `(done, total)` over the scanned pages. `(0, 0)` means the PDF has none.
    public var onProgress: ((Int, Int) -> Void)? {
        get { queue.onProgress }
        set { queue.onProgress = newValue }
    }

    public var isPaused: Bool { queue.isPaused }

    /// PDF page numbers without a text layer. Empty until detection finishes after `start`.
    public private(set) var scannedPages: [Int] = []

    public let pdfHash: String
    private let recognizer: InkRecognizer
    private let store: InkIndexStore?
    private let queue: InkWorkQueue
    private var pageSizes: [PdfPageSize] = []
    /// Bumped by `start` and `cancel`, so a detection that finishes late is dropped.
    private var generation = 0

    /// `directory` is the shared scan cache (`Library/Caches/FindIndex/pdf`), `pdfHash` names the
    /// PDF's content.
    public init(
        pdfHash: String,
        directory: URL?,
        recognizer: InkRecognizer,
        scheduler: InkScheduler = InkMainScheduler(),
        saveInterval: TimeInterval = 5
    ) {
        self.pdfHash = pdfHash
        self.recognizer = recognizer
        store = directory.map { InkIndexStore(directory: $0, notebookID: pdfHash) }
        queue = InkWorkQueue(
            index: InkIndex(engine: recognizer.engine, langs: recognizer.languages),
            store: store,
            saving: .mergeShared,
            scheduler: scheduler,
            saveInterval: saveInterval
        )
    }

    public static func key(pdfHash: String, pageIndex: Int) -> String {
        "\(pdfHash)#\(pageIndex)"
    }

    /// Detects the scanned pages of the PDF at `url` and queues those not yet cached.
    /// `visible` is the PDF page number on screen.
    public func start(url: URL, visible: Int) {
        generation += 1
        let token = generation
        queue.cancel()
        queue.reset()
        queue.visible = visible
        scannedPages = []
        pageSizes = []
        let store = store
        let engine = recognizer.engine
        let languages = recognizer.languages
        InkWorkQueue.worker.async { [weak self] in
            let stored = store?.load(engine: engine, langs: languages)
            let handle = try? PdfDocumentHandle(url: url)
            let scanned = handle == nil ? [] : ScanDetector.scannedPages(url: url)
            DispatchQueue.main.async {
                guard let self, token == self.generation else { return }
                self.begin(handle: handle, scanned: scanned, stored: stored)
            }
        }
    }

    /// The reader moved to another PDF page: read near there next.
    public func setVisible(_ pdfPage: Int) {
        queue.visible = pdfPage
    }

    /// No new page is started while paused (pen down, app in the background). A page already
    /// being read finishes.
    public func pause() {
        queue.pause()
    }

    public func resume() {
        queue.resume()
    }

    /// Forgets all queued work. What was read so far stays; `flush` still saves it.
    public func cancel() {
        generation += 1
        queue.cancel()
    }

    /// Saves now (notebook closed, app to the background). Returns when the file is written.
    public func flush() {
        queue.flush()
    }

    public func entry(forPage pdfPage: Int) -> InkPageEntry? {
        queue.index.pages[Self.key(pdfHash: pdfHash, pageIndex: pdfPage)]
    }

    /// The scanned pages read so far.
    public var text: ScanText {
        ScanText(pages: scannedPages.compactMap { page in
            let key = Self.key(pdfHash: pdfHash, pageIndex: page)
            guard let entry = queue.index.pages[key], pageSizes.indices.contains(page) else { return nil }
            return ScanText.Page(number: page, size: pageSizes[page], key: key, entry: entry)
        })
    }

    private func begin(handle: PdfDocumentHandle?, scanned: [Int], stored: InkIndex?) {
        if let stored { queue.adopt(stored) }
        if let handle {
            pageSizes = handle.pageSizes
            scannedPages = scanned.filter { $0 < handle.pageCount }
            let recognizer = recognizer
            for page in scannedPages {
                queue.track(page, key: Self.key(pdfHash: pdfHash, pageIndex: page)) {
                    guard let raster = ScanPageRaster.render(handle, pageIndex: page) else {
                        throw ScanRenderError(pageIndex: page)
                    }
                    return try recognizer.recognize(raster)
                }
            }
        }
        queue.start()
    }
}

/// A page that could not be drawn. Not cached, so it is tried again next time.
struct ScanRenderError: Error {
    let pageIndex: Int
}
