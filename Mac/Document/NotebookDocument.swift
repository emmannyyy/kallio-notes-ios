import AppKit
import XoppCore
import XoppRender

/// One open notebook. The model is XoppCore's `XoppDocument`; the file is `.xopp`.
///
/// A PDF opened as a notebook is untitled and remembers the PDF it annotates. On save
/// the PDF is copied beside the notebook, because the notebook stores only its file name.
final class NotebookDocument: NSDocument {
    static let xoppType = "com.studyszn.xopp"
    static let pdfType = "com.adobe.pdf"

    private(set) var model: XoppDocument
    let history: History
    /// The PDF this notebook annotates, when it came from "open a PDF". Copied beside the notebook on save.
    private(set) var pdfSourceURL: URL?

    override init() {
        model = blankLinedDocument()
        history = History(limit: 100)
        super.init()
        fileType = Self.xoppType
        hasUndoManager = false
    }

    /// A notebook built in memory (the benchmark and tests).
    init(model: XoppDocument) {
        self.model = model
        history = History(limit: 100)
        super.init()
        fileType = Self.xoppType
        hasUndoManager = false
    }

    init(whiteboard: Void) {
        model = whiteboardDocument()
        history = History(limit: 100)
        super.init()
        fileType = Self.xoppType
        hasUndoManager = false
    }

    init(importingPDF url: URL) throws {
        let handle: PdfDocumentHandle
        do {
            handle = try PdfDocumentHandle(url: url)
        } catch {
            throw CocoaError(.fileReadCorruptFile)
        }
        model = documentFromPdf(
            filename: url.lastPathComponent,
            pages: handle.pageSizes.map { (width: $0.width, height: $0.height) }
        )
        history = History(limit: 100)
        pdfSourceURL = url
        super.init()
        fileType = Self.xoppType
        hasUndoManager = false
        displayName = url.deletingPathExtension().lastPathComponent
        // Saving asks where to put the notebook, which is what a PDF import wants.
        updateChangeCount(.changeDone)
    }

    override class var autosavesInPlace: Bool { true }

    /// Undo is XoppCore's `history`. AppKit's own (always empty) manager must not take ⌘Z.
    override var hasUndoManager: Bool {
        get { false }
        set { super.hasUndoManager = false }
    }

    override class var readableTypes: [String] { [xoppType, pdfType] }

    override class var writableTypes: [String] { [xoppType] }

    override class func isNativeType(_ type: String) -> Bool {
        type == xoppType
    }

    override func makeWindowControllers() {
        addWindowController(EditorWindowController())
    }

    /// Revert and "Browse Versions" replace the model under an open window.
    override func revert(toContentsOf url: URL, ofType typeName: String) throws {
        try super.revert(toContentsOf: url, ofType: typeName)
        for case let controller as EditorWindowController in windowControllers {
            controller.editorViewController.reloadNotebook()
        }
    }

    override func read(from data: Data, ofType typeName: String) throws {
        guard typeName == Self.xoppType else { throw CocoaError(.fileReadCorruptFile) }
        do {
            model = try XoppCore.read(data: data)
        } catch {
            throw CocoaError(.fileReadCorruptFile)
        }
        history.clear()
    }

    override func data(ofType typeName: String) throws -> Data {
        try XoppCore.write(model)
    }

    override func writeSafely(
        to url: URL,
        ofType typeName: String,
        for saveOperation: NSDocument.SaveOperationType
    ) throws {
        // AppKit writes into a temporary folder and moves only the notebook file into
        // place, so the PDF copy happens after `super`, next to the final notebook.
        try super.writeSafely(to: url, ofType: typeName, for: saveOperation)
        guard let pdfSourceURL else { return }
        switch saveOperation {
        case .saveOperation, .saveAsOperation, .saveToOperation:
            break
        default:
            return
        }
        let destination = url.deletingLastPathComponent().appendingPathComponent(pdfSourceURL.lastPathComponent)
        // The notebook stores only the file name, so a PDF already beside it is the one it means.
        guard !FileManager.default.fileExists(atPath: destination.path) else { return }
        try FileManager.default.copyItem(at: pdfSourceURL, to: destination)
    }

    /// Called by editors after every change to the model.
    func noteEdit() {
        updateChangeCount(.changeDone)
    }
}
