import CoreGraphics
import Foundation
import XoppCore
import XoppRender

/// One serial queue for previews and tiles. The newest high-priority job runs first.
/// A superseded job is dropped, including one that already started: the caller checks `isCurrent`.
/// Each tile render makes one `BitmapContext` here and drops it before the image is delivered.
public final class PageRasterizer {
    public static let tileBudgetBytes = 128 * 1024 * 1024
    public static let previewBudgetBytes = 60 * 1024 * 1024

    public struct TileKey: Hashable {
        public var page: Int
        public var column: Int
        public var row: Int
        public var scaleKey: Int
        public var revision: Int
        /// Backdrop generation. Changes when a PDF is attached or the store is cleared.
        public var backdrop: Int
        /// Page-list generation. A delete or move must not reuse another page's tiles.
        public var structure: Int

        public init(page: Int, column: Int, row: Int, scaleKey: Int, revision: Int, backdrop: Int, structure: Int) {
            self.page = page
            self.column = column
            self.row = row
            self.scaleKey = scaleKey
            self.revision = revision
            self.backdrop = backdrop
            self.structure = structure
        }

        public var id: String {
            TileCacheIdentity.id(
                page: page,
                column: column,
                row: row,
                scaleKey: scaleKey,
                revision: revision,
                backdrop: backdrop,
                structure: structure
            )
        }

        public static func scaleKey(for scale: Double) -> Int {
            Int((scale * 1000).rounded())
        }
    }

    private let queue = DispatchQueue(label: "xournal.page-raster", qos: .userInitiated)
    private let lock = NSLock()
    private var pending: [Job] = []
    private var tokens: [String: Int] = [:]
    /// Token of the job currently inside `work`, so a scroll doesn't enqueue a second copy.
    private var running: [String: Int] = [:]
    private var pumping = false
    private var sequence = 0
    /// Fired on the main thread once a job has landed and nothing else is queued.
    public var onBecameIdle: (() -> Void)?
    public var pdfDocument: PdfDocumentHandle?
    public let images = ImageCache()
    public var assets = PdfAssetBag()
    public let backdrops = BackdropStore()

    public init() {}

    private final class Job {
        let id: String
        let token: Int
        let priority: Int
        let sequence: Int
        let work: () -> Void

        init(id: String, token: Int, priority: Int, sequence: Int, work: @escaping () -> Void) {
            self.id = id
            self.token = token
            self.priority = priority
            self.sequence = sequence
            self.work = work
        }
    }

    /// `isCurrent` is false once a newer job for the same id, or a cancel, has landed.
    /// `finishOnMain` clears `running` on the main thread and then runs the body, so a
    /// scroll cannot enqueue a second copy of a tile whose bitmap is still in flight.
    public func enqueue(
        id: String,
        priority: Int,
        work: @escaping (
            _ isCurrent: @escaping () -> Bool,
            _ finishOnMain: @escaping (@escaping () -> Void) -> Void
        ) -> Void
    ) {
        lock.lock()
        sequence += 1
        let token = sequence
        tokens[id] = token
        let jobToken = token
        let job = Job(id: id, token: token, priority: priority, sequence: sequence) { [weak self] in
            var scheduled = false
            work(
                { self?.isCurrent(id: id, token: jobToken) ?? false },
                { body in
                    scheduled = true
                    DispatchQueue.main.async {
                        self?.releaseRunning(id: id, token: jobToken)
                        body()
                    }
                }
            )
            if !scheduled {
                DispatchQueue.main.async {
                    self?.releaseRunning(id: id, token: jobToken)
                }
            }
        }
        pending.append(job)
        pending.sort { lhs, rhs in
            if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
            return lhs.sequence > rhs.sequence
        }
        let start = !pumping
        if start { pumping = true }
        lock.unlock()
        if start { pump() }
    }

    /// No queued tile or preview, and nothing waiting to land on the main thread.
    public var isIdle: Bool {
        lock.lock()
        defer { lock.unlock() }
        return pending.isEmpty && running.isEmpty
    }

    public func hasCurrentJob(id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let token = tokens[id] else { return false }
        if pending.contains(where: { $0.id == id && $0.token == token }) { return true }
        return running[id] == token
    }

