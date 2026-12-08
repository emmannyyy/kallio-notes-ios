import Foundation
import XoppCore
import XoppRender

/// Finds the PDF a notebook annotates, and opens it off the main thread.
enum PdfBackdropSource {
    private static let queue = DispatchQueue(label: "kallio.mac.pdf-open", qos: .userInitiated)

    /// Beside the saved notebook first (the first PDF background names the file), otherwise the
    /// PDF it was imported from. Nil when the notebook has no PDF pages or the file is gone.
    static func url(for notebook: NotebookDocument) -> URL? {
        for page in notebook.model.pages {
            guard case .pdf(_, let filename, let domain) = page.background else { continue }
            if let fileURL = notebook.fileURL,
               let found = PdfLookup.fileURL(beside: fileURL, filename: filename, domain: domain) {
                return found
            }
            return notebook.pdfSourceURL
        }
        return nil
    }

    /// `completion` runs on the main thread. Nil when the file cannot be opened.
    static func open(_ url: URL, completion: @escaping (PdfDocumentHandle?) -> Void) {
        queue.async {
            let handle = try? PdfDocumentHandle(url: url)
            DispatchQueue.main.async { completion(handle) }
        }
    }
}
