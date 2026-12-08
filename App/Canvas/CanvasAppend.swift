import KallioEditor
import PDFKit
import UIKit
import XoppCore
import XoppRender
import XoppSync

/// PDF-08: File → Pages → "Append PDF pages…" (Xournal++ "Journal → Append new PDF pages").
/// - The notebook's own PDF (same bytes): adds the PDF pages after the last one shown.
/// - A notebook with no PDF: the chosen PDF becomes its background and all its pages are added.
/// - Another PDF: its pages are joined onto the end of the background PDF (existing pages keep
///   their page numbers), then added. Not for a notebook whose PDF is already in the cloud:
///   replacing an uploaded PDF needs a change on every app (cross-app), so that case says so.
/// One undo step removes the added pages.
enum AppendPdfPlan {
    struct Result {
        /// The background PDF to use from now on (nil: unchanged).
        var newBackground: URL?
        var firstPdfPage: Int
        var sizes: [(width: Double, height: Double)]
        var pickedName: String
    }

    enum Failure: Error {
        case unreadable
        case locked
        case nothingNew
        case cloudPdf
    }

    static func pageSizes(_ document: PDFDocument, from: Int = 0) -> [(width: Double, height: Double)] {
        guard from < document.pageCount else { return [] }
        return (from..<document.pageCount).compactMap { index in
            guard let ref = document.page(at: index)?.pageRef else { return nil }
            let size = FindIndex.rotatedCropSize(ref)
            return (Double(size.width), Double(size.height))
        }
    }

    /// Runs off the main queue. `lastShown`: the highest PDF page the notebook shows (-1: none).
    static func build(current: URL?, picked: URL, lastShown: Int, cloudHasPdf: Bool) throws -> Result {
        guard let chosen = PDFDocument(url: picked) else { throw Failure.unreadable }
        if chosen.isLocked { throw Failure.locked }
        guard chosen.pageCount > 0 else { throw Failure.unreadable }
        let name = picked.lastPathComponent
        guard let current else {
            return Result(newBackground: picked, firstPdfPage: 0, sizes: pageSizes(chosen), pickedName: name)
        }
        let same = (try? PdfHash.sha256Hex(url: current)) == (try? PdfHash.sha256Hex(url: picked))
        if same {
            let start = lastShown + 1
            guard start < chosen.pageCount else { throw Failure.nothingNew }
            return Result(newBackground: nil, firstPdfPage: start, sizes: pageSizes(chosen, from: start), pickedName: name)
        }
        if cloudHasPdf { throw Failure.cloudPdf }
        guard let joined = PDFDocument(url: current) else { throw Failure.unreadable }
        let first = joined.pageCount
        for index in 0..<chosen.pageCount {
            guard let page = chosen.page(at: index)?.copy() as? PDFPage else { continue }
            joined.insert(page, at: joined.pageCount)
        }
        let out = FileManager.default.temporaryDirectory
            .appendingPathComponent("xournal-append-\(UUID().uuidString.prefix(8)).pdf")
        guard joined.write(to: out) else { throw Failure.unreadable }
        return Result(newBackground: out, firstPdfPage: first, sizes: pageSizes(chosen), pickedName: name)
    }
}

extension CanvasViewController {
    func presentAppendPdf() {
        guard !document.isWhiteboard else { return }
        if hasPdfPages, rasterizer.pdfDocument == nil {
            showAppendMessage("Attach the missing PDF first, then append pages.")
            return
        }
        #if DEBUG
        // UI tests cannot drive the Files picker: `-xwAppendPdf <pages>` appends a generated text
        // PDF, `-xwAppendPdf same` picks the notebook's own PDF.
        let args = LaunchArgs.current
        if let index = args.firstIndex(of: "-xwAppendPdf"), args.indices.contains(index + 1) {
            let value = args[index + 1]
            if value == "same", let url = rasterizer.pdfDocument?.url {
                appendPdf(from: url)
                return
            }
            let count = Int(value) ?? 2
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Appended worksheet.pdf")
            if (try? TextPdf.write(pageCount: count, to: url)) != nil {
                appendPdf(from: url)
            }
            return
        }
        #endif
        pickingForAppend = true
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        present(picker, animated: true)
    }

    var hasPdfPages: Bool {
        document.pages.contains { page in
            if case .pdf = page.background { return true }
            return false
        }
    }

    func appendPdf(from url: URL) {
        let current = rasterizer.pdfDocument?.url
        var lastShown = -1
        for page in document.pages {
            if case .pdf(let index, _, _) = page.background { lastShown = max(lastShown, index) }
        }
        let cloudHasPdf = session.flatMap { try? LocalStore.directory.readMeta(id: $0.notebookId) }?.cloudPdfPath != nil
        let hadPdf = hasPdfPages
        showOpeningOverlay("Adding the PDF pages…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result(catching: { try AppendPdfPlan.build(current: current, picked: url, lastShown: lastShown, cloudHasPdf: cloudHasPdf) })
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let plan):
                    self.applyAppend(plan, hadPdf: hadPdf)
                case .failure(let error):
                    self.hideOpeningOverlay()
                    switch error as? AppendPdfPlan.Failure {
                    case .nothingNew:
                        self.showAppendMessage("Every page of this PDF is already in the notebook.")
                    case .cloudPdf:
                        self.showAppendMessage(
                            "This notebook's PDF is already saved to the cloud, so a different PDF can't be joined onto it yet. Start a new notebook from that PDF instead."
                        )
                    case .locked:
                        self.showAppendMessage("This PDF is password protected.")
                    default:
                        self.showAppendMessage("That PDF could not be opened.")
                    }
                }
            }
        }
    }

    private func applyAppend(_ plan: AppendPdfPlan.Result, hadPdf: Bool) {
        if let background = plan.newBackground {
            do {
                try installBackground(background)
            } catch {
                hideOpeningOverlay()
                showAppendMessage("That PDF could not be opened.")
                return
            }
        }
        let pages = makePdfPages(
            sizes: plan.sizes,
            firstPdfPage: plan.firstPdfPage,
            filename: hadPdf ? nil : plan.pickedName
        )
        let first = document.pages.count
        guard let step = appendPages(document, pages) else {
            hideOpeningOverlay()
            return
        }
        coordinator.pushStructure(step, pages: Array(first..<document.pages.count))
        flushPageIndexCaches()
        hideOpeningOverlay()
        jumpToPage(first)
        refreshStructureChrome()
        publishDebug()
    }

    /// Swap the background PDF for `url` (a stored notebook keeps it as its `background.pdf`).
    private func installBackground(_ url: URL) throws {
        let stored: URL
        if let id = session?.notebookId {
            _ = try LocalStore.stagePDF(url, notebook: id)
            stored = try LocalStore.commitStagedPDF(id)
            if let hash = try? PdfHash.sha256Hex(url: stored) {
                LocalStore.recordPdfHash(hash, for: id)
            }
        } else {
            stored = url
        }
        let handle = try PdfDocumentHandle(url: stored)
        rasterizer.pdfDocument = handle
        findIndex.invalidate()
        pdfReader.invalidate()
        refreshFindScan()
        rasterizer.backdrops.removeAll()
        rasterizer.cancelAll()
        previews.drop(except: [])
        for pageView in scrollView.pageViews {
            pageView.releaseTiles()
            pageView.setPreview(nil)
        }
        if let session {
            session.pdfChanged()
            CloudSession.shared.backgroundPdfChanged(notebookId: session.notebookId)
        }
    }

    private func showAppendMessage(_ message: String) {
        let alert = UIAlertController(title: "Append PDF pages", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
        lastAppendMessage = message
        publishDebug()
    }
}
