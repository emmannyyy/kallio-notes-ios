import Foundation
import XoppCore

public enum XournalExportError: Error, Equatable, LocalizedError {
    case missingPdf(String)

    public var errorDescription: String? {
        switch self {
        case .missingPdf:
            return "This notebook's PDF is missing. Add the PDF, then try again."
        }
    }
}

public struct ExportedFile: Equatable, Sendable {
    public var data: Data
    public var name: String
    public var mimeType: String
    /// Entry names inside the zip, in order (`.xopp` first); empty for a bare `.xopp`.
    public var entries: [String]

    public init(data: Data, name: String, mimeType: String, entries: [String]) {
        self.data = data
        self.name = name
        self.mimeType = mimeType
        self.entries = entries
    }
}

public struct PackedXopp {
    public var root: XmlElement
    public var files: [ZipEntry]
}

/// Export for Xournal++ (`docs/SHARING.md` sections 4–5) and Save a copy.
/// Mirrors `xournal-web/src/export/xournal.ts`.
public enum XournalExport {
    public static let xoppMimeType = "application/gzip"
    public static let zipMimeType = "application/zip"
    public static let pdfMimeType = "application/pdf"

    public static func hasPdfBackground(_ document: XoppDocument) -> Bool {
        document.pages.contains { page in
            if case .pdf = page.background { return true }
            return false
        }
    }

    /// Rewrites a copy of `root` so every background file it needs sits beside `<xoppName>` at the zip root:
    /// - PDF backgrounds that name a file become `domain="absolute" filename="<pdf name>"` (relative basename).
    ///   Pages that only carry `pageno` stay untouched.
    /// - `pixmap` backgrounds with `domain="absolute"` are added under their own safe basename.
    /// - `pixmap` backgrounds with `domain="attach"` are added as `<xoppName>.<filename>` and keep their attributes.
    /// - `domain="clone"` backgrounds are untouched.
    /// The live document XML is never mutated. Throws `XournalExportError.missingPdf` if a PDF's bytes are missing.
    public static func packBackgrounds(
        root: XmlElement,
        xoppName: String,
        assets: PdfAssetBag
    ) throws -> PackedXopp {
        let copy = cloneElement(root)
        var files: [ZipEntry] = []
        var taken: Set<String> = [xoppName.lowercased()]
        var placed: [String: String] = [:]

        func claim(_ wanted: String) -> String {
            var candidate = wanted
            let dot = wanted.lastIndex(of: ".")
            let hasExt = dot != nil && dot != wanted.startIndex
            let stem = hasExt ? String(wanted[..<dot!]) : wanted
            let ext = hasExt ? String(wanted[dot!...]) : ""
            var n = 2
            while taken.contains(candidate.lowercased()) {
                candidate = "\(stem) \(n)\(ext)"
                n += 1
            }
            taken.insert(candidate.lowercased())
            return candidate
        }

        for pageNode in copy.children {
            guard let page = pageNode.element, page.name == "page" else { continue }
            guard let bg = page.children.compactMap(\.element).first(where: { $0.name == "background" }) else { continue }
            let type = bg.value(forAttribute: "type")
            let filename = bg.value(forAttribute: "filename")
            let domain = bg.value(forAttribute: "domain")
            guard let filename, !filename.isEmpty, type == "pdf" || type == "pixmap" else { continue }
            if type == "pixmap", domain != "absolute", domain != "attach" { continue }

            let key = "\(type ?? "")|\(domain ?? "")|\(filename)"
            if let existing = placed[key] {
                if type == "pdf" || domain == "absolute" {
                    setAttr(bg, name: "domain", value: "absolute")
                    setAttr(bg, name: "filename", value: existing)
                }
                continue
            }

            guard let bytes = PdfLookup.lookup(assets, filename: filename, domain: domain), !bytes.isEmpty else {
                if type == "pdf" {
                    throw XournalExportError.missingPdf(PdfLookup.basename(filename))
                }
                continue
            }

            // The filename comes from the notebook: a sidecar name with a path in it ("../x") would
            // become a zip entry outside the folder, so such a picture is packed like an absolute one.
            if type == "pixmap", domain == "attach", ExportNames.isPlainFileName(filename) {
                let sidecar = claim("\(xoppName).\(filename)")
                files.append(ZipEntry(name: sidecar, data: bytes))
                placed[key] = filename
                continue
            }

            let inZip = claim(ExportNames.safeFileName(PdfLookup.basename(filename)))
            files.append(ZipEntry(name: inZip, data: bytes))
            placed[key] = inZip
            setAttr(bg, name: "domain", value: "absolute")
            setAttr(bg, name: "filename", value: inZip)
        }

        return PackedXopp(root: copy, files: files)
    }

