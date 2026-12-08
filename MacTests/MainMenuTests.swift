import AppKit
import XCTest
@testable import KallioMac

final class MainMenuTests: XCTestCase {
    func testTopLevelTitles() {
        let menu = MainMenu.make()
        XCTAssertEqual(
            menu.items.compactMap { $0.submenu?.title },
            ["Kallio Notes", "File", "Edit", "View", "Navigation", "Journal", "Tools", "Window", "Help"]
        )
    }

    func testKeyCommands() {
        let items = Self.allItems(MainMenu.make())
        let expected: [(key: String, modifiers: NSEvent.ModifierFlags, action: String)] = [
            ("n", [.command], "newDocument:"),
            ("n", [.command, .shift], "newWhiteboard:"),
            ("o", [.command], "openDocument:"),
            ("s", [.command], "saveDocument:"),
            ("f", [.command], "showFind:"),
            ("z", [.command], "undo:"),
            ("z", [.command, .shift], "redo:"),
            ("+", [.command], "zoomIn:"),
            ("=", [.command], "zoomIn:"),
            ("-", [.command], "zoomOut:"),
            ("0", [.command], "zoomActualSize:"),
        ]

        for command in expected {
            let found = items.contains { item in
                guard let action = item.action else { return false }
                return item.keyEquivalent == command.key
                    && item.keyEquivalentModifierMask == command.modifiers
                    && NSStringFromSelector(action) == command.action
            }
            XCTAssertTrue(
                found,
                "No item with \(command.key) \(command.modifiers) -> \(command.action)"
            )
        }
    }

    /// Walks every submenu, so an item nested in "Open Recent" is found too.
    private static func allItems(_ menu: NSMenu) -> [NSMenuItem] {
        menu.items + menu.items.compactMap(\.submenu).flatMap(allItems)
    }
}
