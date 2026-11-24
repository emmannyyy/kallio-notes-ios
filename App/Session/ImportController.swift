import UIKit
import UniformTypeIdentifiers

/// Document picker, "Open in", and drops. The caller copies the file into the library.
final class ImportController: NSObject, UIDocumentPickerDelegate {
    var onPick: ((URL) -> Void)?
    var onPickMultiple: (([URL]) -> Void)?
    var onCancel: (() -> Void)?
    private var expectingMultiple = false

    func presentNotebooks(from controller: UIViewController) {
        let xopp = UTType("com.studyszn.xopp") ?? .data
        let xoj = UTType(filenameExtension: "xoj") ?? .data
        present(types: [xopp, xoj, .pdf], multiple: false, from: controller)
    }

    func presentXournalImport(from controller: UIViewController) {
        let xopp = UTType("com.studyszn.xopp") ?? .data
        let xoj = UTType(filenameExtension: "xoj") ?? .data
        present(types: [xopp, xoj, .pdf], multiple: true, from: controller)
    }

    func presentPDF(from controller: UIViewController) {
        present(types: [.pdf], multiple: false, from: controller)
    }

    private func present(types: [UTType], multiple: Bool, from controller: UIViewController) {
        expectingMultiple = multiple
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = multiple
        controller.present(picker, animated: true)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        expectingMultiple = false
        onCancel?()
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let multi = expectingMultiple
        expectingMultiple = false
        guard !urls.isEmpty else { return }
        if multi {
            onPickMultiple?(urls)
        } else if let first = urls.first {
            onPick?(first)
        }
    }
}
