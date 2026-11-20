import CoreGraphics
import Foundation
import XoppCore
import XoppRender

/// One serial queue for previews and tiles. The newest high-priority job runs first.
/// A superseded job is dropped, including one that already started: the caller checks `isCurrent`.
/// Each tile render makes one `BitmapContext` here and drops it before the image is delivered.
final class PageRasterizer {
    static let tileBudgetBytes = 128 * 1024 * 1024
    static let previewBudgetBytes = 60 * 1024 * 1024

    struct TileKey: Hashable {
        var page: Int
        var column: Int
        var row: Int
        var scaleKey: Int
        var revision: Int

        var id: String { "t.\(page).\(column).\(row).\(scaleKey).\(revision)" }

        static func scaleKey(for scale: Double) -> Int {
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
    var pdfDocument: PdfDocumentHandle?
    let images = ImageCache()
    var assets = PdfAssetBag()
    let backdrops = BackdropStore()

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
    func enqueue(id: String, priority: Int, work: @escaping (_ isCurrent: @escaping () -> Bool) -> Void) {
        lock.lock()
        let token = (tokens[id] ?? 0) + 1
        tokens[id] = token
        sequence += 1
        let jobToken = token
        let job = Job(id: id, token: token, priority: priority, sequence: sequence) { [weak self] in
            work { self?.isCurrent(id: id, token: jobToken) ?? false }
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

    func hasCurrentJob(id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let token = tokens[id] else { return false }
        if pending.contains(where: { $0.id == id && $0.token == token }) { return true }
        return running[id] == token
    }

    /// Drop queued work whose id is not in `keep`, and invalidate in-flight results for those ids.
    func cancel(idsNotIn keep: Set<String>) {
        lock.lock()
        pending.removeAll { !keep.contains($0.id) }
        for id in tokens.keys where !keep.contains(id) {
            tokens[id, default: 0] += 1
        }
        lock.unlock()
    }

    func cancelAll() {
        lock.lock()
        pending.removeAll()
        for id in tokens.keys {
            tokens[id, default: 0] += 1
        }
        lock.unlock()
    }

    func renderTile(
        key: TileKey,
        snapshot: PageSnapshot,
        region: CGRect,
        scale: Double,
        pixelWidth: Int,
        pixelHeight: Int,
        priority: Int,
        counters: PerfCounters,
        deliver: @escaping (TileKey, CGImage) -> Void
    ) {
        enqueue(id: key.id, priority: priority) { isCurrent in
            guard isCurrent() else { return }
            guard let bitmap = BitmapContext(width: pixelWidth, height: pixelHeight) else { return }
            let paint = self.pdfPaint(snapshot: snapshot, page: key.page, region: region, scale: scale, counters: counters)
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
            DispatchQueue.main.async {
                guard isCurrent() else { return }
                deliver(key, image)
            }
        }
    }

    func renderPreview(
        page: Int,
        snapshot: PageSnapshot,
        pixelWidth: Int,
        pixelHeight: Int,
        priority: Int,
        counters: PerfCounters,
        deliver: @escaping (Int, Int, CGImage) -> Void
    ) {
        let id = "p.\(page).\(snapshot.revision)"
        let revision = snapshot.revision
        let scale = snapshot.width > 0 ? Double(pixelWidth) / snapshot.width : 1
        enqueue(id: id, priority: priority) { isCurrent in
            guard isCurrent() else { return }
            guard let bitmap = BitmapContext(width: pixelWidth, height: pixelHeight) else { return }
            let region = CGRect(x: 0, y: 0, width: snapshot.width, height: snapshot.height)
            let paint = self.pdfPaint(snapshot: snapshot, page: page, region: region, scale: scale, counters: counters)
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
            DispatchQueue.main.async {
                guard isCurrent() else { return }
                deliver(page, revision, image)
            }
        }
    }

    func previewID(page: Int, revision: Int) -> String {
        "p.\(page).\(revision)"
    }

    /// Whole-page backdrop under the cap, or a region render once the zoom passes it.
    /// A model page that does not match the PDF page stretches the backdrop.
    private func pdfPaint(
        snapshot: PageSnapshot,
        page: Int,
        region: CGRect,
        scale: Double,
        counters: PerfCounters
    ) -> PdfPaint? {
        guard let handle = pdfDocument else { return nil }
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
            guard let image = PdfBackdropRenderer.renderRegion(handle, pageIndex: pageIndex, scale: scale, rect: region) else {
                return nil
            }
            counters.addBackdropRender()
            return PdfPaint(image: image, placement: .tile)
        }
        let capped = PdfBackdropRenderer.capBitmapScale(scale, widthPts: pdfSize.width, heightPts: pdfSize.height)
        let scaleKey = BackdropStore.scaleKey(capped)
        if let image = backdrops.image(page: page, scaleKey: scaleKey) {
            return PdfPaint(image: image, placement: .page)
        }
        guard let rendered = PdfBackdropRenderer.renderPage(handle, pageIndex: pageIndex, zoom: capped) else {
            return nil
        }
        backdrops.store(page: page, scaleKey: scaleKey, image: rendered.image)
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
            if let job {
                self.lock.lock()
                if self.running[job.id] == job.token { self.running[job.id] = nil }
                self.lock.unlock()
                self.pump()
            }
        }
    }
}