    /// Builds `<name>.zip` or bare `<name>.xopp` from an already-snapshotted XML buffer
    /// (safe to run completely off the main thread).
    public static func buildXournalFile(
        xmlData: Data,
        title: String,
        assets: PdfAssetBag,
        dated: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> ExportedFile {
        let xml = try parseXml(xmlData)
        return try buildXournalFile(
            xml: xml,
            title: title,
            assets: assets,
            dated: dated,
            now: now,
            calendar: calendar
        )
    }

    /// Builds `<name>.zip` (with `<name>.xopp` first, then PDF/image files at top level) or bare `<name>.xopp`
    /// for blank-paper notebooks. When `dated` is true (`Save a copy`), the outer file is `<name> (YYYY-MM-DD).zip`
    /// or `<name> (YYYY-MM-DD).xopp`, while inner zip entries keep their undated names.
    public static func buildXournalFile(
        document: XoppDocument,
        title: String,
        assets: PdfAssetBag,
        dated: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> ExportedFile {
        document.saver.prepareWhiteboard(document)
        return try buildXournalFile(
            xml: document.xml,
            title: title,
            assets: assets,
            dated: dated,
            now: now,
            calendar: calendar
        )
    }

    private static func buildXournalFile(
        xml: XmlDocument,
        title: String,
        assets: PdfAssetBag,
        dated: Bool,
        now: Date,
        calendar: Calendar
    ) throws -> ExportedFile {
        let base = ExportNames.exportBaseName(title)
        let xoppName = "\(base).xopp"
        let outStem = dated ? ExportNames.datedName(base, now: now, calendar: calendar) : base
        var bag = assets
        if bag.xoppName == nil {
            bag.xoppName = xoppName
        }
        let packed = try packBackgrounds(root: xml.root, xoppName: xoppName, assets: bag)
        let xmlData = serializeXml(XmlDocument(declaration: xml.declaration, root: packed.root))
        let xoppBytes = try encodeXopp(xmlData)
        if packed.files.isEmpty {
            return ExportedFile(
                data: xoppBytes,
                name: "\(outStem).xopp",
                mimeType: xoppMimeType,
                entries: []
            )
        }
        let entries = [ZipEntry(name: xoppName, data: xoppBytes)] + packed.files
        let zipBytes = ZipArchive.writeStored(entries, when: now, calendar: calendar)
        return ExportedFile(
            data: zipBytes,
            name: "\(outStem).zip",
            mimeType: zipMimeType,
            entries: entries.map(\.name)
        )
    }

    /// Save a copy from the library card menu without opening the notebook in the editor.
    public static func buildNotebookCopy(
        title: String,
        xopp: Data,
        pdf: Data?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> ExportedFile {
        let document = try read(data: xopp)
        var assets = PdfAssetBag()
        if let pdf, !pdf.isEmpty {
            for page in document.pages {
                if case .pdf(_, let filename, _) = page.background, let filename, !filename.isEmpty {
                    assets.files[filename] = pdf
                    assets.files[PdfLookup.basename(filename)] = pdf
                    break
                }
            }
        }
        return try buildXournalFile(
            document: document,
            title: title,
            assets: assets,
            dated: true,
            now: now,
            calendar: calendar
        )
    }

    private static func setAttr(_ element: XmlElement, name: String, value: String) {
        if let index = element.attrs.firstIndex(where: { $0.name == name }) {
            element.attrs[index].value = value
        } else {
            element.attrs.append(XmlAttr(name: name, value: value))
        }
    }
}
