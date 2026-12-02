import Foundation
import XCTest
@testable import XoppSync

private extension TabStoreState {
    /// Marks tabs loaded without touching their recent order.
    mutating func markLoadedForTest(_ ids: [String]) -> Bool {
        for id in ids { markLoaded(id: id) }
        return ids.allSatisfy { record(for: $0)?.loaded == true }
    }
}

final class TabManagerTests: XCTestCase {
    private let id1 = "11111111-1111-4111-8111-111111111111"
    private let id2 = "22222222-2222-4222-8222-222222222222"
    private let id3 = "33333333-3333-4333-8333-333333333333"
    private let id4 = "44444444-4444-4444-8444-444444444444"
    private let id5 = "55555555-5555-4555-8555-555555555555"

    func testMoveReordersWithoutChangingActiveOrLoadedState() {
        var state = TabStoreState()
        state.open(id: id1, title: "A")
        state.open(id: id2, title: "B")
        state.open(id: id3, title: "C")
        let before = state.tabs.map(\.loaded)
        XCTAssertTrue(state.move(id: id3, to: 0))
        XCTAssertEqual(state.tabs.map(\.id), [id3, id1, id2])
        XCTAssertEqual(state.activeId, id3)
        XCTAssertEqual(state.tabs.map(\.loaded), [before[2], before[0], before[1]])
        XCTAssertTrue(state.move(id: id3, to: 99))
        XCTAssertEqual(state.tabs.map(\.id), [id1, id2, id3])
        XCTAssertFalse(state.move(id: id3, to: 2))
        XCTAssertFalse(state.move(id: "missing", to: 0))
    }

    func testOpenAddsTabsAndDeduplicatesExistingNotebook() {
        var state = TabStoreState()
        let first = state.open(id: id1, title: "Physics")
        XCTAssertTrue(first.isNew)
        XCTAssertFalse(first.needsReload)
        XCTAssertTrue(first.evictedIds.isEmpty)
        XCTAssertEqual(state.activeId, id1)
        XCTAssertEqual(state.tabs.map(\.id), [id1])

        let second = state.open(id: id2, title: "Chemistry")
        XCTAssertTrue(second.isNew)
        XCTAssertEqual(state.activeId, id2)
        XCTAssertEqual(state.tabs.map(\.id), [id1, id2])

        // Re-opening id1 focuses the existing tab instead of duplicating.
        let dup = state.open(id: id1, title: "Physics Notes")
        XCTAssertFalse(dup.isNew)
        XCTAssertFalse(dup.needsReload)
        XCTAssertEqual(state.activeId, id1)
        XCTAssertEqual(state.tabs.map(\.id), [id1, id2])
        XCTAssertEqual(state.record(for: id1)?.title, "Physics Notes")
    }

    func testLruEvictionKeepsActivePlusTwoMostRecentLoaded() {
        var state = TabStoreState()
        _ = state.open(id: id1, title: "One")
        _ = state.open(id: id2, title: "Two")
        _ = state.open(id: id3, title: "Three")
        XCTAssertEqual(state.loadedIds, [id1, id2, id3])

        // Touch tab 1 so tab 2 becomes least recently used.
        let touch = state.activate(id: id1)
        XCTAssertTrue(touch.found)
        XCTAssertFalse(touch.needsReload)
        XCTAssertTrue(touch.evictedIds.isEmpty)

        // Opening a 4th tab must evict tab 2 (oldest non-active), keeping 3, 1, 4 loaded.
        let fourth = state.open(id: id4, title: "Four")
        XCTAssertEqual(fourth.evictedIds, [id2])
        XCTAssertEqual(Set(state.loadedIds), Set([id1, id3, id4]))
        XCTAssertEqual(state.tabs.count, 4)
        XCTAssertEqual(state.record(for: id2)?.loaded, false)

        // Opening a 5th tab must evict tab 3, keeping 1, 4, 5 loaded.
        let fifth = state.open(id: id5, title: "Five")
        XCTAssertEqual(fifth.evictedIds, [id3])
        XCTAssertEqual(Set(state.loadedIds), Set([id1, id4, id5]))
        XCTAssertEqual(state.tabs.count, 5)
    }

