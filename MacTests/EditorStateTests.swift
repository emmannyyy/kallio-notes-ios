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
}
