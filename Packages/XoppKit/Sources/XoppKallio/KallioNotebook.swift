import CryptoKit
import Foundation
import KallioKit
import XoppCore

public enum KallioOpenError: Error, Equatable {
    case notKallio, damaged(String), tooNew, invalid(String)
}

/// What the app adds to a save.
public struct KallioSaveInput {
    public var title: String
    /// Page id → label ("" = bookmarked without a name). Pages not listed are not bookmarked.
    public var bookmarks: [String: String]
    /// The notebook's background PDF file, if it has one. `planSave` hashes it unless the key is cached:
    /// call `KallioNotebook.warmPdfKey(_:)` off the main thread first (open, PDF changed).
    public var pdf: URL?
    /// A JPEG or PNG cover and the index of the page it was drawn from. Nil keeps the stored cover.
    public var cover: (data: Data, pageEtagSource: Int)?
    /// For example "Kallio Notes iPad 0.2.0 (12)".
    public var generator: String
    public var now: Date

    public init(
        title: String,
        bookmarks: [String: String] = [:],
        pdf: URL? = nil,
        cover: (data: Data, pageEtagSource: Int)? = nil,
        generator: String,
        now: Date = Date()
    ) {
        self.title = title
        self.bookmarks = bookmarks
        self.pdf = pdf
        self.cover = cover
        self.generator = generator
        self.now = now
    }
}

public struct KallioSaveResult: Sendable {
    public var archive: KallioArchive
    public var manifest: KallioManifest
    /// Names appended by this save.
    public var writtenEntries: [String]
    public var bytesAppended: UInt64
}

/// A planned save. `write()` runs on any queue and never touches the model.
public final class KallioSavePlan: @unchecked Sendable {
    private let base: KallioArchive
    private let job: KallioSaveJob
    private let source: KallioEntrySource
    private let assets: KallioAssetStore

    fileprivate init(base: KallioArchive, job: KallioSaveJob, source: KallioEntrySource, assets: KallioAssetStore) {
        self.base = base
        self.job = job
        self.source = source
        self.assets = assets
    }

    /// Encodes the changed pages, hashes new assets and appends them (spec §5.2).
    public func write() throws -> KallioSaveResult {
        let built = try job.assemble(base: base, source: source, store: assets)
        let order = kallioEntryOrder(built.manifest, names: base.entries.map(\.name) + built.items.map(\.name))
        let archive = try KallioZipWriter.append(
            to: base.url,
            base: base,
            changed: built.items,
            removed: built.removed,
            order: order
        )
        return KallioSaveResult(
            archive: archive,
            manifest: built.manifest,
            writtenEntries: built.items.map(\.name),
            bytesAppended: archive.commitPoint - base.commitPoint
        )
    }
}

/// A planned compaction (spec §5.4). `run()` belongs on the save queue.
public final class KallioCompactPlan: Sendable {
    private let base: KallioArchive
    private let order: [String]

    fileprivate init(base: KallioArchive, order: [String]) {
        self.base = base
        self.order = order
    }

    public func run() throws -> KallioArchive {
        try KallioZipWriter.compact(base.url, base: base, drop: [], order: order)
    }
}

/// One page as it went into a save, recorded when the save has succeeded. Main thread only.
private struct KallioPageCommit {
    var page: Page
    var revision: Int
    var info: KPageInfo
    var background: Background
    var written: Bool
    var wasLoaded: Bool
    var payloads: [PayloadRef]
    var unsureAssets: Bool
}

/// What is known about the pages in the file.
private struct KallioPageState {
    /// By page id: the page object whose content the entry holds, and its revision then.
    var records: [String: (page: Page, revision: Int)] = [:]
    /// By page id: the stored background and the model background that goes with it.
    var backgrounds: [String: (stored: KBackground, model: Background)] = [:]
    /// By page id, deleted pages included, so undo brings their keys back.
    var infos: [String: KPageInfo] = [:]

    mutating func commit(_ commits: [KallioPageCommit], session: KallioSession) {
        for commit in commits {
            let id = commit.info.id
            let key = ObjectIdentifier(commit.page)
            infos[id] = commit.info
            backgrounds[id] = (commit.info.background, commit.background)
            if commit.written {
                records[id] = (commit.page, commit.revision)
                session.forced.remove(key)
                let used = commit.payloads.compactMap { session.assets.key(for: $0) }.filter { !$0.isEmpty }
                session.pageAssets[key] = Set(used)
                if commit.unsureAssets {
                    session.unsureAssetPages.insert(key)
                } else {
                    session.unsureAssetPages.remove(key)
                }
            } else if !commit.wasLoaded, records[id]?.page === commit.page {
                // Moved or given new paper without being loaded: its content is still the entry's.
                records[id] = (commit.page, commit.revision)
            }
        }
    }
}

