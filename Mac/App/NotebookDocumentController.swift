import AppKit

/// Opens a PDF as a new notebook. Everything else goes to the standard controller,
/// which resolves the `.xopp` type and calls `NotebookDocument.read(from:ofType:)`.
final class NotebookDocumentController: NSDocumentController {
    override func makeDocument(withContentsOf url: URL, ofType typeName: String) throws -> NSDocument {
        if typeName == NotebookDocument.pdfType {
            return try NotebookDocument(importingPDF: url)
        }
        return try super.makeDocument(withContentsOf: url, ofType: typeName)
    }

    /// A notebook or a PDF is always one of our two types. Resolving by extension keeps
    /// that true when another app on the Mac claims `.xopp`, and when the bundle has not
    /// been registered with Launch Services yet (a debug build run from DerivedData).
    override func typeForContents(of url: URL) throws -> String {
        switch url.pathExtension.lowercased() {
        case "xopp", "xoj":
            return NotebookDocument.xoppType
        case "pdf":
            return NotebookDocument.pdfType
        default:
            return try super.typeForContents(of: url)
        }
    }
}
