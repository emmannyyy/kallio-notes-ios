import CoreGraphics
import Foundation
import PDFKit
import XoppFind

/// Runs the PDF text search (`XoppFind.FindPdf`) off the main thread and keeps the opened PDF
/// between keystrokes. Typed text and the merging of sources live in `XoppFind.FindMerge`.
final class FindIndex {
    private let queue = DispatchQueue(label: "xournal.find-index", qos: .userInitiated)
    private var document: PDFDocument?
    private var documentURL: URL?
    private let lock = NSLock()
    private var generation = 0
    /// True once the attached PDF is known to have no text layer at all.
    private(set) var pdfIsScan = false

    /// The background PDF was replaced (its file may keep its path): read it again.
    func invalidate() {
        queue.async { [weak self] in
            self?.document = nil
            self?.documentURL = nil
        }
        pdfIsScan = false
    }

    /// Search the PDF at `url` for `query` (already normalized). `done` runs on the main queue
    /// with the hits per PDF page index, unless a newer search started meanwhile.
    func searchPdf(url: URL?, query: String, done: @escaping ([Int: FindPdf.PageHits]) -> Void) {
        let token = bump()
        guard let url, !query.isEmpty else {
            done([:])
            return
        }
        queue.async { [weak self] in
            // A newer keystroke is already waiting: don't search for the old one.
            guard let self, self.isCurrent(token) else { return }
            let hits = self.pdfHits(url: url, query: query)
            DispatchQueue.main.async {
                guard self.isCurrent(token) else { return }
                done(hits)
            }
        }
    }

    private func bump() -> Int {
        lock.lock()
        defer { lock.unlock() }
        generation += 1
        return generation
    }

    private func isCurrent(_ token: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return token == generation
    }

    /// Runs on `queue`.
    private func pdfHits(url: URL, query: String) -> [Int: FindPdf.PageHits] {
        if documentURL != url {
            document = PDFDocument(url: url)
            documentURL = url
            if let document {
                let scan = FindPdf.isScan(document)
                DispatchQueue.main.async { self.pdfIsScan = scan }
            }
        }
        guard let document else { return [:] }
        return FindPdf.search(document, query: query)
    }

    static func rotatedCropSize(_ page: CGPDFPage) -> CGSize {
        FindPdf.rotatedCropSize(page)
    }
}