private struct KallioPrepared {
    var job: KallioSaveJob
    var commits: [KallioPageCommit]
    var changed: Bool
}

/// One open `.kallio` file and its `XoppDocument`. Main-thread API, like `XoppDocument`; the heavy
/// part of a save runs on any queue through `KallioSavePlan.write()`. The caller runs writes and
/// compactions on one serial queue and does not plan while one is in flight.
public final class KallioNotebook {
    public let url: URL
    public let document: XoppDocument
    public private(set) var manifest: KallioManifest
    public private(set) var archive: KallioArchive
    /// The last save was interrupted and an earlier state was opened (spec §5.3): tell the user once.
    public let recovered: Bool
    /// The file requires a feature this app does not know (spec §7).
    public let readOnly: Bool
    public var notebookId: String { manifest.id }
    public var title: String { manifest.title }

    private let session: KallioSession
    private var state: KallioPageState
    private var pending: (plan: KallioSavePlan, commits: [KallioPageCommit])?

    private init(
        url: URL,
        document: XoppDocument,
        manifest: KallioManifest,
        archive: KallioArchive,
        session: KallioSession,
        state: KallioPageState,
        readOnly: Bool
    ) {
        self.url = url
        self.document = document
        self.manifest = manifest
        self.archive = archive
        self.session = session
        self.state = state
        self.recovered = archive.recovered
        self.readOnly = readOnly
    }

    /// Bookmark labels by page id, as read from the file.
    public var bookmarks: [String: String] {
        var out: [String: String] = [:]
        for page in manifest.pages {
            if let bookmark = page.bookmark { out[page.id] = bookmark.label }
        }
        return out
    }

    /// SHA-256 and name of the PDF asset that PDF backgrounds use (the first one, if several).
    public var pdfAsset: (sha: String, name: String?)? {
        guard let sha = Self.primaryPdf(manifest) else { return nil }
        return (sha, manifest.assets[sha]?.name)
    }

    private static func primaryPdf(_ manifest: KallioManifest) -> String? {
        for page in manifest.pages where page.background.type == "pdf" {
            if let asset = page.background.asset { return asset }
        }
        return nil
    }

    // MARK: - Opening

    /// Reads only the central directory and `manifest.json`; every page is lazy.
    public static func open(_ url: URL) throws -> KallioNotebook {
        let archive: KallioArchive
        let data: Data
        do {
            archive = try KallioArchive.open(url)
            data = try archive.read("manifest.json")
        } catch KallioZipError.notKallio {
            throw KallioOpenError.notKallio
        } catch {
            throw KallioOpenError.damaged(String(describing: error))
        }
        let manifest: KallioManifest
        do {
            manifest = try KallioManifest.parse(data)
        } catch KallioFormatError.invalidManifest(let detail) {
            throw KallioOpenError.invalid(detail)
        }
        let readOnly: Bool
        switch manifest.compatibility() {
        case .tooNew: throw KallioOpenError.tooNew
        case .readOnly: readOnly = true
        case .editable: readOnly = false
        }

        let session = KallioSession(source: KallioEntrySource(archive))
        for (key, asset) in manifest.assets { session.assets.register(asset, key: key) }

        var state = KallioPageState()
        var pages: [Page] = []
        pages.reserveCapacity(manifest.pages.count)
        var children: [XmlNode] = [
            .text(XmlText("\n")),
            .element(XmlElement(name: "title", children: [.text(XmlText(xoppTitle))])),
            .text(XmlText("\n")),
        ]
        for info in manifest.pages {
            let background = kallioBackground(info.background, assets: manifest.assets)
            let page = Page(
                lazyId: info.id,
                width: info.width,
                height: info.height,
                background: background.model,
                backgroundNode: background.node,
                loader: session
            )
            if !pages.isEmpty { children.append(.text(XmlText("\n"))) }
            children.append(.element(page.node))
            pages.append(page)
            state.records[info.id] = (page, page.revision)
            state.backgrounds[info.id] = (info.background, background.model)
            state.infos[info.id] = info
        }
        children.append(.text(XmlText("\n")))
        let root = XmlElement(
            name: "xournal",
            attrs: [
                XmlAttr(name: "creator", value: "Kallio Notes"),
                XmlAttr(name: "fileversion", value: "4"),
            ],
            children: children
        )
        let document = XoppDocument(
            creator: "Kallio Notes",
            fileversion: 4,
            title: xoppTitle,
            pages: pages,
            xml: XmlDocument(declaration: xoppDeclaration, root: root)
        )
        return KallioNotebook(
            url: url,
            document: document,
            manifest: manifest,
            archive: archive,
            session: session,
            state: state,
            readOnly: readOnly
        )
    }

