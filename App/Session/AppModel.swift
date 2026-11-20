import SwiftUI
import UIKit
import UniformTypeIdentifiers
import XoppCore
import XoppRender
import XoppSync

/// Library, the open notebook, and file import. The canvas reads `session` when it is the editor.
@Observable
final class AppModel {
    static let shared = AppModel()

    enum Route {
        case library
        case editor(fromLibrary: Bool)
        case legacy
    }

    var route: Route = .library
    var notebooks: [LocalNotebookMeta] = []
    var session: DocumentSession?
    var openingText: String?
    var alertTitle = "Couldn’t open the notebook"
    var alertMessage: String?
    private var restoredPDF: PdfDocumentHandle?
    private var restoredBanner: String?
    private var openToken = 0
    private let importer = ImportController()

    private init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-xwResetLibrary") {
            LocalStore.reset()
        }
        LocalStore.migrateIfNeeded()
        notebooks = LocalStore.list()
        importer.onPick = { [weak self] url in
            self?.importExternal(url)
        }
        let uiTest = args.contains("-xwUITest")
        if args.contains("-xwOpenLast"), let id = LocalStore.lastOpenedId {
            route = .editor(fromLibrary: false)
            openExisting(id, fromLibrary: false)
        } else if uiTest && !args.contains("-xwLibrary") {
            route = .legacy
        } else {
            route = .library
        }
    }

    func adopt(_ session: DocumentSession) {
        self.session = session
    }

    func takePDF() -> PdfDocumentHandle? {
        let handle = restoredPDF
        restoredPDF = nil
        return handle
    }

    func takeBanner() -> String? {
        let banner = restoredBanner
        restoredBanner = nil
        return banner
    }

    func newBlank() {
        session?.saveAndWait()
        let document = blankLinedDocument()
        let xml = document.saver.xml(document)
        let pageCount = document.pages.count
        let id = UUID().uuidString
        let title = "Untitled"
        let token = beginOpening("Opening…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let data = try encodeXopp(xml)
                let now = LocalLayout.timestamp()
                let meta = LocalNotebookMeta(
                    id: id,
                    title: title,
                    pageCount: pageCount,
                    createdAt: now,
                    updatedAt: now,
                    hasBackground: false,
                    missingPdf: nil
                )
                try LocalStore.directory.makeNotebook(meta, xopp: data)
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    let session = DocumentSession(
                        notebookId: id,
                        document: document,
                        history: History(),
                        title: title,
                        saved: true
                    )
                    LocalStore.rememberOpen(id)
                    self.present(session, fromLibrary: true)
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.fail(error, title: "Couldn’t open the notebook")
                }
            }
        }
    }

    func newFromPDF() {
        if ProcessInfo.processInfo.arguments.contains("-xwUITest"),
           let url = Bundle.main.url(forResource: "three-pages", withExtension: "pdf") {
            importPDF(url, displayName: url.lastPathComponent)
            return
        }
        guard let controller = topController() else { return }
        importer.presentPDF(from: controller)
    }

    func importFile() {
        if ProcessInfo.processInfo.arguments.contains("-xwUITest"),
           let url = Bundle.main.url(forResource: "doc", withExtension: "xopp") {
            importXopp(url)
            return
        }
        guard let controller = topController() else { return }
        importer.presentNotebooks(from: controller)
    }

    func importExternal(_ url: URL) {
        guard url.isFileURL else { return }
        if url.pathExtension.lowercased() == "pdf" {
            importPDF(url, displayName: url.lastPathComponent)
        } else {
            importXopp(url)
        }
    }

    func open(_ id: String) {
        session?.saveAndWait()
        route = .editor(fromLibrary: true)
        openExisting(id, fromLibrary: true)
    }

    func closeEditor() {
        openingText = "Saving…"
        session?.saveAndWait()
        session = nil
        restoredPDF = nil
        restoredBanner = nil
        route = .library
        openingText = nil
        notebooks = LocalStore.list()
    }

    func saveForBackground() {
        guard let session else { return }
        let application = UIApplication.shared
        var task: UIBackgroundTaskIdentifier = .invalid
        task = application.beginBackgroundTask(withName: "Save notebook") {
            if task != .invalid {
                application.endBackgroundTask(task)
                task = .invalid
            }
        }
        session.saveForBackground {
            if task != .invalid {
                application.endBackgroundTask(task)
                task = .invalid
            }
        }
    }

    func receiveDrop(_ providers: [NSItemProvider]) -> Bool {
        let type = UTType.fileURL.identifier
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(type) {
            accepted = true
            provider.loadItem(forTypeIdentifier: type, options: nil) { item, _ in
                let url: URL?
                if let item = item as? URL {
                    url = item
                } else if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else {
                    url = nil
                }
                guard let url else { return }
                DispatchQueue.main.async { [weak self] in
                    self?.importExternal(url)
                }
            }
        }
        return accepted
    }

    private func openExisting(_ id: String, fromLibrary: Bool) {
        let token = beginOpening("Opening…")
        let store = LocalStore.directory
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let data = try store.readDocument(id: id)
                let document = try read(data: data)
                _ = document.saver.xml(document)
                let meta = try? store.readMeta(id: id)
                let pdfFile = LocalStore.pdfURL(id: id)
                var handle: PdfDocumentHandle?
                var banner: String?
                if let pdfFile {
                    do {
                        handle = try PdfDocumentHandle(url: pdfFile)
                    } catch PdfOpenError.locked {
                        banner = "This PDF is password protected."
                    } catch {
                        handle = nil
                    }
                }
                let missing = handle == nil && banner == nil
                    ? PdfLookup.resolve(document, bag: PdfAssetBag()).missingName
                    : nil
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    let session = DocumentSession(
                        notebookId: id,
                        document: document,
                        history: History(),
                        title: meta?.title ?? "Notebook",
                        missingPdf: missing,
                        saved: true
                    )
                    self.present(session, fromLibrary: fromLibrary, pdf: handle, banner: banner)
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.session = nil
                    self.route = .library
                    self.fail(error, title: "Couldn’t open the notebook")
                }
            }
        }
    }

    private func importXopp(_ url: URL) {
        session?.saveAndWait()
        let token = beginOpening("Opening…")
        let scoped = url.startAccessingSecurityScopedResource()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let document = try read(data: data)
                _ = document.saver.xml(document)
                let id = UUID().uuidString
                let title = titleFromFilename(url.lastPathComponent)
                let reference = Self.pdfReference(document)
                var missing = reference?.name
                var sidecar: URL?
                if let reference,
                   let beside = PdfLookup.fileURL(beside: url, filename: reference.filename, domain: reference.domain) {
                    sidecar = beside
                    missing = nil
                }
                let now = LocalLayout.timestamp()
                let meta = LocalNotebookMeta(
                    id: id,
                    title: title,
                    pageCount: document.pages.count,
                    createdAt: now,
                    updatedAt: now,
                    hasBackground: sidecar != nil,
                    missingPdf: missing
                )
                try LocalStore.directory.makeNotebook(meta, xopp: data)
                if let sidecar {
                    _ = try LocalStore.stagePDF(sidecar, notebook: id)
                    _ = try LocalStore.commitStagedPDF(id)
                }
                let pdf = LocalStore.pdfURL(id: id)
                var handle: PdfDocumentHandle?
                var banner: String?
                if let pdf {
                    do {
                        handle = try PdfDocumentHandle(url: pdf)
                    } catch PdfOpenError.locked {
                        banner = "This PDF is password protected."
                    } catch {
                        handle = nil
                    }
                }
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    let session = DocumentSession(
                        notebookId: id,
                        document: document,
                        history: History(),
                        title: title,
                        missingPdf: handle == nil ? missing : nil,
                        saved: true
                    )
                    LocalStore.rememberOpen(id)
                    self.present(session, fromLibrary: true, pdf: handle, banner: banner)
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.fail(error, title: "Couldn’t open the notebook")
                }
            }
        }
    }

    private func importPDF(_ url: URL, displayName: String) {
        session?.saveAndWait()
        let token = beginOpening("Opening the PDF…")
        let scoped = url.startAccessingSecurityScopedResource()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let opened = try LocalStore.createFromPDF(source: url, displayName: displayName) { index, count in
                    DispatchQueue.main.async {
                        guard let self, self.openToken == token else { return }
                        self.openingText = "Preparing page \(index) of \(count)…"
                    }
                }
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    let session = DocumentSession(
                        notebookId: opened.id,
                        document: opened.document,
                        history: History(),
                        title: opened.title,
                        saved: true
                    )
                    self.present(session, fromLibrary: true, pdf: opened.handle, banner: nil)
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.fail(error, title: "Couldn’t open the PDF")
                }
            }
        }
    }

    private func present(
        _ session: DocumentSession,
        fromLibrary: Bool,
        pdf: PdfDocumentHandle? = nil,
        banner: String? = nil
    ) {
        restoredPDF = pdf
        restoredBanner = banner
        self.session = session
        LocalStore.rememberOpen(session.notebookId)
        if let meta = try? LocalStore.directory.readMeta(id: session.notebookId),
           meta.pageCount != session.document.pages.count || meta.missingPdf != session.missingPdf {
            session.refreshListing()
        }
        route = .editor(fromLibrary: fromLibrary)
        openingText = nil
        notebooks = LocalStore.list()
    }

    private func beginOpening(_ text: String) -> Int {
        openToken += 1
        openingText = text
        return openToken
    }

    private func fail(_ error: Error, title: String) {
        alertTitle = title
        if let format = error as? XoppFormatError {
            alertMessage = format.message
        } else if let pdf = error as? PdfOpenError, pdf == .locked {
            alertMessage = "This PDF is password protected."
        } else if let local = error as? LocalStoreError, local == .locked {
            alertMessage = "This PDF is password protected."
        } else if title.contains("PDF") {
            alertMessage = "That PDF could not be opened."
        } else {
            alertMessage = "That file could not be opened."
        }
    }

    private struct PDFReference {
        var filename: String?
        var domain: String?
        var name: String
    }

    private static func pdfReference(_ document: XoppDocument) -> PDFReference? {
        for page in document.pages {
            guard case .pdf(_, let filename, let domain) = page.background else { continue }
            let name = filename.map { PdfLookup.basename($0) } ?? "background.pdf"
            return PDFReference(filename: filename, domain: domain, name: name)
        }
        return nil
    }

    private func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard var controller = scene?.windows.first(where: \.isKeyWindow)?.rootViewController else { return nil }
        while let presented = controller.presentedViewController {
            controller = presented
        }
        return controller
    }
}