    /// Drop queued work whose id is not in `keep`, and forget those ids so the map cannot grow
    /// with every tile a long PDF has ever asked for. An in-flight job's token no longer matches.
    public func cancel(idsNotIn keep: Set<String>) {
        lock.lock()
        pending.removeAll { !keep.contains($0.id) }
        for id in tokens.keys where !keep.contains(id) {
            tokens.removeValue(forKey: id)
        }
        lock.unlock()
    }

    /// Drop one queued preview or tile. An in-flight job's token no longer matches, so it does not land.
    public func cancel(id: String) {
        lock.lock()
        pending.removeAll { $0.id == id }
        tokens.removeValue(forKey: id)
        lock.unlock()
    }

    /// Drop every tile job for one page. A selection lift does this so a job already
    /// queued at the same revision cannot paint the ink back under the sprite.
    public func cancelPage(_ page: Int) {
        let prefix = "t.\(page)."
        lock.lock()
        pending.removeAll { $0.id.hasPrefix(prefix) }
        for id in tokens.keys where id.hasPrefix(prefix) {
            tokens.removeValue(forKey: id)
        }
        lock.unlock()
    }

    public func cancelAll() {
        lock.lock()
        pending.removeAll()
        tokens.removeAll()
        lock.unlock()
    }

    public func renderTile(
        key: TileKey,
        snapshot: PageSnapshot,
        region: CGRect,
        cover: CGRect,
        scale: Double,
        pixelWidth: Int,
        pixelHeight: Int,
        priority: Int,
        handle: PdfDocumentHandle?,
        epoch: Int,
        counters: PerfCounters,
        deliver: @escaping (TileKey, CGImage) -> Void
    ) {
        enqueue(id: key.id, priority: priority) { isCurrent, finishOnMain in
            guard isCurrent() else { return }
            guard let bitmap = BitmapContext(width: pixelWidth, height: pixelHeight) else { return }
            let paint = self.pdfPaint(
                handle: handle,
                epoch: epoch,
                snapshot: snapshot,
                page: key.page,
                region: region,
                cover: cover,
                scale: scale,
                counters: counters
            )
            PageRenderer.render(
                snapshot: snapshot,
                region: region,
                scale: scale,
                into: bitmap,
                cache: self.images,
                assets: self.assets,
                pdf: paint
            )
            guard isCurrent(), let image = bitmap.makeImage() else { return }
            counters.addTileRender()
            finishOnMain {
                guard isCurrent() else { return }
                deliver(key, image)
            }
        }
    }

    /// The tile paint, on the caller's thread. Used when pen-up has to fill at most four tiles
    /// before the wet overlay can be cleared. Lined pages do not touch the PDF cache.
    public func renderTileImage(
        snapshot: PageSnapshot,
        page: Int,
        region: CGRect,
        cover: CGRect,
        scale: Double,
        pixelWidth: Int,
        pixelHeight: Int,
        counters: PerfCounters
    ) -> CGImage? {
        guard let bitmap = BitmapContext(width: pixelWidth, height: pixelHeight) else { return nil }
        let paint = pdfPaint(
            handle: pdfDocument,
            epoch: backdrops.epoch,
            snapshot: snapshot,
            page: page,
            region: region,
            cover: cover,
            scale: scale,
            counters: counters
        )
        PageRenderer.render(
            snapshot: snapshot,
            region: region,
            scale: scale,
            into: bitmap,
            cache: images,
            assets: assets,
            pdf: paint
        )
        guard let image = bitmap.makeImage() else { return nil }
        counters.addTileRender()
        return image
    }

    public func renderPreview(
        page: Int,
        snapshot: PageSnapshot,
        pixelWidth: Int,
        pixelHeight: Int,
        priority: Int,
        handle: PdfDocumentHandle?,
        epoch: Int,
        structure: Int,
        counters: PerfCounters,
        deliver: @escaping (Int, Int, CGImage) -> Void
    ) {
        let id = previewID(page: page, revision: snapshot.revision, backdrop: epoch, structure: structure)
        let revision = snapshot.revision
        let scale = snapshot.width > 0 ? Double(pixelWidth) / snapshot.width : 1
        let region = CGRect(x: 0, y: 0, width: snapshot.width, height: snapshot.height)
        enqueue(id: id, priority: priority) { isCurrent, finishOnMain in
            guard isCurrent() else { return }
            guard let bitmap = BitmapContext(width: pixelWidth, height: pixelHeight) else { return }
            let paint = self.pdfPaint(
                handle: handle,
                epoch: epoch,
                snapshot: snapshot,
                page: page,
                region: region,
                cover: region,
                scale: scale,
                counters: counters
            )
            PageRenderer.render(
                snapshot: snapshot,
                region: region,
                scale: scale,
                into: bitmap,
                cache: self.images,
                assets: self.assets,
                pdf: paint
            )
            guard isCurrent(), let image = bitmap.makeImage() else { return }
            finishOnMain {
                guard isCurrent() else { return }
                deliver(page, revision, image)
            }
        }
    }

