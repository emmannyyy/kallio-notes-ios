import AppKit

/// `.xopp` and PDF files are imported as new untitled notebooks and never written.
/// A `.kallio` goes to the standard controller, which calls `NotebookDocument.read(from:ofType:)`.
final class NotebookDocumentController: NSDocumentController {
    override func makeDocument(withContentsOf url: URL, ofType typeName: String) throws -> NSDocument {
        if let imported = try importedDocument(url, ofType: typeName) { return imported }
        return try super.makeDocument(withContentsOf: url, ofType: typeName)
    }

    /// State restoration and Duplicate come through here.
    override func makeDocument(
        for urlOrNil: URL?,
        withContentsOf contentsURL: URL,
        ofType typeName: String
    ) throws -> NSDocument {
        if let imported = try importedDocument(contentsURL, ofType: typeName) { return imported }
        return try super.makeDocument(for: urlOrNil, withContentsOf: contentsURL, ofType: typeName)
    }

    private func importedDocument(_ url: URL, ofType typeName: String) throws -> NotebookDocument? {
        switch typeName {
        case NotebookDocument.pdfType: return try NotebookDocument(importingPDF: url)
        case NotebookDocument.xoppType: return try NotebookDocument(importingXopp: url)
        default: return nil
        }
    }

    /// Resolving by extension keeps the types right when another app on the Mac claims `.xopp`,
    /// and when the bundle has not been registered with Launch Services yet (a debug build run
    /// from DerivedData).
    override func typeForContents(of url: URL) throws -> String {
        switch url.pathExtension.lowercased() {
        case "kallio":
            return NotebookDocument.kallioType
        case "xopp", "xoj":
            return NotebookDocument.xoppType
        case "pdf":
            return NotebookDocument.pdfType
        default:
            return try super.typeForContents(of: url)
        }
    }
}
