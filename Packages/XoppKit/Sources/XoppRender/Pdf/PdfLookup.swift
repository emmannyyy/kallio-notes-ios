import Foundation
import XoppCore

/// Files that arrived with a notebook. Keys match `render/assets.ts`: the path as stored,
/// and the basename.
public struct PdfAssetBag: Sendable {
    public var files: [String: Data]
    public var xoppName: String?

    public init(files: [String: Data] = [:], xoppName: String? = nil) {
        self.files = files
        self.xoppName = xoppName
    }
}

public struct FoundPdf: Equatable, Sendable {
    public var name: String
    public var bytes: Data

    public init(name: String, bytes: Data) {
        self.name = name
        self.bytes = bytes
    }
}

/// What `openXoppBytes` decides before it loads the PDF.
public struct ResolvedPdf: Equatable, Sendable {
    public var bytes: Data?
    public var storedName: String?
    public var missingName: String?

    public init(bytes: Data?, storedName: String?, missingName: String?) {
        self.bytes = bytes
        self.storedName = storedName
        self.missingName = missingName
    }
}

/// Lookup order from `lookupAsset`, `findDocumentPdf`, and `openXoppBytes`.
public enum PdfLookup {
    public static func basename(_ path: String) -> String {
        let parts = path.split { $0 == "/" || $0 == "\\" }
        return parts.last.map(String.init) ?? path
    }

    /// Attach sidecar `<xoppName>.<filename>`, then the exact key, then the basename.
    public static func lookup(_ bag: PdfAssetBag, filename: String?, domain: String?) -> Data? {
        guard let filename, !filename.isEmpty else { return nil }
        let base = basename(filename)
        if domain == "attach", let xoppName = bag.xoppName {
            if let side = bag.files["\(xoppName).\(filename)"] ?? bag.files["\(xoppName).\(base)"] {
                return side
            }
        }
        return bag.files[filename] ?? bag.files[base]
    }

    /// The first PDF background that names a file. Empty `bytes` means the bag does not have it.
    public static func findDocumentPdf(_ document: XoppDocument, bag: PdfAssetBag) -> FoundPdf? {
        for page in document.pages {
            guard case .pdf(_, let filename, let domain) = page.background,
                  let filename, !filename.isEmpty else { continue }
            let name = basename(filename)
            if let bytes = lookup(bag, filename: filename, domain: domain), !bytes.isEmpty {
                return FoundPdf(name: name, bytes: bytes)
            }
            return FoundPdf(name: name, bytes: Data())
        }
        return nil
    }

    /// Provided bytes win. Otherwise the bag. Otherwise the document is missing that PDF.
    /// A notebook with no PDF background and no provided file resolves to nothing.
    public static func resolve(
        _ document: XoppDocument,
        bag: PdfAssetBag,
        providedBytes: Data? = nil,
        providedName: String? = nil
    ) -> ResolvedPdf {
        let found = findDocumentPdf(document, bag: bag)
        if let providedBytes, !providedBytes.isEmpty {
            let name = (providedName?.isEmpty == false ? providedName : nil) ?? found?.name ?? "background.pdf"
            return ResolvedPdf(bytes: providedBytes, storedName: name, missingName: nil)
        }
        if let found, !found.bytes.isEmpty {
            return ResolvedPdf(bytes: found.bytes, storedName: found.name, missingName: nil)
        }
        if let found {
            return ResolvedPdf(bytes: nil, storedName: nil, missingName: found.name)
        }
        return ResolvedPdf(bytes: nil, storedName: nil, missingName: nil)
    }

    /// The same order on disk, beside a `.xopp`: attach sidecar, then the basename.
    /// `filename` comes from the untrusted notebook: the result is always a regular file
    /// inside the notebook's own folder, also after symlinks are resolved.
    public static func fileURL(beside xoppURL: URL, filename: String?, domain: String?) -> URL? {
        guard let filename, !filename.isEmpty else { return nil }
        let directory = xoppURL.deletingLastPathComponent()
        let base = basename(filename)
        guard isPlainFileName(base) else { return nil }
        var candidates: [URL] = []
        if domain == "attach" {
            let xoppName = xoppURL.lastPathComponent
            candidates.append(directory.appendingPathComponent("\(xoppName).\(base)"))
        }
        candidates.append(directory.appendingPathComponent(base))
        for url in candidates {
            if let found = regularFile(url, inside: directory) { return found }
        }
        return nil
    }

