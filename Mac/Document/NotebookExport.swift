import Foundation
import XoppCore
import XoppRender

/// The work behind File → Export as PDF…, Print…, Share as PDF and Export for Xournal++.
///
/// Nothing here touches the live model: the caller takes the snapshot on the main thread
/// (`XoppCore.write` updates the writer cache and whiteboard sizes), and everything else
/// then runs on a background queue while the user keeps editing.
enum NotebookExport {
    /// A frozen copy of the model for background work. Main thread only. (binding)
    static func snapshot(_ model: XoppDocument) throws -> Data {
        try XoppCore.write(model)
    }

    /// Renders the snapshot to PDF on top of `pdfURL` when the notebook draws on a PDF.
    static func makePDF(snapshot: Data, pdfURL: URL?, onPage: ((Int, Int) -> Void)? = nil) throws -> Data {
        guard !snapshot.isEmpty else { throw CocoaError(.fileWriteUnknown) }
        let copy = try XoppCore.read(data: snapshot)
        let handle = pdfURL.flatMap { try? PdfDocumentHandle(url: $0) }
        return PdfExporter.makePDF(
            document: copy,
            pdf: handle,
            cache: ImageCache(),
            assets: PdfAssetBag(),
            onPage: onPage
        )
    }

    /// `<name>.zip` (the notebook and its PDF) or a bare `<name>.xopp`, ready to write.
    /// The PDF's bytes go in under every name the notebook may ask for.
    static func xournalFile(snapshot: Data, title: String, pdfURL: URL?) throws -> ExportedFile {
        let document = try XoppCore.read(data: snapshot)
        var files: [String: Data] = [:]
        if let pdfURL, let bytes = try? Data(contentsOf: pdfURL) {
            files[pdfURL.lastPathComponent] = bytes
            if let stored = storedPdfName(of: document) {
                files[stored] = bytes
                files[PdfLookup.basename(stored)] = bytes
            }
        }
        return try XournalExport.buildXournalFile(
            document: document,
            title: title,
            assets: PdfAssetBag(files: files)
        )
    }

    /// "Lecture 3" → "Lecture 3.pdf", and "Lecture 3.kallio" or "Lecture 3.xopp" likewise.
    static func pdfFileName(title: String) -> String {
        "\(ExportNames.exportBaseName(DocumentTitle.notebookName(title))).pdf"
    }

    /// Snapshot plus PDF, for the `export_ms` number in the benchmark JSON.
    static func benchmarkExport(_ model: XoppDocument, pdfURL: URL? = nil) throws -> (ms: Double, bytes: Int) {
        let started = DispatchTime.now().uptimeNanoseconds
        let data = try makePDF(snapshot: snapshot(model), pdfURL: pdfURL)
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
        return (ms: elapsed, bytes: data.count)
    }

    /// The first PDF background that names a file, as the notebook stores it.
    private static func storedPdfName(of document: XoppDocument) -> String? {
        for page in document.pages {
            guard case .pdf(_, let filename, _) = page.background else { continue }
            guard let filename, !filename.isEmpty else { continue }
            return filename
        }
        return nil
    }
}