    // MARK: - Creating

    /// Writes a brand-new file from `document` (every page; lazy pages are loaded first). The
    /// document becomes the notebook's own. This is also the `.xopp` → `.kallio` conversion.
    public static func create(
        at url: URL,
        from document: XoppDocument,
        notebookId: String?,
        input: KallioSaveInput
    ) throws -> KallioNotebook {
        let session = KallioSession(source: KallioEntrySource(nil))
        var state = KallioPageState()
        let now = timestamp(input.now)
        let empty = KallioManifest(
            version: KallioKit.formatVersion.major,
            minorVersion: KallioKit.formatVersion.minor,
            id: notebookId?.lowercased() ?? KallioIDs.newUUID(),
            created: now,
            modified: now
        )
        let prepared = try prepare(
            document: document,
            input: input,
            current: empty,
            archive: nil,
            state: state,
            session: session
        )
        let built = try prepared.job.assemble(base: nil, source: session.source, store: session.assets)
        let mimetype = KallioZipItem(name: "mimetype", data: Data(kallioMimetype.utf8), method: .stored)
        let archive = try KallioZipWriter.writeNew([mimetype] + built.items, to: url)
        session.source.install(archive)
        state.commit(prepared.commits, session: session)
        return KallioNotebook(
            url: url,
            document: document,
            manifest: built.manifest,
            archive: archive,
            session: session,
            state: state,
            readOnly: false
        )
    }

    // MARK: - Saving

    /// Main thread, cheap: decides what changed and snapshots it. Nil when nothing changed.
    public func planSave(_ input: KallioSaveInput) throws -> KallioSavePlan? {
        if readOnly {
            assertionFailure("planSave on a read-only notebook")
            return nil
        }
        let prepared = try Self.prepare(
            document: document,
            input: input,
            current: manifest,
            archive: archive,
            state: state,
            session: session
        )
        guard prepared.changed else { return nil }
        let plan = KallioSavePlan(base: archive, job: prepared.job, source: session.source, assets: session.assets)
        pending = (plan, prepared.commits)
        return plan
    }

    /// Main thread: records a finished save.
    public func didSave(_ result: KallioSaveResult, plan: KallioSavePlan) {
        session.source.install(result.archive)
        archive = result.archive
        manifest = result.manifest
        if let pending, pending.plan === plan {
            state.commit(pending.commits, session: session)
            self.pending = nil
        }
    }