    func testActivatingEvictedTabRequestsReloadAndPreservesViewport() {
        var state = TabStoreState()
        _ = state.open(id: id1, title: "One")
        let savedViewport = TabViewport(page: 4, zoom: 1.75, offsetX: 42, offsetY: 1820, hasOffset: true)
        state.updateViewport(id: id1, viewport: savedViewport)
        _ = state.open(id: id2, title: "Two")
        _ = state.open(id: id3, title: "Three")
        let fourth = state.open(id: id4, title: "Four")
        XCTAssertEqual(fourth.evictedIds, [id1])
        XCTAssertEqual(state.record(for: id1)?.loaded, false)
        XCTAssertEqual(state.record(for: id1)?.viewport, savedViewport)

        // Activating evicted tab 1 must flag needsReload, evict LRU tab 2, and preserve viewport.
        let reactivated = state.activate(id: id1)
        XCTAssertTrue(reactivated.found)
        XCTAssertTrue(reactivated.needsReload)
        XCTAssertEqual(reactivated.evictedIds, [id2])
        XCTAssertEqual(state.activeId, id1)
        XCTAssertEqual(state.record(for: id1)?.loaded, true)
        XCTAssertEqual(state.record(for: id1)?.viewport, savedViewport)
        XCTAssertEqual(Set(state.loadedIds), Set([id1, id3, id4]))
    }

    func testMemoryWarningEvictsAllNonActiveTabs() {
        var state = TabStoreState()
        _ = state.open(id: id1, title: "One")
        _ = state.open(id: id2, title: "Two")
        _ = state.open(id: id3, title: "Three")
        state.updateViewport(id: id1, viewport: TabViewport(page: 2, zoom: 1.2, offsetX: 0, offsetY: 600, hasOffset: true))
        XCTAssertEqual(state.activeId, id3)

        let evicted = state.evictForMemoryWarning()
        XCTAssertEqual(Set(evicted), Set([id1, id2]))
        XCTAssertEqual(state.loadedIds, [id3])
        XCTAssertEqual(state.tabs.count, 3)
        XCTAssertEqual(state.record(for: id1)?.viewport.page, 2)
    }

    func testCloseSelectsAdjacentTabOrNilWhenEmpty() {
        var state = TabStoreState()
        _ = state.open(id: id1, title: "One")
        _ = state.open(id: id2, title: "Two")
        _ = state.open(id: id3, title: "Three")
        _ = state.activate(id: id2)

        // Closing active middle tab picks right neighbour (id3).
        let closeMiddle = state.close(id: id2)
        XCTAssertTrue(closeMiddle.closed)
        XCTAssertTrue(closeMiddle.wasActive)
        XCTAssertEqual(closeMiddle.nextActiveId, id3)
        XCTAssertEqual(state.activeId, id3)

        // Closing inactive left tab keeps id3 active.
        let closeInactive = state.close(id: id1)
        XCTAssertTrue(closeInactive.closed)
        XCTAssertFalse(closeInactive.wasActive)
        XCTAssertEqual(closeInactive.nextActiveId, id3)

        // Closing last remaining tab empties the strip.
        let closeLast = state.close(id: id3)
        XCTAssertTrue(closeLast.closed)
        XCTAssertTrue(closeLast.wasActive)
        XCTAssertNil(closeLast.nextActiveId)
        XCTAssertTrue(state.tabs.isEmpty)
    }

    func testCloseRightmostActiveTabSelectsLeftNeighbour() {
        var state = TabStoreState()
        _ = state.open(id: id1, title: "One")
        _ = state.open(id: id2, title: "Two")
        let outcome = state.close(id: id2)
        XCTAssertEqual(outcome.nextActiveId, id1)
        XCTAssertEqual(state.activeId, id1)
    }

