import Foundation

/// Saved viewport position for an open notebook tab.
/// `hasOffset == false` means the tab has not recorded a custom scroll position yet
/// and should open pinned to the top at fit-width zoom.
public struct TabViewport: Codable, Equatable, Sendable {
    public var page: Int
    public var zoom: Double
    public var offsetX: Double
    public var offsetY: Double
    public var hasOffset: Bool

    public init(
        page: Int = 0,
        zoom: Double = 0,
        offsetX: Double = 0,
        offsetY: Double = 0,
        hasOffset: Bool = false
    ) {
        self.page = max(0, page)
        self.zoom = zoom.isFinite && zoom > 0 ? zoom : 0
        self.offsetX = offsetX.isFinite ? offsetX : 0
        self.offsetY = offsetY.isFinite ? offsetY : 0
        self.hasOffset = hasOffset
    }
}

/// One open tab in the strip. Light metadata stays around even when the tab's heavy
/// document/tiles/undo state is evicted to save iPad RAM.
public struct TabRecord: Equatable, Identifiable, Sendable {
    public let id: String
    public var title: String
    public var viewport: TabViewport
    public var dirty: Bool
    public var cloudUnsaved: Bool
    public var loaded: Bool
    public var lastUsedOrder: Int

    public init(
        id: String,
        title: String,
        viewport: TabViewport = TabViewport(),
        dirty: Bool = false,
        cloudUnsaved: Bool = false,
        loaded: Bool = false,
        lastUsedOrder: Int = 0
    ) {
        self.id = id
        self.title = title.isEmpty ? "Untitled" : title
        self.viewport = viewport
        self.dirty = dirty
        self.cloudUnsaved = cloudUnsaved
        self.loaded = loaded
        self.lastUsedOrder = lastUsedOrder
    }

    public var hasUnsavedIndicator: Bool {
        dirty || cloudUnsaved
    }
}

/// Serializable tab entry stored across app launches.
public struct PersistedTab: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var viewport: TabViewport

    public init(id: String, title: String, viewport: TabViewport = TabViewport()) {
        self.id = id
        self.title = title
        self.viewport = viewport
    }
}

/// Serializable snapshot of the open tab strip and which tab was active.
public struct PersistedTabs: Codable, Equatable, Sendable {
    public var version: Int
    public var activeId: String?
    public var tabs: [PersistedTab]
    /// Tab ids, most recently shown first (decides which tabs stay loaded after a relaunch).
    public var recent: [String]?
    /// The editor was on screen (not the Library) when this was written.
    public var editorShown: Bool?

    public init(
        version: Int = 1,
        activeId: String? = nil,
        tabs: [PersistedTab] = [],
        recent: [String]? = nil,
        editorShown: Bool? = nil
    ) {
        self.version = version
        self.activeId = activeId
        self.tabs = tabs
        self.recent = recent
        self.editorShown = editorShown
    }
}

public struct TabOpenOutcome: Equatable, Sendable {
    public let isNew: Bool
    public let needsReload: Bool
    public let evictedIds: [String]
}

public struct TabActivateOutcome: Equatable, Sendable {
    public let found: Bool
    public let needsReload: Bool
    public let evictedIds: [String]
    /// The tab that was active before (nil when none, or when it is the same tab).
    public var previousActiveId: String? = nil
}

public struct TabCloseOutcome: Equatable, Sendable {
    public let closed: Bool
    public let wasActive: Bool
    public let nextActiveId: String?
}

/// Pure state machine for the open document tabs: ordering, deduplication,
/// LRU memory eviction (active + at most 2 recent = 3 loaded), memory warning eviction,
/// keyboard tab switching, and relaunch persistence.
public struct TabStoreState: Equatable, Sendable {
    /// Active tab plus at most 2 recently used tabs stay fully loaded in memory.
    public static let maxLoadedTabs = 3

    public private(set) var tabs: [TabRecord] = []
    public private(set) var activeId: String?
    private var clock = 0

    public init() {}

    public var activeTab: TabRecord? {
        guard let activeId else { return nil }
        return tabs.first { $0.id == activeId }
    }

    public var activeIndex: Int? {
        guard let activeId else { return nil }
        return tabs.firstIndex { $0.id == activeId }
    }

    public var loadedIds: [String] {
        tabs.filter(\.loaded).map(\.id)
    }

    public func contains(_ id: String) -> Bool {
        tabs.contains { $0.id == id }
    }

    public func record(for id: String) -> TabRecord? {
        tabs.first { $0.id == id }
    }