    /// `archive` nil means a new file: every page is written.
    private static func prepare(
        document: XoppDocument,
        input: KallioSaveInput,
        current: KallioManifest,
        archive: KallioArchive?,
        state: KallioPageState,
        session: KallioSession
    ) throws -> KallioPrepared {
        guard !document.pages.isEmpty else { throw KallioOpenError.invalid("pages: no pages") }
        let creating = archive == nil

        var ids = Set<String>()
        for page in document.pages where !ids.insert(page.id).inserted {
            page.load()
            page.id = newPageId()
            ids.insert(page.id)
        }

        let whiteboard = document.isWhiteboard
        var pdf: (key: String, url: URL, size: Int)?
        var pdfName: String?
        for page in document.pages {
            guard case .pdf(_, let filename, _) = page.background else { continue }
            if pdf == nil, let file = input.pdf {
                let hashed = try session.assets.pdfKey(file)
                pdf = (hashed.key, file, hashed.size)
            }
            if pdfName == nil, let filename, !filename.isEmpty { pdfName = filename }
        }
        let primary = primaryPdf(current)
        let inFile = Set(current.pages.map(\.id))

        var infos: [KPageInfo] = []
        var snapshots: [KallioSnapshotPage] = []
        var commits: [KallioPageCommit] = []
        var retained = Set<String>()
        var keepAll = current.minorVersion > KallioKit.formatVersion.minor
        var usedIds = Set<UInt64>()
        infos.reserveCapacity(document.pages.count)
        commits.reserveCapacity(document.pages.count)

        for page in document.pages {
            let key = ObjectIdentifier(page)
            let record = state.records[page.id]
            var changed: Bool
            if creating || !inFile.contains(page.id) || record?.page !== page {
                changed = true
            } else if page.isLoaded {
                changed = page.revision != record?.revision || session.forced.contains(key)
            } else {
                changed = false
            }
            if changed { page.load() }
            let damaged = page.damage != nil
            // A damaged page's entry is left as it is; a new file gets an empty page for it.
            let written = creating || (changed && !damaged)

            var info = state.infos[page.id] ?? KPageInfo(id: page.id)
            if !damaged || creating {
                var width = page.width
                var height = page.height
                if whiteboard {
                    if written {
                        let size = Whiteboard.savedSize(page, measure: XoppWriter.boardTextMeasure)
                        width = size.width
                        height = size.height
                    } else {
                        width = info.width
                        height = info.height
                    }
                }
                width = clampedPageSize(width)
                height = clampedPageSize(height)
                let background = storedBackground(
                    for: page,
                    known: state.backgrounds[page.id],
                    pdfKey: pdf?.key,
                    primary: primary,
                    pdfName: pdfName
                )
                if written || info.width != width || info.height != height || info.background != background {
                    info.etag = KallioIDs.newEtag()
                    if info.thumb?.etag != info.etag { info.thumb = nil }
                }
                info.width = width
                info.height = height
                info.background = background
            }
            info.bookmark = input.bookmarks[page.id].map {
                KBookmark(label: $0, extra: info.bookmark?.extra ?? [:])
            }
            infos.append(info)
            if !["paper", "pdf", "image"].contains(info.background.type) { keepAll = true }

            var payloads: [PayloadRef] = []
            var unsure = false
            if written {
                let made = session.snapshot(page, used: &usedIds)
                snapshots.append(made.page)
                payloads = made.page.imagePayloads
                unsure = made.unsure
                if unsure { keepAll = true }
            } else if page.isLoaded, !damaged, !session.unsureAssetPages.contains(key),
                      let assets = session.pageAssets[key] {
                retained.formUnion(assets)
            } else {
                keepAll = true
            }
            commits.append(KallioPageCommit(
                page: page,
                revision: page.revision,
                info: info,
                background: page.background,
                written: written,
                wasLoaded: page.isLoaded,
                payloads: payloads,
                unsureAssets: unsure
            ))
        }

        var cover: (path: String, etag: String, data: Data)?
        if let given = input.cover, let kind = KallioAssetKind.sniff(given.data), kind != .pdf {
            let index = max(0, min(given.pageEtagSource, infos.count - 1))
            let path = "thumbs/cover.\(kind.fileExtension)"
            let etag = infos[index].etag
            let same = current.cover?.path == path && current.cover?.etag == etag
                && (try? session.source.read(path)) == given.data
            if !same { cover = (path, etag, given.data) }
        }

        var next = current
        next.title = input.title
        next.modified = timestamp(input.now)
        next.generator = input.generator
        next.minorVersion = max(current.minorVersion, KallioKit.formatVersion.minor)
        next.pages = infos
        if whiteboard {
            next.extra["whiteboard"] = .bool(true)
        } else {
            next.extra["whiteboard"] = nil
        }

        // Entries of deleted pages, and thumbnails nothing points at any more.
        var removed = Set(current.pages.map(\.entryName)).subtracting(infos.map(\.entryName))
        var thumbs = Set(current.pages.compactMap { $0.thumb?.path })
        thumbs.subtract(infos.compactMap { $0.thumb?.path })
        if let path = current.cover?.path { thumbs.remove(path) }
        removed.formUnion(thumbs.filter { $0.hasPrefix("thumbs/") })

        var pdfMissing = false
        if let archive, let pdf, infos.contains(where: { $0.background.asset == pdf.key }) {
            pdfMissing = current.assets[pdf.key].map { archive.entry($0.path) == nil } ?? true
        }
        let changed = !snapshots.isEmpty || next.pages != current.pages || next.title != current.title
            || cover != nil || pdfMissing

        let job = KallioSaveJob(
            manifest: next,
            pages: snapshots,
            unknowns: session.unknowns,
            pdf: pdf,
            cover: cover,
            retained: retained,
            keepAllAssets: keepAll,
            removed: removed
        )
        return KallioPrepared(job: job, commits: commits, changed: changed)
    }

