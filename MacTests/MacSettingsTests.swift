import AppKit
import XCTest
import XoppCore
@testable import KallioMac

final class MacSettingsTests: XCTestCase {
    /// The appearance the test host had before a test, put back afterwards as a safety net.
    private var savedAppearance: NSAppearance?

    override func setUp() {
        super.setUp()
        savedAppearance = NSApp?.appearance
    }

    override func tearDown() {
        NSApp?.appearance = savedAppearance
        super.tearDown()
    }

    private func freshDefaults() -> UserDefaults {
        let name = "MacSettingsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testDefaultsMatchTheIPad() {
        let settings = MacSettings(defaults: freshDefaults())
        XCTAssertEqual(settings.penType, .ball)
        XCTAssertEqual(settings.stabilizer, .light)
        XCTAssertEqual(settings.appearance, .system)
        XCTAssertTrue(settings.squiggle, "scribble to erase is on until it is turned off")
        XCTAssertTrue(settings.holdToSnap)
        XCTAssertFalse(settings.hideToolbar)
    }

    func testEverySettingPersistsWithTheIPadsKeys() {
        let defaults = freshDefaults()
        let settings = MacSettings(defaults: defaults)
        settings.penType = .fountain
        settings.stabilizer = .strong
        settings.appearance = .dark
        settings.squiggle = false
        settings.holdToSnap = false
        settings.hideToolbar = true

        // The raw values the iPad and the web read.
        XCTAssertEqual(defaults.string(forKey: PrefKeys.penType), "fountain")
        XCTAssertEqual(defaults.string(forKey: PrefKeys.stabilizer), "strong")
        XCTAssertEqual(defaults.string(forKey: MacSettings.appearanceKey), "dark")
        XCTAssertEqual(defaults.string(forKey: PrefKeys.squiggle), "0")
        XCTAssertEqual(defaults.string(forKey: MacSettings.holdToSnapKey), "0")
        XCTAssertEqual(defaults.string(forKey: prefToolbarHidden), "1")

        let again = MacSettings(defaults: defaults)
        XCTAssertEqual(again.penType, .fountain)
        XCTAssertEqual(again.stabilizer, .strong)
        XCTAssertEqual(again.appearance, .dark)
        XCTAssertFalse(again.squiggle)
        XCTAssertFalse(again.holdToSnap)
        XCTAssertTrue(again.hideToolbar)
    }

    func testUnknownStoredAppearanceReadsAsSystem() {
        let defaults = freshDefaults()
        defaults.set("purple", forKey: MacSettings.appearanceKey)
        XCTAssertEqual(MacSettings(defaults: defaults).appearance, .system)
    }

    /// One post per change, counted with a block observer added after the model has read the store,
    /// so neither the read nor the settings window opening adds a notification.
    func testEachChangePostsOnce() {
        let defaults = freshDefaults()
        let settings = MacSettings(defaults: defaults)
        var posts = 0
        let observer = NotificationCenter.default.addObserver(
            forName: MacSettings.didChange,
            object: nil,
            queue: nil
        ) { _ in posts += 1 }
        addTeardownBlock { NotificationCenter.default.removeObserver(observer) }

        settings.penType = .fountain
        XCTAssertEqual(posts, 1)
        settings.stabilizer = .strong
        XCTAssertEqual(posts, 2)
        settings.appearance = .dark
        XCTAssertEqual(posts, 3)
        settings.squiggle = false
        XCTAssertEqual(posts, 4)
        settings.holdToSnap = false
        XCTAssertEqual(posts, 5)
        settings.hideToolbar = true
        XCTAssertEqual(posts, 6)
        // Reading the store back does not post: opening Settings must not start a change.
        settings.reload()
        XCTAssertEqual(posts, 6)
    }

    func testEditorStateReloadsFromTheSettingsChange() {
        let defaults = freshDefaults()
        let state = EditorState(defaults: defaults)
        let settings = MacSettings(defaults: defaults)

        settings.penType = .fountain
        settings.stabilizer = .strong
        settings.hideToolbar = true

        XCTAssertEqual(state.penType, .fountain)
        XCTAssertEqual(state.stabilizer, .strong)
        XCTAssertTrue(state.barHidden)
    }

    func testVersionLabel() {
        XCTAssertEqual(MacSettings.versionLabel, "0.1.0 (1)")
        XCTAssertTrue(MacSettings.versionLabel.contains("("))
    }
}