    private static func isPlainFileName(_ name: String) -> Bool {
        if name.isEmpty || name == "." || name == ".." { return false }
        return !name.unicodeScalars.contains {
            $0 == "/" || $0.properties.generalCategory == .control
        }
    }

    /// `url` itself, or its target when it is a symlink that stays inside `directory`.
    private static func regularFile(_ url: URL, inside directory: URL) -> URL? {
        let resolved = url.resolvingSymlinksInPath()
        let root = directory.resolvingSymlinksInPath().path
        guard resolved.path.hasPrefix(root.hasSuffix("/") ? root : root + "/"),
              (try? resolved.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else {
            return nil
        }
        // Copying a symlink would copy the link, not the PDF, so hand back the target.
        let isLink = (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
        return isLink ? resolved : url
    }

    /// Highest 1-based PDF page number referenced by any PDF background page in `document`.
    public static func expectedPdfPageCount(_ document: XoppDocument) -> Int {
        var needed = 0
        for page in document.pages {
            if case .pdf(let index, _, _) = page.background {
                needed = max(needed, index + 1)
            }
        }
        return needed
    }

    /// Exact warning copy from `docs/NOTEBOOK_FLOWS.md` ("The page count doesn’t match").
    public static func pageCountMismatchMessage(notebookPages: Int, pdfPages: Int) -> String {
        let nb = notebookPages == 1 ? "1 page" : "\(notebookPages) pages"
        let pdf = pdfPages == 1 ? "1 page" : "\(pdfPages) pages"
        return "This notebook was written on a PDF with \(nb). The one you chose has \(pdf), so your writing may not line up with the right pages."
    }

    /// Classifies a multi-file selection from "Import from Xournal++" per `docs/NOTEBOOK_FLOWS.md`.
    public static func pickFiles(_ urls: [URL]) -> PickedImportFiles {
        var notebooks: [URL] = []
        var pdfs: [URL] = []
        for url in urls {
            let ext = url.pathExtension.lowercased()
            if ext == "xopp" || ext == "xoj" {
                notebooks.append(url)
            } else if ext == "pdf" {
                pdfs.append(url)
            }
        }
        return PickedImportFiles(notebook: notebooks.last, pdfs: pdfs)
    }

    /// Matches a picked PDF to an already-parsed `.xopp` following `docs/NOTEBOOK_FLOWS.md` rules 1–6:
    /// 1. No PDF pages → `.noneNeeded` (any picked PDF is ignored).
    /// 2–3. Exact filename match (basename) against stored PDF name.
    /// 4. Case-insensitive basename match (first in picked order).
    /// 5. Exactly one PDF picked → use it even under another name.
    /// 6. Otherwise → `.missing(expectedName)`.
    public static func matchPickedPdf(for document: XoppDocument, pickedPdfs: [URL]) -> MatchedImportPdf {
        guard let expectedRaw = firstPdfFilename(in: document) else {
            return .noneNeeded
        }
        let expected = basename(expectedRaw)
        if let exact = pickedPdfs.first(where: { $0.lastPathComponent == expected }) {
            return .matched(url: exact, expectedName: expected)
        }
        let lowerExpected = expected.lowercased()
        if let insensitive = pickedPdfs.first(where: { $0.lastPathComponent.lowercased() == lowerExpected }) {
            return .matched(url: insensitive, expectedName: expected)
        }
        if pickedPdfs.count == 1, let only = pickedPdfs.first {
            return .matched(url: only, expectedName: expected)
        }
        return .missing(expectedName: expected)
    }

    private static func firstPdfFilename(in document: XoppDocument) -> String? {
        for page in document.pages {
            if case .pdf(_, let filename, _) = page.background {
                if let filename, !filename.isEmpty { return filename }
                return "background.pdf"
            }
        }
        return nil
    }
}

public struct PickedImportFiles: Equatable, Sendable {
    public var notebook: URL?
    public var pdfs: [URL]

    public init(notebook: URL?, pdfs: [URL]) {
        self.notebook = notebook
        self.pdfs = pdfs
    }
}

public enum MatchedImportPdf: Equatable, Sendable {
    case noneNeeded
    case matched(url: URL, expectedName: String)
    case missing(expectedName: String)
}
