import UIKit
import XoppFind
import XoppRender
import XoppSync

/// Reads the scanned pages of the open notebook's PDF (spec §6, `FND-09`): the pages with no
/// text layer, nearest the one in view first, cached per PDF. Main thread only. Nothing leaves
/// the device.
final class FindScanSession {
    private static let hashing = DispatchQueue(label: "kallio.find.pdf-hash", qos: .utility)
    private static let live = NSHashTable<FindScanSession>.weakObjects()

    /// An account was deleted: the shared scan cache goes (it is rebuilt from the PDFs).
    static func deleteAll() {
        for session in live.allObjects {
            session.stop()
        }
        FindInkSession.location.removeScans()
    }

    /// The PDF on screen: a replaced one gets a new session.
    let pdf: PdfDocumentHandle
    /// Progress moved.
    var onChange: (() -> Void)?
    /// Scanned pages read, and scanned pages. Both 0 until the PDF has been looked through, and
    /// afterwards when every page has a text layer.
    private(set) var done = 0
    private(set) var total = 0
    /// Opening the notebook to every scanned page read, once.
    private(set) var indexedMilliseconds: Int?

    var isReading: Bool { done < total }

    /// The pages read here (not from the cache) and the seconds they took.
    var measured: (pages: Int, seconds: Double) { recognizer?.measured ?? (0, 0) }

    /// What has been read so far, as a value: search it on any queue.
    var text: ScanText? { done > 0 ? indexer?.text : nil }

    private var indexer: ScanIndexer?
    private var recognizer: MeasuredRecognizer?
    private var visible: Int
    private var pauses: Set<FindInkSession.Pause> = []
    private var stopped = false
    private let started = ProcessInfo.processInfo.systemUptime
    private var observers: [NSObjectProtocol] = []

    /// `visible` is the PDF page number on screen.
    init(pdf: PdfDocumentHandle, visible: Int) {
        self.pdf = pdf
        self.visible = visible
        Self.live.add(self)
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.setPaused(.background, true)
                self?.indexer?.flush()
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.setPaused(.background, false)
            },
        ]
        if UIApplication.shared.applicationState == .background {
            pauses.insert(.background)
        }
        let url = pdf.url
        let directory = FindInkSession.location.scans
        Self.hashing.async { [weak self] in
            // The cache is named by the file's content, so notebooks sharing a PDF share it.
            guard let hash = try? PdfHash.sha256Hex(url: url) else { return }
            let recognizer = MeasuredRecognizer(FindInkSession.recognizer)
            DispatchQueue.main.async {
                self?.begin(hash: hash, directory: directory, recognizer: recognizer)
            }
        }
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        indexer?.cancel()
        indexer?.flush()
    }

    /// The notebook closed or its PDF was replaced: drop queued pages and save what was read.
    func stop() {
        guard !stopped else { return }
        stopped = true
        onChange = nil
        indexer?.onProgress = nil
        indexer?.cancel()
        indexer?.flush()
        indexer = nil
        Self.live.remove(self)
    }

    func setPaused(_ reason: FindInkSession.Pause, _ on: Bool) {
        if on {
            pauses.insert(reason)
        } else {
            pauses.remove(reason)
        }
        if pauses.isEmpty {
            indexer?.resume()
        } else {
            indexer?.pause()
        }
    }

    func setVisible(_ pdfPage: Int) {
        guard pdfPage != visible else { return }
        visible = pdfPage
        indexer?.setVisible(pdfPage)
    }

    private func begin(hash: String, directory: URL, recognizer: MeasuredRecognizer) {
        guard !stopped else { return }
        let made = ScanIndexer(pdfHash: hash, directory: directory, recognizer: recognizer)
        self.recognizer = recognizer
        indexer = made
        if !pauses.isEmpty { made.pause() }
        made.onProgress = { [weak self] done, total in self?.progressed(done, total) }
        made.start(url: pdf.url, visible: visible)
    }

    private func progressed(_ done: Int, _ total: Int) {
        self.done = done
        self.total = total
        if indexedMilliseconds == nil, total > 0, done == total {
            indexedMilliseconds = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
        }
        onChange?()
    }
}