    func testKeyboardShortcutsAndCycleWrapAround() {
        var state = TabStoreState()
        _ = state.open(id: id1, title: "One")
        _ = state.open(id: id2, title: "Two")
        _ = state.open(id: id3, title: "Three")

        XCTAssertEqual(TabStoreState.shortcutNumber(forKey: "1"), 1)
        XCTAssertEqual(TabStoreState.shortcutNumber(forKey: "9"), 9)
        XCTAssertNil(TabStoreState.shortcutNumber(forKey: "0"))
        XCTAssertNil(TabStoreState.shortcutNumber(forKey: "a"))

        XCTAssertEqual(state.tabId(forShortcutNumber: 1), id1)
        XCTAssertEqual(state.tabId(forShortcutNumber: 2), id2)
        XCTAssertEqual(state.tabId(forShortcutNumber: 3), id3)
        XCTAssertNil(state.tabId(forShortcutNumber: 4))

        // Active is id3 (index 2); Ctrl+Tab wraps to id1, Ctrl+Shift+Tab goes to id2.
        XCTAssertEqual(state.cycledTabId(delta: 1), id1)
        XCTAssertEqual(state.cycledTabId(delta: -1), id2)

        _ = state.activate(id: id1)
        XCTAssertEqual(state.cycledTabId(delta: -1), id3)
        XCTAssertEqual(state.cycledTabId(delta: 1), id2)
    }

    func testPersistenceRoundTripFiltersDeletedAndStartsUnloaded() throws {
        var original = TabStoreState()
        _ = original.open(id: id1, title: "Old Title 1")
        original.updateViewport(id: id1, viewport: TabViewport(page: 3, zoom: 1.5, offsetX: 12, offsetY: 980, hasOffset: true))
        _ = original.open(id: id2, title: "Notebook 2")
        _ = original.open(id: id3, title: "Notebook 3")
        _ = original.activate(id: id2)

        let data = try XCTUnwrap(TabStoreState.encodePersisted(original.persisted()))
        let decoded = try XCTUnwrap(TabStoreState.decodePersisted(data))

        // Simulate relaunch where id2 was deleted externally and id1 was renamed.
        var restored = TabStoreState()
        let active = restored.restore(
            from: decoded,
            existingIds: Set([id1, id3]),
            titlesById: [id1: "Renamed 1", id3: "Notebook 3"]
        )
        XCTAssertEqual(active, id1)
        XCTAssertEqual(restored.tabs.map(\.id), [id1, id3])
        XCTAssertEqual(restored.record(for: id1)?.title, "Renamed 1")
        XCTAssertEqual(restored.record(for: id1)?.viewport, TabViewport(page: 3, zoom: 1.5, offsetX: 12, offsetY: 980, hasOffset: true))
        // Restored tabs start unloaded until activated.
        XCTAssertTrue(restored.loadedIds.isEmpty)
    }

    func testRemoveDeletedTabsUpdatesActiveSelection() {
        var state = TabStoreState()
        _ = state.open(id: id1, title: "One")
        _ = state.open(id: id2, title: "Two")
        _ = state.open(id: id3, title: "Three")
        _ = state.activate(id: id2)

        let removed = state.removeTabs(ids: Set([id2]))
        XCTAssertEqual(removed, [id2])
        XCTAssertEqual(state.tabs.map(\.id), [id1, id3])
        XCTAssertEqual(state.activeId, id3)
    }

    func testCommandNineGoesToTheLastTabLikeTheWeb() {
        var state = TabStoreState()
        XCTAssertNil(state.tabId(forShortcutNumber: 9))
        let ids = [id1, id2, id3, id4, id5]
        for (index, id) in ids.enumerated() {
            _ = state.open(id: id, title: "T\(index)")
        }
        XCTAssertEqual(state.tabId(forShortcutNumber: 9), id5)
        XCTAssertEqual(state.tabId(forShortcutNumber: 5), id5)
        XCTAssertNil(state.tabId(forShortcutNumber: 6))
        XCTAssertNil(state.tabId(forShortcutNumber: 0))
        XCTAssertNil(state.tabId(forShortcutNumber: 10))
    }

    func testRelaunchKeepsTheRecentOrderSoEvictionStillDropsTheOldestShown() throws {
        var original = TabStoreState()
        for id in [id1, id2, id3, id4] {
            _ = original.open(id: id, title: id)
        }
        // Shown order, most recent first: 1, 4, 3, 2.
        _ = original.activate(id: id1)
        let data = try XCTUnwrap(TabStoreState.encodePersisted(original.persisted(editorShown: true)))
        let decoded = try XCTUnwrap(TabStoreState.decodePersisted(data))
        XCTAssertEqual(decoded.recent, [id1, id4, id3, id2])
        XCTAssertEqual(decoded.editorShown, true)

        var restored = TabStoreState()
        XCTAssertEqual(restored.restore(from: decoded), id1)
        XCTAssertTrue(restored.loadedIds.isEmpty)
        XCTAssertEqual(restored.recentIds, [id1, id4, id3, id2])
        // Loading every tab again evicts the one shown longest ago before the relaunch (2), then 3.
        _ = restored.activate(id: id1)
        XCTAssertTrue(restored.markLoadedForTest([id2, id3, id4]))
        let evicted = restored.activate(id: id1).evictedIds
        XCTAssertEqual(evicted, [id2])
    }

