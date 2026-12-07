import XCTest

/// #82 / #83: the editor toolbar and the Library header and grid at narrow widths: portrait with
/// the Library sidebar open, and an iPadOS 26 window resized by its corner (Split View ½ to 375 pt).
/// Every control lies inside the window, nothing overlaps, and controls that do not fit are
/// reachable from More tools.
///
/// Named `ZZ…` so it runs last: a resized window stays windowed for the rest of the simulator
/// session (the test makes it large again at the end; the QA scripts also reinstall the app).
final class ZZWindowLayoutTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private let toolbarIds = [
        "toolbar-documents", "toolbar-pages", "tool-options", "tool-pen", "tool-highlighter", "tool-eraser",
        "tool-shapes", "tool-text", "tool-select", "more-tools", "undo", "redo", "cloud-status", "zoom",
        "toolbar-find", "toolbar-share",
    ]
    private let tools = ["pen", "highlighter", "eraser", "shape", "text", "select"]
    private let toolBarIds = ["pen": "tool-pen", "highlighter": "tool-highlighter", "eraser": "tool-eraser",
                              "shape": "tool-shapes", "text": "tool-text", "select": "tool-select"]

    // MARK: - Library, portrait, sidebar open (#83 part 1)

    func testLibraryPortraitWithSidebarFits() {
        let app = QAHelpers.launchLibrary(preview: true, reset: true)
        XCUIDevice.shared.orientation = .portrait
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        ensureFullScreen(app)
        defer { XCUIDevice.shared.orientation = .landscapeLeft }
        let toggle = app.buttons["sidebar-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        toggle.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        let window = app.windows.firstMatch.frame
        assertLibraryFits(app, window: window, label: "portrait+sidebar")
        shot("library-portrait-sidebar")
        // The + New pill keeps its word at this width (it was truncated to "+ N…").
        let new = app.buttons["new-notebook"]
        XCTAssertGreaterThanOrEqual(new.frame.width, 60, "\(new.frame)")
    }

    // MARK: - Resized window (#82, #83 part 2)

    func testNarrowWindowsKeepToolbarAndLibraryInside() throws {
        let app = QAHelpers.launchLibrary(preview: true, reset: true)
        app.buttons["Open Kinematics worksheet"].tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { QAHelpers.settledReady($0) }, debug.label)

        ensureFullScreen(app)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let screen = springboard.coordinate(withNormalizedOffset: .zero)
        let full = app.windows.firstMatch.frame
        defer { ensureFullScreen(app) }

        var reached: [Int] = []
        for target in [600.0, 500.0, 375.0] {
            let window = resize(app, screen: screen, toWidth: target)
            guard window.width < full.width - 40 else {
                throw XCTSkip("This simulator does not resize app windows (windowed apps off): \(window)")
            }
            reached.append(Int(window.width))
            XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 10) { QAHelpers.settledReady($0) }, debug.label)
            assertToolbarFits(app, debug: debug, window: window, label: "\(Int(window.width)) pt")
            shot("editor-\(Int(window.width))")
            app.buttons["more-tools"].tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            shot("editor-more-\(Int(window.width))")
            app.buttons["more-tools"].tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
            assertFoldedToolsReachable(app, debug: debug, window: window, label: "\(Int(window.width)) pt")

            app.buttons["toolbar-documents"].tap()
            XCTAssertTrue(app.buttons["new-notebook"].waitForExistence(timeout: 10))
            RunLoop.current.run(until: Date().addingTimeInterval(0.8))
            assertLibraryFits(app, window: window, label: "\(Int(window.width)) pt")
            shot("library-\(Int(window.width))")
            let back = app.buttons["return-to-editor"]
            XCTAssertTrue(back.waitForExistence(timeout: 5))
            back.tap()
            XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 15) { QAHelpers.settledReady($0) }, debug.label)
        }
        XCTAssertTrue(reached.contains { $0 <= 420 }, "Never reached a phone-sized window: \(reached)")
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: - Assertions

    private func assertToolbarFits(_ app: XCUIApplication, debug: XCUIElement, window: CGRect, label: String) {
        var frames: [(String, CGRect)] = []
        for id in toolbarIds {
            let element = id == "cloud-status"
                ? app.descendants(matching: .any)[id].firstMatch : app.buttons[id]
            guard element.exists, !element.frame.isEmpty else { continue }
            let frame = element.frame
            XCTAssertTrue(element.isHittable, "\(label): \(id) not hittable \(frame)")
            XCTAssertGreaterThanOrEqual(frame.minX, window.minX - 0.5, "\(label): \(id) left of the window \(frame) \(window)")
            XCTAssertLessThanOrEqual(frame.maxX, window.maxX + 0.5, "\(label): \(id) right of the window \(frame) \(window)")
            let inset = frame.insetBy(dx: 1, dy: 1)
            for (other, rect) in frames where inset.intersects(rect) {
                XCTFail("\(label): \(id) \(frame) overlaps \(other) \(rect)")
            }
            frames.append((id, inset))
        }
        let jump = app.textFields["Go to page"]
        if jump.exists, !jump.frame.isEmpty {
            let inset = jump.frame.insetBy(dx: 1, dy: 1)
            XCTAssertLessThanOrEqual(jump.frame.maxX, window.maxX + 0.5, "\(label): page jump \(jump.frame)")
            for (other, rect) in frames where inset.intersects(rect) {
                XCTFail("\(label): page jump \(jump.frame) overlaps \(other) \(rect)")
            }
        }
        for id in ["toolbar-documents", "tool-pen", "more-tools", "zoom", "toolbar-share"] {
            XCTAssertTrue(app.buttons[id].exists, "\(label): \(id) missing")
        }
        // iPadOS 26 window controls sit in the top-left corner of a resizable window.
        assertClearOfWindowControls(app, ids: toolbarIds + ["tab-add"], label: label)
        print("WINDOW \(label) fold=\(QAHelpers.intValue(QAHelpers.json(debug.label), "toolbarFold")) " +
              frames.map { "\($0.0)=\(Int($0.1.minX))..\(Int($0.1.maxX))" }.joined(separator: " "))
    }

    /// Every tool, Undo and Redo is on the bar or in More tools, and picking one there works.
    private func assertFoldedToolsReachable(_ app: XCUIApplication, debug: XCUIElement, window: CGRect, label: String) {
        let onBar = Set(tools.filter { app.buttons[toolBarIds[$0]!].exists })
        let historyOnBar = app.buttons["undo"].exists && app.buttons["redo"].exists
        let more = app.buttons["more-tools"]
        more.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 5) { ($0["morePopoverVisible"] as? Bool) == true }, debug.label)
        for tool in tools where !onBar.contains(tool) {
            let row = app.buttons["more-tool-\(tool)"]
            XCTAssertTrue(row.exists && row.isHittable, "\(label): \(tool) is neither on the bar nor in More")
            XCTAssertLessThanOrEqual(row.frame.maxX, window.maxX + 0.5, "\(label): More row \(tool) \(row.frame)")
        }
        if !historyOnBar {
            XCTAssertTrue(app.buttons["undo"].exists && app.buttons["redo"].exists, "\(label): Undo/Redo not in More")
        }
        let latex = app.buttons["more-latex"]
        XCTAssertTrue(latex.exists && latex.frame.maxY <= window.maxY + 0.5, "\(label): More list runs off the window \(latex.frame)")
        // Pick a folded tool from the list: it becomes the active tool and More shows it.
        if let folded = tools.last(where: { !onBar.contains($0) }) {
            app.buttons["more-tool-\(folded)"].tap()
            XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 5) {
                ($0["tool"] as? String) == folded && ($0["morePopoverVisible"] as? Bool) == false
            }, "\(label): \(debug.label)")
            XCTAssertEqual(more.value as? String, "selected", label)
            app.buttons["tool-pen"].tap()
            XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 5) { ($0["tool"] as? String) == "pen" }, debug.label)
            // Text and Select open their options pill on selection; close it with a second pen tap if open.
        } else {
            more.tap()
        }
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 5) { ($0["morePopoverVisible"] as? Bool) == false }, debug.label)
    }

    private func assertLibraryFits(_ app: XCUIApplication, window: CGRect, label: String) {
        var frames: [(String, CGRect)] = []
        let header = ["sidebar-toggle", "sort-menu", "new-notebook", "library-more", "return-to-editor", "open-settings"]
        for id in header {
            let element = app.buttons[id]
            guard element.exists, !element.frame.isEmpty else { continue }
            let frame = element.frame
            XCTAssertGreaterThanOrEqual(frame.minX, window.minX - 0.5, "\(label): \(id) \(frame)")
            XCTAssertLessThanOrEqual(frame.maxX, window.maxX + 0.5, "\(label): \(id) \(frame) window \(window)")
            XCTAssertLessThanOrEqual(frame.height, 50, "\(label): \(id) wrapped \(frame)")
            let inset = frame.insetBy(dx: 1, dy: 1)
            for (other, rect) in frames where inset.intersects(rect) {
                XCTFail("\(label): \(id) \(frame) overlaps \(other) \(rect)")
            }
            frames.append((id, inset))
        }
        assertClearOfWindowControls(app, ids: header + ["Select"], label: label)
        let select = app.buttons["Select"].firstMatch
        XCTAssertTrue(select.exists, label)
        XCTAssertLessThanOrEqual(select.frame.height, 50, "\(label): Select wrapped \(select.frame)")
        XCTAssertLessThanOrEqual(select.frame.maxX, window.maxX + 0.5, "\(label): Select \(select.frame)")
        let search = app.textFields["Search"]
        XCTAssertTrue(search.exists, label)
        XCTAssertLessThanOrEqual(search.frame.maxX, window.maxX + 0.5, "\(label): search clipped \(search.frame)")
        // The header is one row (plus the search row when narrow): the grid starts near the top.
        let new = app.buttons["new-notebook"]
        XCTAssertLessThan(search.frame.minY - new.frame.maxY, 60, "\(label): empty space under the header \(new.frame) \(search.frame)")
        for title in ["Open Kinematics worksheet", "Open Marking notes"] {
            let card = app.buttons[title]
            guard card.exists, card.frame.minY < window.maxY else { continue }
            XCTAssertLessThanOrEqual(card.frame.maxX, window.maxX + 0.5, "\(label): \(title) cut off \(card.frame) \(window)")
            XCTAssertGreaterThanOrEqual(card.frame.minX, window.minX - 0.5, "\(label): \(title) \(card.frame)")
        }
    }

    // MARK: - Window resizing (iPadOS 26 windowed apps)

    private func resize(_ app: XCUIApplication, screen: XCUICoordinate, toWidth width: CGFloat) -> CGRect {
        var now = app.windows.firstMatch.frame
        for _ in 0..<3 where abs(now.width - width) > 30 {
            let corner = screen.withOffset(CGVector(dx: now.maxX - 6, dy: now.maxY - 6))
            corner.press(forDuration: 0.6, thenDragTo: screen.withOffset(CGVector(dx: now.minX + width + 6, dy: now.maxY - 6)))
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            now = app.windows.firstMatch.frame
        }
        print("WINDOW resized to \(now) (asked \(Int(width)))")
        return now
    }

    /// The iPadOS 26 window controls (close / minimise / zoom) of this app's window, when windowed.
    private var windowControls: XCUIElement {
        XCUIApplication(bundleIdentifier: "com.apple.springboard")
            .descendants(matching: .any)["window-controls:com.studyszn.xournal"]
    }

    /// No app control may sit under the window controls.
    private func assertClearOfWindowControls(_ app: XCUIApplication, ids: [String], label: String) {
        let controls = windowControls
        guard controls.exists, !controls.frame.isEmpty else { return }
        let rect = controls.frame
        for id in ids {
            let element = app.buttons[id].firstMatch
            guard element.exists, !element.frame.isEmpty else { continue }
            XCTAssertFalse(element.frame.insetBy(dx: 1, dy: 1).intersects(rect),
                           "\(label): \(id) \(element.frame) is under the window controls \(rect)")
        }
    }

    /// Makes the app window fill the screen again. iPadOS remembers a resized window per app and
    /// orientation, even across reinstalls, so every test here starts and ends full screen.
    private func ensureFullScreen(_ app: XCUIApplication) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let screen = springboard.coordinate(withNormalizedOffset: .zero)
        let size = XCUIScreen.main.screenshot().image.size
        func full() -> Bool {
            let now = app.windows.firstMatch.frame
            return now.width >= size.width - 2 && now.height >= size.height - 2
        }
        for attempt in 0..<3 where !full() {
            // The green Zoom control fills the screen.
            if windowControls.exists {
                windowControls.tap()
                let zoom = springboard.buttons["Zoom-button"]
                if zoom.waitForExistence(timeout: 2) { zoom.tap() }
                RunLoop.current.run(until: Date().addingTimeInterval(1.2))
            }
            if full() { break }
            // Fallback: move the window to the top-left by its top edge, then pull its corner out.
            var now = app.windows.firstMatch.frame
            if now.minX > 1 {
                screen.withOffset(CGVector(dx: now.midX, dy: now.minY + 4))
                    .press(forDuration: 0.6, thenDragTo: screen.withOffset(CGVector(dx: now.width / 2 + 1, dy: 4)))
                RunLoop.current.run(until: Date().addingTimeInterval(1))
                now = app.windows.firstMatch.frame
            }
            screen.withOffset(CGVector(dx: now.maxX - 6, dy: now.maxY - 6))
                .press(forDuration: 0.8, thenDragTo: screen.withOffset(CGVector(dx: size.width - 20, dy: now.maxY - 6)))
            RunLoop.current.run(until: Date().addingTimeInterval(1.2))
            print("WINDOW restore attempt \(attempt): \(app.windows.firstMatch.frame)")
        }
        print("WINDOW full screen: \(full()) \(app.windows.firstMatch.frame)")
    }
}
