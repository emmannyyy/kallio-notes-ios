import Foundation
import XoppCore

/// The one notebook the editor can reopen. Enough for "New from PDF" to survive a relaunch.
/// The full library is a later milestone.
enum NotebookStore {
    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Xournal/current", isDirectory: true)
    }

    static var xoppURL: URL { folder.appendingPathComponent("doc.xopp") }
    static var pdfURL: URL { folder.appendingPathComponent("background.pdf") }

    static func importPDF(_ source: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if source.standardizedFileURL == pdfURL.standardizedFileURL { return pdfURL }
        if FileManager.default.fileExists(atPath: pdfURL.path) {
            try FileManager.default.removeItem(at: pdfURL)
        }
        try FileManager.default.copyItem(at: source, to: pdfURL)
        return pdfURL
    }

    static func save(document: XoppDocument, pdfSource: URL?) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let pdfSource, pdfSource.standardizedFileURL != pdfURL.standardizedFileURL {
            _ = try importPDF(pdfSource)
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
}