    /// The manifest background for a page (rules 10 and 12).
    private static func storedBackground(
        for page: Page,
        known: (stored: KBackground, model: Background)?,
        pdfKey: String?,
        primary: String?,
        pdfName: String?
    ) -> KBackground {
        if let known {
            var same = known.model == page.background
            // A PDF page with its asset stores no file name, so only the page number matters.
            if !same, pdfKey == nil, case .pdf(let index, _, _) = page.background,
               known.stored.type == "pdf", known.stored.asset != nil, known.stored.page == index {
                same = true
            }
            if same {
                var stored = known.stored
                // The notebook's PDF fills a missing one and replaces its first one, never a second PDF.
                if stored.type == "pdf", let pdfKey, stored.asset == nil || stored.asset == primary,
                   stored.asset != pdfKey {
                    stored.asset = pdfKey
                    stored.missing = nil
                }
                return stored
            }
        }
        switch page.background {
        case .solid(let color, let style, let config):
            let value = UInt32(color.r) << 24 | UInt32(color.g) << 16 | UInt32(color.b) << 8 | UInt32(color.a)
            return KBackground(type: "paper", style: style, color: value, config: config)
        case .pdf(let index, let filename, _):
            if let pdfKey { return KBackground(type: "pdf", asset: pdfKey, page: max(0, index)) }
            // `.xopp` names the file on the first PDF page only.
            let name = filename.flatMap { $0.isEmpty ? nil : $0 } ?? pdfName
            return KBackground(type: "pdf", page: max(0, index), missing: name)
        case .pixmap(let filename, _):
            return KBackground(type: "image", missing: filename ?? "")
        }
    }

    private static func clampedPageSize(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        return min(1_000_000, max(1, value))
    }

    /// RFC 3339 UTC with milliseconds.
    private static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    // MARK: - Compaction

    /// Main thread. Nil unless `force`, or dead bytes are over 4 MiB and over 25 % of the file.
    public func planCompact(force: Bool) -> KallioCompactPlan? {
        if readOnly { return nil }
        let dead = archive.deadBytes
        guard force || (dead > 4 * 1024 * 1024 && dead > archive.fileSize / 4) else { return nil }
        return KallioCompactPlan(
            base: archive,
            order: kallioEntryOrder(manifest, names: archive.entries.map(\.name))
        )
    }

    /// Main thread: records a finished compaction.
    public func didCompact(_ archive: KallioArchive) {
        session.source.install(archive)
        self.archive = archive
    }

    // MARK: - Assets and pages

    /// Copies the PDF asset's bytes to `destination` in pieces. Throws if it is missing or damaged.
    /// Any queue. Hashes the PDF at `url` now (streaming), so the next `planSave` that passes it as `input.pdf`
    /// finds the key in the cache instead of hashing a large file on the main thread. Call it when a notebook is
    /// opened and after its PDF changes. The cache is keyed by path, size and modification date.
    @discardableResult
    public func warmPdfKey(_ url: URL) throws -> String {
        try session.assets.pdfKey(url).key
    }

    public func extractPdf(to destination: URL) throws {
        guard let sha = Self.primaryPdf(manifest), let asset = manifest.assets[sha],
              archive.entry(asset.path) != nil else {
            throw KallioOpenError.damaged("the PDF is not in this notebook")
        }
        let temp = destination.deletingLastPathComponent()
            .appendingPathComponent(destination.lastPathComponent + ".tmp-" + String(UUID().uuidString.prefix(8)))
        defer { try? FileManager.default.removeItem(at: temp) }
        if let range = try archive.storedDataRange(asset.path) {
            guard FileManager.default.createFile(atPath: temp.path, contents: nil) else {
                throw KallioOpenError.damaged("cannot write \(destination.lastPathComponent)")
            }
            let input = try FileHandle(forReadingFrom: archive.url)
            defer { try? input.close() }
            let output = try FileHandle(forWritingTo: temp)
            defer { try? output.close() }
            try input.seek(toOffset: range.lowerBound)
            var left = range.upperBound - range.lowerBound
            var hasher = SHA256()
            while left > 0 {
                try autoreleasepool {
                    let count = Int(min(left, 256 * 1024))
                    guard let chunk = try input.read(upToCount: count), !chunk.isEmpty else {
                        throw KallioOpenError.damaged("the PDF is cut short")
                    }
                    hasher.update(data: chunk)
                    try output.write(contentsOf: chunk)
                    left -= UInt64(chunk.count)
                }
            }
            guard KallioHash.hex(hasher.finalize()) == sha else {
                throw KallioOpenError.damaged("the PDF does not match its checksum")
            }
        } else {
            // Another writer compressed it, against the spec: read it whole.
            try archive.read(asset.path).write(to: temp)
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: temp, to: destination)
        session.assets.rememberPdf(destination, key: sha)
    }

    /// Decodes the given pages' entries on a background queue so a later `load()` is fast.
    public func prefetch(pageIndexes: [Int]) {
        let names = pageIndexes.compactMap { index -> String? in
            guard document.pages.indices.contains(index), !document.pages[index].isLoaded else { return nil }
            return "pages/\(document.pages[index].id).kpage"
        }
        session.source.prefetch(names)
    }
}
