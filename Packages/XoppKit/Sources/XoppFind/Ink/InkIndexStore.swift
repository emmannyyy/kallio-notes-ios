import Foundation

/// The handwriting index of one notebook (spec §6.4). Rebuildable from the ink, never part of
/// the `.xopp`.
public struct InkIndex: Equatable, Sendable, Codable {
    /// Bump when the stored shape, the ink filter or the rendering changes.
    public static let currentVersion = 1
    /// Unused entries kept so undo and redo do not re-read.
    public static let unusedLimit = 200

    public var v: Int
    public var engine: String
    public var langs: [String]
    /// Keyed by `InkContentKey`.
    public var pages: [String: InkPageEntry]
    /// Last-use stamps come from here. A counter, not a date.
    public var clock: Int

    public init(engine: String, langs: [String], pages: [String: InkPageEntry] = [:], clock: Int = 0) {
        v = Self.currentVersion
        self.engine = engine
        self.langs = langs
        self.pages = pages
        self.clock = clock
    }

    public func matches(engine: String, langs: [String]) -> Bool {
        v == Self.currentVersion && self.engine == engine && self.langs == langs
    }

    public mutating func insert(_ lines: [InkLine], for key: String) {
        clock += 1
        pages[key] = InkPageEntry(lines: lines, used: clock)
    }

    /// Marks entries as recently used.
    public mutating func touch<Keys: Sequence>(_ keys: Keys) where Keys.Element == String {
        clock += 1
        for key in keys where pages[key] != nil {
            pages[key]?.used = clock
        }
    }

    /// Drops entries no page uses, except the `unusedLimit` most recently used of them.
    public mutating func prune(keeping inUse: Set<String>, unusedLimit: Int = InkIndex.unusedLimit) {
        let unused = pages.filter { !inUse.contains($0.key) }
        guard unused.count > unusedLimit else { return }
        let newestFirst = unused.sorted {
            $0.value.used != $1.value.used ? $0.value.used > $1.value.used : $0.key < $1.key
        }
        for (key, _) in newestFirst.dropFirst(unusedLimit) {
            pages[key] = nil
        }
    }
}

/// Reads and writes `<directory>/<notebookID>.json`. The app passes
/// `Library/Caches/FindIndex/<space>`: never the notebook's own folder.
public struct InkIndexStore: Sendable {
    public let fileURL: URL

    public init(directory: URL, notebookID: String) {
        // The id names one file inside `directory`, whatever it contains.
        let safe = notebookID
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        fileURL = directory.appendingPathComponent("\(safe).json", isDirectory: false)
    }

    /// An empty index when there is no file, or it is unreadable, or it was written by another
    /// version, engine or language set (that file is removed).
    public func load(engine: String, langs: [String]) -> InkIndex {
        let empty = InkIndex(engine: engine, langs: langs)
        guard let data = try? Data(contentsOf: fileURL) else { return empty }
        guard let index = try? JSONDecoder().decode(InkIndex.self, from: data),
              index.matches(engine: engine, langs: langs)
        else {
            delete()
            return empty
        }
        return index
    }

    /// Atomic: a reader sees the old file or the new one.
    public func save(_ index: InkIndex) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(index).write(to: fileURL, options: .atomic)
    }

    /// For when the notebook is deleted.
    public func delete() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
