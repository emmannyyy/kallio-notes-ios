import Foundation
import XoppCore

/// Page bookmarks (PDF-10, `specs/outline-bookmarks.md` §5). Ported from the iPad's
/// `BookmarkStore`: a bookmark belongs to the page object, so it follows its page through moves,
/// reorders, duplicates and undo. Indexes are only ever written to storage, rewritten on every
/// page change (`save`).
///
/// A `.kallio` notebook keeps its bookmarks in the file: every change goes to `persist`, which
/// `NotebookDocument.updateBookmarks` writes into the manifest. An imported `.xopp`, PDF or
/// untitled notebook also keeps the UserDefaults copy under `xw-bookmarks:` (do not rename), and
/// still mirrors into the document so the first Save as `.kallio` keeps them.
final class MacBookmarkStore {
    static let prefix = "xw-bookmarks:"

    private struct Mark {
        let page: Page
        var label: String
    }

    private var marks: [ObjectIdentifier: Mark] = [:]
    private(set) var key = ""
    /// `save` before `load` would write an empty list over the stored bookmarks.
    private(set) var isLoaded = false
    private let defaults: UserDefaults
    /// Set for a notebook that stores bookmarks itself (`.kallio`).
    private var persist: (([String: String]) -> Void)?
    /// The import-only copy in UserDefaults. Off for `.kallio`, which has one source.
    private var mirrorsDefaults = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The storage key: the cloud notebook id, else the file name and page count.
    static func key(notebookId: String?, filename: String, count: Int) -> String {
        if let notebookId, !notebookId.isEmpty { return "id:\(notebookId)" }
        return "file:\(filename):\(count)"
    }

    // MARK: Loading

    /// A notebook that carries its own labels by page id. `defaultsKey` is the import-only copy.
    func load(
        pages: [Page],
        labelsByPageId stored: [String: String],
        defaultsKey: String?,
        persist: @escaping ([String: String]) -> Void
    ) {
        marks.removeAll()
        key = defaultsKey ?? ""
        self.persist = persist
        mirrorsDefaults = defaultsKey != nil
        if let defaultsKey { read(defaultsKey, pages: pages) }
        for page in pages {
            if let label = stored[page.id] { marks[ObjectIdentifier(page)] = Mark(page: page, label: label) }
        }
        isLoaded = true
    }

    /// Bookmarks kept only in UserDefaults (the tests, and a notebook with no file yet).
    func load(key: String, pages: [Page]) {
        load(pages: pages, labelsByPageId: [:], defaultsKey: key) { _ in }
        persist = nil
    }

    /// Drops everything, so a closed notebook leaves nothing behind.
    func unload() {
        marks.removeAll()
        key = ""
        persist = nil
        mirrorsDefaults = false
        isLoaded = false
    }

    /// Once an untitled or imported notebook is saved as `.kallio`, the file owns its bookmarks.
    func stopMirroringDefaults() {
        mirrorsDefaults = false
    }

    private func read(_ key: String, pages: [Page]) {
        guard let list = defaults.array(forKey: Self.prefix + key) as? [[Any]] else { return }
        for entry in list {
            guard entry.count == 2, let index = (entry[0] as? NSNumber)?.intValue,
                  pages.indices.contains(index) else { continue }
            let page = pages[index]
            if marks[ObjectIdentifier(page)] == nil {
                marks[ObjectIdentifier(page)] = Mark(page: page, label: entry[1] as? String ?? "")
            }
        }
    }

    // MARK: Reading

    func has(_ page: Page) -> Bool { marks[ObjectIdentifier(page)] != nil }
    func label(_ page: Page) -> String? { marks[ObjectIdentifier(page)]?.label }

    /// Bookmarked page indexes, in page order.
    func indexes(in pages: [Page]) -> [Int] {
        pages.indices.filter { has(pages[$0]) }
    }

    /// Bookmarks by page id, as a `.kallio` manifest stores them.
    func labelsByPageId(pages: [Page]) -> [String: String] {
        var out: [String: String] = [:]
        for page in pages {
            if let label = label(page) { out[page.id] = label }
        }
        return out
    }

    // MARK: Editing

    /// Add (with `label`) or, with `label` nil, remove a bookmark, and save.
    func set(_ page: Page, label: String?, pages: [Page]) {
        if let label {
            marks[ObjectIdentifier(page)] = Mark(page: page, label: label)
        } else {
            marks.removeValue(forKey: ObjectIdentifier(page))
        }
        save(pages: pages)
    }

    func toggle(_ page: Page, pages: [Page]) {
        set(page, label: has(page) ? nil : "", pages: pages)
    }

    /// Mark a page without writing anywhere (a screenshot's seed data).
    func mark(_ page: Page, label: String = "") {
        marks[ObjectIdentifier(page)] = Mark(page: page, label: label)
    }

    /// `changePagePaper` replaces `document.pages[index]` with a newly allocated `Page` that keeps
    /// the old `page.id`. Re-key those marks by id, so the bookmark stays on its page.
    func relink(pages: [Page]) {
        var byId: [String: ObjectIdentifier] = [:]
        for (object, mark) in marks { byId[mark.page.id] = object }
        for page in pages where marks[ObjectIdentifier(page)] == nil {
            guard let old = byId[page.id], let mark = marks[old] else { continue }
            marks.removeValue(forKey: old)
            marks[ObjectIdentifier(page)] = Mark(page: page, label: mark.label)
        }
    }

    /// Write the current page indexes, at `newKey` when it changed.
    func save(pages: [Page], key newKey: String? = nil) {
        guard isLoaded else { return }
        relink(pages: pages)
        persist?(labelsByPageId(pages: pages))
        guard mirrorsDefaults else { return }
        let target = newKey ?? key
        let list: [[Any]] = pages.enumerated().compactMap { index, page in
            guard let label = label(page) else { return nil }
            return [index, label]
        }
        if !key.isEmpty, target != key {
            defaults.removeObject(forKey: Self.prefix + key)
        }
        key = target
        if list.isEmpty {
            defaults.removeObject(forKey: Self.prefix + target)
        } else {
            defaults.set(list, forKey: Self.prefix + target)
        }
    }
}