    public func previewID(page: Int, revision: Int, backdrop: Int, structure: Int) -> String {
        "p.\(page).\(revision).b\(backdrop).s\(structure)"
    }

    /// Whole-page backdrop under the cap, or one shared region once the zoom passes it.
    /// `handle` and `epoch` were captured on the main thread. A late job whose epoch
    /// no longer matches does not write its bitmap into the new document's store.
    /// A model page that does not match the PDF page stretches the backdrop.
    private func pdfPaint(
        handle: PdfDocumentHandle?,
        epoch: Int,
        snapshot: PageSnapshot,
        page: Int,
        region: CGRect,
        cover: CGRect,
        scale: Double,
        counters: PerfCounters
    ) -> PdfPaint? {
        guard let handle else { return nil }
        guard case .pdf(let pageIndex, _, _) = snapshot.background else { return nil }
        guard pageIndex >= 0, pageIndex < handle.pageCount else { return nil }
        let pdfSize = handle.pageSizes[pageIndex]
        if PdfBackdropRenderer.usesRegionRender(
            zoom: scale,
            pdfWidth: pdfSize.width,
            pdfHeight: pdfSize.height,
            modelWidth: snapshot.width,
            modelHeight: snapshot.height
        ) {
            let scaleKey = BackdropStore.scaleKey(scale)
            if let hit = backdrops.regionCovering(page: page, scaleKey: scaleKey, tile: region) {
                return PdfPaint(image: hit.image, placement: .region(hit.rect))
            }
            let drawRect = PdfBackdropRenderer.drawableRegion(cover: cover, tile: region, scale: scale)
            guard let image = PdfBackdropRenderer.renderRegion(
                handle,
                pageIndex: pageIndex,
                scale: scale,
                rect: drawRect
            ) else { return nil }
            backdrops.store(
                page: page,
                scaleKey: scaleKey,
                image: image,
                region: BackdropRegion(drawRect),
                epoch: epoch
            )
            counters.addBackdropRender()
            return PdfPaint(image: image, placement: .region(drawRect))
        }
        let capped = PdfBackdropRenderer.capBitmapScale(scale, widthPts: pdfSize.width, heightPts: pdfSize.height)
        let scaleKey = BackdropStore.scaleKey(capped)
        if let image = backdrops.image(page: page, scaleKey: scaleKey) {
            return PdfPaint(image: image, placement: .page)
        }
        guard let rendered = PdfBackdropRenderer.renderPage(handle, pageIndex: pageIndex, zoom: capped) else {
            return nil
        }
        backdrops.store(page: page, scaleKey: scaleKey, image: rendered.image, epoch: epoch)
        counters.addBackdropRender()
        return PdfPaint(image: rendered.image, placement: .page)
    }

    private func isCurrent(id: String, token: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return tokens[id] == token
    }

    private func pump() {
        queue.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let job = self.pending.isEmpty ? nil : self.pending.removeFirst()
            if job == nil { self.pumping = false }
            let current = job.map { self.tokens[$0.id] == $0.token } ?? false
            if let job, current { self.running[job.id] = job.token }
            self.lock.unlock()
            if let job, current {
                autoreleasepool { job.work() }
            }
            // `running` stays set until the main-thread delivery. Clearing it here let the
            // next scroll enqueue a duplicate, and the bitmap already in flight was dropped.
            if job != nil {
                self.pump()
            }
        }
    }

    private func releaseRunning(id: String, token: Int) {
        lock.lock()
        if running[id] == token { running[id] = nil }
        let idle = pending.isEmpty && running.isEmpty
        lock.unlock()
        guard idle else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isIdle else { return }
            self.onBecameIdle?()
        }
    }
}
