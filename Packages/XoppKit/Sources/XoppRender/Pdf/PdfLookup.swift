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
    public static func fileURL(beside xoppURL: URL, filename: String?, domain: String?) -> URL? {
        guard let filename, !filename.isEmpty else { return nil }
        let directory = xoppURL.deletingLastPathComponent()
        let base = basename(filename)
        var candidates: [URL] = []
        if domain == "attach" {
            let xoppName = xoppURL.lastPathComponent
            candidates.append(directory.appendingPathComponent("\(xoppName).\(base)"))
        }
        candidates.append(directory.appendingPathComponent(base))
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        return nil
    }
}