    /// Open a notebook in the tab strip. If already open, focuses its existing tab without duplicating.
    /// Marks the tab loaded and evicts least-recently-used non-active loaded tabs over `maxLoadedTabs`.
    @discardableResult
    public mutating func open(
        id: String,
        title: String,
        viewport: TabViewport? = nil
    ) -> TabOpenOutcome {
        let cleanTitle = Self.normalizedTitle(title)
        if let index = tabs.firstIndex(where: { $0.id == id }) {
            let needsReload = !tabs[index].loaded
            if !cleanTitle.isEmpty {
                tabs[index].title = cleanTitle
            }
            if let viewport {
                tabs[index].viewport = viewport
            }
            tabs[index].loaded = true
            tabs[index].lastUsedOrder = nextClock()
            activeId = id
            let evicted = enforceLoadedBudget()
            return TabOpenOutcome(isNew: false, needsReload: needsReload, evictedIds: evicted)
        }

        let record = TabRecord(
            id: id,
            title: cleanTitle,
            viewport: viewport ?? TabViewport(),
            dirty: false,
            cloudUnsaved: false,
            loaded: true,
            lastUsedOrder: nextClock()
        )
        tabs.append(record)
        activeId = id
        let evicted = enforceLoadedBudget()
        return TabOpenOutcome(isNew: true, needsReload: false, evictedIds: evicted)
    }

    /// Switch focus to an existing tab. Returns `needsReload == true` when the tab was evicted
    /// and its document must be reloaded from disk.
    @discardableResult
    public mutating func activate(id: String) -> TabActivateOutcome {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else {
            return TabActivateOutcome(found: false, needsReload: false, evictedIds: [])
        }
        let previous = activeId == id ? nil : activeId
        let needsReload = !tabs[index].loaded
        activeId = id
        tabs[index].loaded = true
        tabs[index].lastUsedOrder = nextClock()
        let evicted = enforceLoadedBudget()
        return TabActivateOutcome(found: true, needsReload: needsReload, evictedIds: evicted, previousActiveId: previous)
    }