    func testOlderSnapshotsWithoutRecentOrEditorFlagStillDecode() throws {
        let json = #"{"version":1,"activeId":"\#(id2)","tabs":[{"id":"\#(id1)","title":"A","viewport":{"page":0,"zoom":0,"offsetX":0,"offsetY":0,"hasOffset":false}},{"id":"\#(id2)","title":"B","viewport":{"page":2,"zoom":1.5,"offsetX":0,"offsetY":300,"hasOffset":true}}]}"#
        let decoded = try XCTUnwrap(TabStoreState.decodePersisted(Data(json.utf8)))
        XCTAssertNil(decoded.recent)
        XCTAssertNil(decoded.editorShown)
        var state = TabStoreState()
        XCTAssertEqual(state.restore(from: decoded), id2)
        XCTAssertEqual(state.record(for: id2)?.viewport.page, 2)
    }

    func testUnknownVersionJunkAndDuplicatesAreIgnored() {
        var state = TabStoreState()
        _ = state.open(id: id1, title: "One")
        XCTAssertNil(state.restore(from: PersistedTabs(version: 2, activeId: id1, tabs: [PersistedTab(id: id1, title: "x")])))
        XCTAssertTrue(state.tabs.isEmpty)
        XCTAssertNil(TabStoreState.decodePersisted(Data("{".utf8)))

        let messy = PersistedTabs(
            activeId: "gone",
            tabs: [
                PersistedTab(id: id1, title: "  "),
                PersistedTab(id: id1, title: "dup"),
                PersistedTab(id: "../escape", title: "bad"),
                PersistedTab(id: id2, title: "Two"),
            ]
        )
        XCTAssertEqual(state.restore(from: messy), id1)
        XCTAssertEqual(state.tabs.map(\.id), [id1, id2])
        XCTAssertEqual(state.record(for: id1)?.title, "Untitled")
    }

    func testFailedEvictionCanBeMarkedLoadedAgain() {
        var state = TabStoreState()
        for id in [id1, id2, id3, id4] {
            _ = state.open(id: id, title: id)
        }
        XCTAssertEqual(state.record(for: id1)?.loaded, false)
        state.markLoaded(id: id1)
        XCTAssertEqual(state.record(for: id1)?.loaded, true)
        XCTAssertEqual(state.activeId, id4)
        // The next budget check evicts it again (it is still the least recent).
        let next = state.activate(id: id2)
        XCTAssertEqual(next.evictedIds, [id1])
    }

    func testCycleFromNoActiveTabGoesToTheMostRecent() {
        var state = TabStoreState()
        XCTAssertNil(state.cycledTabId(delta: 1))
        _ = state.open(id: id1, title: "One")
        XCTAssertNil(state.cycledTabId(delta: 1), "one tab: nothing to cycle to")
        _ = state.open(id: id2, title: "Two")
        _ = state.activate(id: id1)
        _ = state.close(id: id1)
        XCTAssertEqual(state.activeId, id2)
        _ = state.close(id: id2)
        XCTAssertNil(state.activeId)
    }

    func testRemovingTabsLeftOfTheActiveOnePicksItsRightNeighbour() {
        var state = TabStoreState()
        for id in [id1, id2, id3, id4, id5] {
            _ = state.open(id: id, title: id)
        }
        _ = state.activate(id: id3)
        // [1, 2, 3, 4, 5] with 3 active; trash 1 and 3: the right neighbour of 3 is 4.
        let removed = state.removeTabs(ids: Set([id1, id3]))
        XCTAssertEqual(Set(removed), Set([id1, id3]))
        XCTAssertEqual(state.tabs.map(\.id), [id2, id4, id5])
        XCTAssertEqual(state.activeId, id4)
        // Removing the active rightmost tab falls back to the new last tab.
        _ = state.activate(id: id5)
        state.removeTabs(ids: Set([id5]))
        XCTAssertEqual(state.activeId, id4)
    }
}
