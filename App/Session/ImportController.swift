import UIKit
import UniformTypeIdentifiers

/// Document picker, "Open in", and drops. The caller copies the file into the library.
final class ImportController: NSObject, UIDocumentPickerDelegate {
    var onPick: ((URL) -> Void)?
    var onPickMultiple: (([URL]) -> Void)?
    /// "New from PDF": a new notebook, never an attach to the open one.
    var onPickPDF: ((URL) -> Void)?
    var onCancel: (() -> Void)?
    private var expectingMultiple = false
    private var expectingNewPDF = false

    func presentNotebooks(from controller: UIViewController) {
        present(types: Self.notebookTypes, multiple: false, from: controller)
    }

    func presentXournalImport(from controller: UIViewController) {
        present(types: Self.notebookTypes, multiple: true, from: controller)
    }

    /// A Kallio notebook first, then the Xournal++ formats it can still import, then a PDF for a new one.
    private static var notebookTypes: [UTType] {
        let kallio = UTType("com.studyszn.kallio") ?? .data
        let xopp = UTType("com.studyszn.xopp") ?? .data
        let xoj = UTType(filenameExtension: "xoj") ?? .data
        return [kallio, xopp, xoj, .pdf]
    }

    func presentPDF(from controller: UIViewController) {
        present(types: [.pdf], multiple: false, from: controller)
        expectingNewPDF = true
    }

    private func present(types: [UTType], multiple: Bool, from controller: UIViewController) {
        expectingMultiple = multiple
        expectingNewPDF = false
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = multiple
        controller.present(picker, animated: true)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        expectingMultiple = false
        expectingNewPDF = false
        onCancel?()
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let multi = expectingMultiple
        let newPDF = expectingNewPDF
        expectingMultiple = false
        expectingNewPDF = false
        guard !urls.isEmpty else { return }
        if newPDF, let first = urls.first, let onPickPDF {
            onPickPDF(first)
        } else if multi {
            onPickMultiple?(urls)
        } else if let first = urls.first {
            onPick?(first)
        }
    }
}
