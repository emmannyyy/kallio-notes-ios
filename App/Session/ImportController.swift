import UIKit
import UniformTypeIdentifiers

/// Document picker, "Open in", and drops. The caller copies the file into the library.
final class ImportController: NSObject, UIDocumentPickerDelegate {
    var onPick: ((URL) -> Void)?
    var onCancel: (() -> Void)?

    func presentNotebooks(from controller: UIViewController) {
        let xopp = UTType("com.studyszn.xopp") ?? .data
        present(types: [xopp, .pdf], from: controller)
    }

    func presentPDF(from controller: UIViewController) {
        present(types: [.pdf], from: controller)
    }

    private func present(types: [UTType], from controller: UIViewController) {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        controller.present(picker, animated: true)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        onCancel?()
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        onPick?(url)
    }
}
