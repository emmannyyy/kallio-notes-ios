import XCTest
import XoppCore
@testable import KallioMac

final class EditorStateTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let name = "EditorStateTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testDefaultsMatchTheIPad() {
        let state = EditorState(defaults: freshDefaults())
        XCTAssertEqual(state.tool, .pen)
        XCTAssertEqual(state.penColor, Rgba(r: 0x33, g: 0x33, b: 0xcc))
        XCTAssertEqual(state.penWidth, 0.85)
        XCTAssertEqual(state.penType, .ball)
        XCTAssertEqual(state.highlighterColor, Rgba(r: 255, g: 255, b: 0))
        XCTAssertEqual(state.highlighterWidth, 8.5)
        XCTAssertEqual(state.eraserMode, .stroke)
        XCTAssertEqual(state.stabilizer, .light)
        XCTAssertEqual(state.penPresets, defaultPenPresets)
        XCTAssertTrue(state.selectLasso)
    }

    func testInkSettingsPersistAcrossInstances() {
        let defaults = freshDefaults()
        let state = EditorState(defaults: defaults)
        state.penColor = Rgba(r: 255, g: 0, b: 0)
        state.setInkWidth(2.26)
        state.eraserMode = .standard
        state.tool = .highlighter
        state.setInkColor(Rgba(r: 0, g: 255, b: 0))
        let again = EditorState(defaults: defaults)
        XCTAssertEqual(again.penColor, Rgba(r: 255, g: 0, b: 0))
        XCTAssertEqual(again.penWidth, 2.26)
        XCTAssertEqual(again.eraserMode, .standard)
        XCTAssertEqual(again.highlighterColor, Rgba(r: 0, g: 255, b: 0))
        XCTAssertEqual(defaults.string(forKey: prefPenColor), "#ff0000")
    }

    func testWidthIsClampedToTheToolRange() {
        let state = EditorState(defaults: freshDefaults())
        state.setInkWidth(50)
        XCTAssertEqual(state.penWidth, penWidthRange.max)
        state.tool = .highlighter
        state.setInkWidth(0.1)
        XCTAssertEqual(state.highlighterWidth, highlighterWidthRange.min)
    }

    func testClickSelectsThenTogglesThePopover() {
        let state = EditorState(defaults: freshDefaults())
        state.click(.eraser)
        XCTAssertEqual(state.tool, .eraser)
        XCTAssertFalse(state.toolPopoverOpen)
        state.click(.eraser)
        XCTAssertTrue(state.toolPopoverOpen)
        state.click(.eraser)
        XCTAssertFalse(state.toolPopoverOpen)
        state.click(.eraser)
        state.click(.pen)
        XCTAssertEqual(state.tool, .pen)
        XCTAssertFalse(state.toolPopoverOpen, "switching tools closes the popover")
    }

    func testInkPropertiesFollowTheTool() {
        let state = EditorState(defaults: freshDefaults())
        XCTAssertEqual(state.inkWidth, 0.85)
        state.tool = .highlighter
        XCTAssertEqual(state.inkWidth, 8.5)
        XCTAssertEqual(state.inkPresets, defaultHighlighterPresets)
    }

    func testInkStyleSetterWritesTheActiveToolAndSaves() {
        let defaults = freshDefaults()
        let state = EditorState(defaults: defaults)
        state.setInkStyle(.dashdot)
        XCTAssertEqual(state.penStyle, .dashdot)
        XCTAssertEqual(EditorState(defaults: defaults).penStyle, .dashdot)

        state.tool = .highlighter
        state.setInkStyle(.dot)
        XCTAssertEqual(state.highlighterStyle, .dot)
        XCTAssertEqual(state.penStyle, .dashdot, "the pen keeps its own style")
        XCTAssertEqual(EditorState(defaults: defaults).highlighterStyle, .dot)
    }

    func testInkPresetColourSetterWritesTheActiveTool() {
        let defaults = freshDefaults()
        let state = EditorState(defaults: defaults)
        state.setInkPresetColor(at: 1, Rgba(r: 12, g: 34, b: 56))
        XCTAssertEqual(state.inkPresets.colors[1], Rgba(r: 12, g: 34, b: 56))
        XCTAssertEqual(state.penPresets.colors[1], Rgba(r: 12, g: 34, b: 56))
        XCTAssertEqual(state.highlighterPresets.colors[1], defaultHighlighterPresets.colors[1])
        XCTAssertEqual(EditorState(defaults: defaults).penPresets.colors[1], Rgba(r: 12, g: 34, b: 56))

        state.tool = .highlighter
        state.setInkPresetColor(at: 0, Rgba(r: 1, g: 2, b: 3))
        XCTAssertEqual(state.highlighterPresets.colors[0], Rgba(r: 1, g: 2, b: 3))
        // An index past the end is ignored rather than trapping.
        state.setInkPresetColor(at: 9, Rgba(r: 4, g: 5, b: 6))
        XCTAssertEqual(state.highlighterPresets.colors.count, defaultHighlighterPresets.colors.count)
    }

    func testInkPresetSizeSetterWritesTheActiveTool() {
        let defaults = freshDefaults()
        let state = EditorState(defaults: defaults)
        state.setInkPresetSize(at: 0, 2.26)
        XCTAssertEqual(state.penPresets.sizes[0], 2.26)
        XCTAssertEqual(EditorState(defaults: defaults).penPresets.sizes[0], 2.26)

        state.tool = .highlighter
        state.setInkPresetSize(at: 2, 12)
        XCTAssertEqual(state.highlighterPresets.sizes[2], 12)
        XCTAssertEqual(state.penPresets.sizes[2], defaultPenPresets.sizes[2])
        // Clamped to the tool's own range.
        state.setInkPresetSize(at: 0, 100)
        XCTAssertEqual(state.highlighterPresets.sizes[0], highlighterWidthRange.max)
        XCTAssertEqual(EditorState(defaults: defaults).highlighterPresets.sizes[0], highlighterWidthRange.max)
    }

    func testInkColourIsAlwaysOpaque() {
        let state = EditorState(defaults: freshDefaults())
        state.setInkColor(Rgba(r: 10, g: 20, b: 30, a: 40))
        XCTAssertEqual(state.penColor, Rgba(r: 10, g: 20, b: 30, a: 255))
    }

    func testToolbarHiddenPersists() {
        let defaults = freshDefaults()
        let state = EditorState(defaults: defaults)
        XCTAssertFalse(state.barHidden, "the bar starts visible")
        state.barHidden = true
        XCTAssertEqual(defaults.string(forKey: prefToolbarHidden), "1")
        XCTAssertTrue(EditorState(defaults: defaults).barHidden)
        state.barHidden = false
        XCTAssertEqual(defaults.string(forKey: prefToolbarHidden), "0")
        XCTAssertFalse(EditorState(defaults: defaults).barHidden)
    }

    func testUndoAndRedoStartUnavailable() {
        let state = EditorState(defaults: freshDefaults())
        XCTAssertFalse(state.canUndo)
        XCTAssertFalse(state.canRedo)
    }
}
