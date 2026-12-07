import Foundation
import PDFKit

/// Which PDF pages are scans (spec §6.1): no text layer at all. Decided page by page, because one
/// PDF can mix typed and scanned pages. A blank page counts too; reading it finds nothing.
public enum ScanDetector {
    public static func hasTextLayer(_ page: PDFPage) -> Bool {
        !(page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// PDF page numbers (from 0) without a text layer.
    public static func scannedPages(in document: PDFDocument) -> [Int] {
        (0..<document.pageCount).filter { index in
            autoreleasepool {
                guard let page = document.page(at: index) else { return false }
                return !hasTextLayer(page)
            }
        }
    }

    /// Blocking (it reads every page's text): call off the main thread. Empty when the file
    /// cannot be opened or needs a password.
    public static func scannedPages(url: URL) -> [Int] {
        guard let document = PDFDocument(url: url) else { return [] }
        if document.isLocked, !document.unlock(withPassword: "") { return [] }
        return scannedPages(in: document)
    }
}
