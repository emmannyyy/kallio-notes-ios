import Foundation
import XoppRender

/// Finds the PDF a notebook annotates, and opens it off the main thread.
enum PdfBackdropSource {
    private static let queue = DispatchQueue(label: "kallio.mac.pdf-open", qos: .userInitiated)

    /// The PDF inside the notebook once it is extracted, or the one it was imported from. Nil
    /// when the notebook has no PDF pages or there is no PDF at hand yet.
    static func url(for notebook: NotebookDocument) -> URL? {
        notebook.backgroundPDFURL
    }

    /// `completion` runs on the main thread. Nil when the file cannot be opened.
    static func open(_ url: URL, completion: @escaping (PdfDocumentHandle?) -> Void) {
        queue.async {
            let handle = try? PdfDocumentHandle(url: url)
            DispatchQueue.main.async { completion(handle) }
        }
    }
}
