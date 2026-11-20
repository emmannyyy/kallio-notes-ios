import CoreGraphics
import Foundation
import XoppCore

enum NotebookStoreError: Error, Equatable {
    case unreadable
    case locked
}

/// The one notebook the editor can reopen. Enough for "New from PDF" to survive a relaunch.
/// The full library is a later milestone.
enum NotebookStore {
    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Xournal/current", isDirectory: true)
    }

    static var xoppURL: URL { folder.appendingPathComponent("doc.xopp") }
    static var pdfURL: URL { folder.appendingPathComponent("background.pdf") }
    static var stagedURL: URL { folder.appendingPathComponent("incoming.pdf") }

    static var hasNotebook: Bool {
        FileManager.default.fileExists(atPath: xoppURL.path)
    }

    /// Copies `source` to `incoming.pdf` and checks it opens. Does not touch `background.pdf`.
    static func stagePDF(_ source: URL) throws -> (url: URL, pageCount: Int) {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: stagedURL.path) {
            try FileManager.default.removeItem(at: stagedURL)
        }
        if source.standardizedFileURL == stagedURL.standardizedFileURL {
            let count = try validate(stagedURL)
            return (stagedURL, count)
        }
        try FileManager.default.copyItem(at: source, to: stagedURL)
        do {
            let count = try validate(stagedURL)
            return (stagedURL, count)
        } catch {
            discardStagedPDF()
            throw error
        }
    }

    /// Replaces `background.pdf` with the staged file. Call only after `stagePDF` succeeded.
    static func commitStagedPDF() throws -> URL {
        if stagedURL.standardizedFileURL == pdfURL.standardizedFileURL { return pdfURL }
        if FileManager.default.fileExists(atPath: pdfURL.path) {
            _ = try FileManager.default.replaceItemAt(pdfURL, withItemAt: stagedURL)
        } else {
            try FileManager.default.moveItem(at: stagedURL, to: pdfURL)
        }
        return pdfURL
    }

    static func discardStagedPDF() {
        if FileManager.default.fileExists(atPath: stagedURL.path) {
            try? FileManager.default.removeItem(at: stagedURL)
        }
    }

    static func save(document: XoppDocument, pdfSource: URL?) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let pdfSource, pdfSource.standardizedFileURL != pdfURL.standardizedFileURL {
            _ = try stagePDF(pdfSource)
            _ = try commitStagedPDF()
        }
        let xml = document.saver.xml(document)
        let data = try encodeXopp(xml)
        try data.write(to: xoppURL, options: .atomic)
    }

    static func load() throws -> (document: XoppDocument, pdfURL: URL?) {
        let data = try Data(contentsOf: xoppURL)
        let document = try read(data: data)
        let pdf = FileManager.default.fileExists(atPath: pdfURL.path) ? pdfURL : nil
        return (document, pdf)
    }

    private static func validate(_ url: URL) throws -> Int {
        guard let document = CGPDFDocument(url as CFURL) else { throw NotebookStoreError.unreadable }
        if document.isEncrypted, !document.isUnlocked, !document.unlockWithPassword("") {
            throw NotebookStoreError.locked
        }
        guard document.numberOfPages > 0 else { throw NotebookStoreError.unreadable }
        return document.numberOfPages
    }
}
