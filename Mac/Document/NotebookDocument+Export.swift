import AppKit
import PDFKit
import UniformTypeIdentifiers
import XoppCore
import XoppRender

/// Keeps the last sharing menu alive while it is on screen.
private enum SharePicker {
    static var current: NSSharingServicePicker?
}

extension NotebookDocument {
    // MARK: - What the notebook draws on

    /// The first PDF background that names a file, as the notebook stores it.
    private var firstPdfBackground: (filename: String, domain: String?)? {
        for page in model.pages {
            guard case .pdf(_, let filename, let domain) = page.background else { continue }
            guard let filename, !filename.isEmpty else { continue }
            return (filename, domain)
        }
        return nil
    }

    /// The PDF this notebook draws on, if any: beside the notebook when it has a file
    /// (a saved notebook keeps its PDF next to itself), else the PDF it was opened from.
    var backgroundPDFURL: URL? {
        guard let background = firstPdfBackground else { return nil }
        guard let fileURL else { return pdfSourceURL }
        return PdfLookup.fileURL(
            beside: fileURL,
            filename: background.filename,
            domain: background.domain
        ) ?? pdfSourceURL
    }

    /// The notebook's name, as a file name may use it. An untitled notebook gets the plain fallback.
    private var exportTitle: String {
        displayName ?? "Notebook"
    }

    // MARK: - Export as PDF…

    @objc func exportPDF(_ sender: Any?) {
        guard let window = windowForSheet else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = NotebookExport.pdfFileName(title: exportTitle)
        panel.canCreateDirectories = true
        panel.beginSheetModal(for: window) { [weak self] response in
            panel.orderOut(nil)
            guard response == .OK, let url = panel.url, let self else { return }
            self.writePDF(to: url, in: window, failure: "Could not export the PDF.")
        }
    }

    // MARK: - Share as PDF

    @objc func shareAsPDF(_ sender: Any?) {
        guard let window = windowForSheet else { return }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("kallio-share-\(UUID().uuidString)")
        let file = folder.appendingPathComponent(NotebookExport.pdfFileName(title: exportTitle))
        writePDF(to: file, in: window, failure: "Could not export the PDF.") { url in
            Self.showSharePicker(for: url, sender: sender, window: window)
            // The sharing menu reads the file, so the folder outlives this call.
            DispatchQueue.main.asyncAfter(deadline: .now() + 600) {
                try? FileManager.default.removeItem(at: folder)
            }
        }
    }

    private static func showSharePicker(for url: URL, sender: Any?, window: NSWindow) {
        let picker = NSSharingServicePicker(items: [url])
        SharePicker.current = picker
        if let view = sender as? NSView, view.window != nil {
            picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        } else if let view = window.contentView {
            let bounds = view.bounds
            let corner = NSRect(
                x: bounds.maxX - 1,
                y: view.isFlipped ? 0 : bounds.maxY - 1,
                width: 1,
                height: 1
            )
            picker.show(relativeTo: corner, of: view, preferredEdge: .minY)
        }
    }

    // MARK: - Export for Xournal++

    @objc func exportForXournal(_ sender: Any?) {
        guard let window = windowForSheet else { return }
        let title = exportTitle
        let hasPDF = XournalExport.hasPdfBackground(model)
        let ext = hasPDF ? "zip" : "xopp"
        let panel = NSSavePanel()
        panel.allowedContentTypes = [hasPDF ? .zip : UTType(filenameExtension: "xopp") ?? .data]
        panel.nameFieldStringValue = "\(ExportNames.exportBaseName(title)).\(ext)"
        panel.canCreateDirectories = true
        panel.beginSheetModal(for: window) { [weak self] response in
            panel.orderOut(nil)
            guard response == .OK, let url = panel.url, let self else { return }
            self.writeXournal(to: url, title: title, in: window)
        }
    }

    private func writeXournal(to url: URL, title: String, in window: NSWindow) {
        let snapshot: Data
        do {
            snapshot = try NotebookExport.snapshot(model)
        } catch {
            presentExportError(error, message: "Could not export for Xournal++.", in: window)
            return
        }
        let pdfURL = backgroundPDFURL
        let progress = ExportProgress(title: "Exporting for Xournal++…", indeterminate: true)
        presentProgress(progress, in: window)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result: Result<Void, Error> = Result {
                let file = try NotebookExport.xournalFile(snapshot: snapshot, title: title, pdfURL: pdfURL)
                try file.data.write(to: url, options: .atomic)
            }
            DispatchQueue.main.async {
                Self.endProgress(progress)
                if case .failure(let error) = result {
                    self?.presentExportError(error, message: "Could not export for Xournal++.", in: window)
                }
            }
        }
    }

    // MARK: - Print…

    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        // Printing is modal anyway, so the PDF is made right here.
        let data = try NotebookExport.makePDF(
            snapshot: NotebookExport.snapshot(model),
            pdfURL: backgroundPDFURL
        )
        let info = (printInfo.copy() as? NSPrintInfo) ?? NSPrintInfo.shared
        var attributes: [AnyHashable: Any] = [:]
        for (key, value) in printSettings {
            attributes[key.rawValue] = value
        }
        info.dictionary().addEntries(from: attributes)
        guard let pdf = PDFDocument(data: data),
              let operation = pdf.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: true) else {
            throw CocoaError(.fileWriteUnknown)
        }
        operation.jobTitle = displayName
        return operation
    }

    // MARK: - Menu validation

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(exportPDF(_:)),
             #selector(shareAsPDF(_:)),
             #selector(exportForXournal(_:)),
             #selector(NSDocument.printDocument(_:)):
            return !model.pages.isEmpty
        default:
            return super.validateUserInterfaceItem(item)
        }
    }

    // MARK: - The work shared by the PDF exports

    /// Snapshot on the main thread, then render, write and report off it. `done` runs on
    /// the main thread once the file is on disk.
    private func writePDF(
        to url: URL,
        in window: NSWindow,
        failure message: String,
        then done: ((URL) -> Void)? = nil
    ) {
        let snapshot: Data
        do {
            snapshot = try NotebookExport.snapshot(model)
        } catch {
            presentExportError(error, message: message, in: window)
            return
        }
        let pdfURL = backgroundPDFURL
        let progress = ExportProgress(title: "Making your PDF…", indeterminate: false)
        presentProgress(progress, in: window)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result: Result<Void, Error> = Result {
                let data = try NotebookExport.makePDF(snapshot: snapshot, pdfURL: pdfURL) { page, total in
                    DispatchQueue.main.async { progress.showPage(page, of: total) }
                }
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try data.write(to: url, options: .atomic)
            }
            DispatchQueue.main.async {
                Self.endProgress(progress)
                switch result {
                case .success:
                    done?(url)
                case .failure(let error):
                    self?.presentExportError(error, message: message, in: window)
                }
            }
        }
    }

    private func presentProgress(_ progress: ExportProgress, in window: NSWindow) {
        window.contentViewController?.presentAsSheet(progress)
    }

    /// A sheet that is still up is dismissed; one whose window went away is not touched.
    private static func endProgress(_ progress: ExportProgress) {
        if progress.presentingViewController != nil {
            progress.dismiss(nil)
        }
    }

    private func presentExportError(_ error: Error, message: String, in window: NSWindow) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        if window.isVisible {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}