    /// Makes `id` the active tab without loading it (the Library is on screen). Returns false when unknown.
    @discardableResult
    public mutating func activateWithoutLoading(id: String) -> Bool {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return false }
        activeId = id
        tabs[index].lastUsedOrder = nextClock()
        return true
    }

    /// Tab ids, most recently shown first.
    public var recentIds: [String] {
        tabs.sorted { $0.lastUsedOrder > $1.lastUsedOrder }.map(\.id)
    }

    /// `Cmd+1…8` go to that tab; `Cmd+9` always goes to the last one (as in browsers and the web app).
    public func tabId(forShortcutNumber number: Int) -> String? {
        guard number >= 1, number <= 9, !tabs.isEmpty else { return nil }
        if number == 9 { return tabs[tabs.count - 1].id }
        let index = number - 1
        guard tabs.indices.contains(index) else { return nil }
        return tabs[index].id
    }

    /// Maps a hardware keyboard digit key (`"1"`…`"9"`) to its 1-based tab number.
    public static func shortcutNumber(forKey key: String) -> Int? {
        guard key.count == 1, let digit = Int(key), digit >= 1, digit <= 9 else { return nil }
        return digit
    }

    /// Returns the next (`+1`, `Ctrl+Tab`) or previous (`-1`, `Ctrl+Shift+Tab`) tab ID, wrapping around.
    public func cycledTabId(delta: Int) -> String? {
        guard let current = activeIndex else { return recentIds.first }
        guard tabs.count > 1 else { return nil }
        let step = delta >= 0 ? 1 : -1
        let next = (current + step + tabs.count) % tabs.count
        return tabs[next].id
    }

    /// Close a tab. If it was active, selects the tab at the same index (right neighbour),
    /// or the new last tab if it was rightmost, or nil if no tabs remain.
    @discardableResult
    public mutating func close(id: String) -> TabCloseOutcome {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else {
            return TabCloseOutcome(closed: false, wasActive: false, nextActiveId: activeId)
        }
        let wasActive = activeId == id
        tabs.remove(at: index)
        if wasActive {
            if tabs.isEmpty {
                activeId = nil
            } else {
                let nextIndex = min(index, tabs.count - 1)
                activeId = tabs[nextIndex].id
            }
        }
        return TabCloseOutcome(closed: true, wasActive: wasActive, nextActiveId: activeId)
    }

    /// Evict every non-active loaded tab in response to an iOS memory warning.
    @discardableResult
    public mutating func evictForMemoryWarning() -> [String] {
        var evicted: [String] = []
        for index in tabs.indices where tabs[index].loaded && tabs[index].id != activeId {
            tabs[index].loaded = false
            evicted.append(tabs[index].id)
        }
        return evicted
    }

    /// Mark a tab unloaded (for example if reloading it failed).
    public mutating func markEvicted(id: String) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[index].loaded = false
    }

    /// Mark a tab loaded again without making it active (an eviction whose save failed keeps
    /// the document in memory, so nothing unsaved is dropped).
    public mutating func markLoaded(id: String) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[index].loaded = true
    }

    public mutating func updateViewport(id: String, viewport: TabViewport) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[index].viewport = viewport
    }

    public mutating func updateTitle(id: String, title: String) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let clean = Self.normalizedTitle(title)
        if !clean.isEmpty {
            tabs[index].title = clean
        }
    }

    public mutating func updateDirty(id: String, dirty: Bool) {
        // Unchanged values are not written: the tab bar observes this state and every stroke reports.
        guard let index = tabs.firstIndex(where: { $0.id == id }), tabs[index].dirty != dirty else { return }
        tabs[index].dirty = dirty
    }

    public mutating func updateCloudUnsaved(id: String, unsaved: Bool) {
        guard let index = tabs.firstIndex(where: { $0.id == id }), tabs[index].cloudUnsaved != unsaved else { return }
        tabs[index].cloudUnsaved = unsaved
    }

    /// TAB-11: drag a tab to another place in the strip. `index` is clamped; the active tab,
    /// loaded state and recency are unchanged. Returns false when nothing moved.
    @discardableResult
    public mutating func move(id: String, to index: Int) -> Bool {
        guard let from = tabs.firstIndex(where: { $0.id == id }) else { return false }
        let target = min(max(0, index), tabs.count - 1)
        guard target != from else { return false }
        let tab = tabs.remove(at: from)
        tabs.insert(tab, at: target)
        return true
    }

    /// Remove tabs whose notebooks were trashed or deleted. Returns the removed IDs.
    @discardableResult
    public mutating func removeTabs(ids: Set<String>) -> [String] {
        guard !ids.isEmpty else { return [] }
        var removed: [String] = []
        let previousActiveIndex = activeIndex
        var activeWasRemoved = false
        let removedIndices = tabs.indices.filter { ids.contains(tabs[$0].id) }
        tabs.removeAll { tab in
            if ids.contains(tab.id) {
                removed.append(tab.id)
                if tab.id == activeId { activeWasRemoved = true }
                return true
            }
            return false
        }
        if activeWasRemoved {
            if tabs.isEmpty {
                activeId = nil
            } else if let previousActiveIndex {
                // Tabs removed to the left of the active one shift its right neighbour left.
                let shift = removedIndices.filter { $0 < previousActiveIndex }.count
                activeId = tabs[min(max(0, previousActiveIndex - shift), tabs.count - 1)].id
            } else {
                activeId = tabs.first?.id
            }
        }
        return removed
    }

    public mutating func clearAll() {
        tabs.removeAll()
        activeId = nil
    }

    /// Build a persistence snapshot for relaunch restore.
    public func persisted(editorShown: Bool? = nil) -> PersistedTabs {
        PersistedTabs(
            version: 1,
            activeId: activeId,
            tabs: tabs.map { PersistedTab(id: $0.id, title: $0.title, viewport: $0.viewport) },
            recent: recentIds,
            editorShown: editorShown
        )
    }

    /// Restore open tabs from a saved snapshot.
    /// Restored tabs start unloaded (`loaded = false`); the caller loads only the returned active tab.
    @discardableResult
    public mutating func restore(
        from persisted: PersistedTabs,
        existingIds: Set<String>? = nil,
        titlesById: [String: String] = [:]
    ) -> String? {
        guard persisted.version == 1 else {
            clearAll()
            return nil
        }
        var seen = Set<String>()
        var restored: [TabRecord] = []
        for item in persisted.tabs {
            guard LocalLayout.isSafeId(item.id) else { continue }
            if let existingIds, !existingIds.contains(item.id) { continue }
            guard seen.insert(item.id).inserted else { continue }
            let resolvedTitle = titlesById[item.id] ?? item.title
            restored.append(
                TabRecord(
                    id: item.id,
                    title: Self.normalizedTitle(resolvedTitle),
                    viewport: item.viewport,
                    dirty: false,
                    cloudUnsaved: false,
                    loaded: false,
                    lastUsedOrder: 0
                )
            )
        }
        // Keep the last-shown order, so the tabs that stay loaded after a relaunch are the recent ones.
        let recent = persisted.recent ?? []
        for index in restored.indices {
            if let rank = recent.firstIndex(of: restored[index].id) {
                restored[index].lastUsedOrder = recent.count - rank
            }
        }
        clock = recent.count
        tabs = restored
        if let savedActive = persisted.activeId, restored.contains(where: { $0.id == savedActive }) {
            activeId = savedActive
        } else {
            activeId = restored.first?.id
        }
        return activeId
    }

    public static func encodePersisted(_ persisted: PersistedTabs) -> Data? {
        try? JSONEncoder().encode(persisted)
    }

    public static func decodePersisted(_ data: Data) -> PersistedTabs? {
        try? JSONDecoder().decode(PersistedTabs.self, from: data)
    }

    private mutating func enforceLoadedBudget() -> [String] {
        let loadedIndices = tabs.indices.filter { tabs[$0].loaded }
        guard loadedIndices.count > Self.maxLoadedTabs else { return [] }
        let excess = loadedIndices.count - Self.maxLoadedTabs
        let candidates = loadedIndices
            .filter { tabs[$0].id != activeId }
            .sorted { tabs[$0].lastUsedOrder < tabs[$1].lastUsedOrder }
        var evicted: [String] = []
        for index in candidates.prefix(excess) {
            tabs[index].loaded = false
            evicted.append(tabs[index].id)
        }
        return evicted
    }

    private mutating func nextClock() -> Int {
        clock += 1
        return clock
    }

    private static func normalizedTitle(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled" : trimmed
    }
}
