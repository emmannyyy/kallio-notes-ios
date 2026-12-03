import XCTest

/// Phase 2 QA coverage for Gestures (3-finger swipe right, Pencil double-tap & squeeze via DEBUG hook),
/// Hardware Keyboard Shortcuts, Page Jump, Space+drag, Escape dismissal, and Accessibility.
/// Covers: GES-04, GES-08, GES-09, KEY-01, KEY-02, KEY-03, KEY-04, KEY-05, KEY-06, ZOM-06, ZOM-07, A11-02, A11-03, A11-04.
final class QAGesturesKeyboardA11yTests: XCTestCase {
    // MARK: - GES-04 (Three-finger swipe right redoes)

    func testGES04_ThreeFingerSwipeLeftUndoesAndRightRedoes() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplay", "touch-swipe-right"])
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0) == [1] }, debug.label)
    }

    // MARK: - GES-08 (Apple Pencil double-tap via DEBUG hook)

    func testGES08_PencilDoubleTapAllActions() {
        let (app, debug) = QAHelpers.launchCanvas(extra: [
            "-xwReplayActions",
            "pencil-tap-eraser,pencil-tap-eraser,pencil-tap-previous,pencil-tap-color,pencil-tap-ink,pencil-tap-ignore",
        ])

        // 1. switchEraser: Pen -> Eraser -> Pen
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertEqual(QAHelpers.json(debug.label)["tool"] as? String, "eraser", "GES-08 switchEraser -> eraser")
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 2)
        XCTAssertEqual(QAHelpers.json(debug.label)["tool"] as? String, "pen", "GES-08 switchEraser -> back to pen")

        // 2. switchPrevious: switch to highlighter, then eraser, then double-tap returns to highlighter
        app.buttons["tool-highlighter"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["tool"] as? String == "highlighter" })
        app.buttons["tool-eraser"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["tool"] as? String == "eraser" })
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 3)
        XCTAssertEqual(QAHelpers.json(debug.label)["tool"] as? String, "highlighter", "GES-08 switchPrevious -> highlighter")

        // Switch back to Pen for colour & ink palette checks.
        app.buttons["tool-pen"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["tool"] as? String == "pen" })

        // 3. showColorPalette: opens palette and tapping Red changes penColor
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 4)
        let red = app.buttons["palette-color-red"]
        XCTAssertTrue(red.waitForExistence(timeout: 5), "GES-08 colour palette did not appear")
        red.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["penColor"] as? String) == "#ff0000" }, debug.label)

        // 4. showInkAttributes: opens ink size palette and tapping Thick (slot 2) sets 2.26 pt
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 5)
        let thick = app.buttons["ink-size-2"]
        XCTAssertTrue(thick.waitForExistence(timeout: 5), "GES-08 ink attributes palette did not appear")
        thick.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { abs(QAHelpers.number($0, "penWidth") - 2.26) < 0.01 }, debug.label)

        // 5. ignore: leaves tool and palettes unchanged
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 6)
        XCTAssertEqual(QAHelpers.json(debug.label)["tool"] as? String, "pen")
        XCTAssertFalse(app.buttons["palette-color-red"].exists)
        XCTAssertFalse(app.buttons["ink-size-2"].exists)
    }

    // MARK: - GES-09 (Apple Pencil Pro squeeze via DEBUG hook)

    func testGES09_PencilProSqueezeOpensToolPaletteAndHonoursIgnore() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplayActions", "pencil-squeeze-ignore,pencil-squeeze"])

        // Ignore leaves palette closed.
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertFalse(app.buttons["palette-tool-eraser"].exists, "GES-09 ignore must not open palette")

        // Squeeze opens tool palette; tapping Eraser switches tool.
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 2)
        let eraserChoice = app.buttons["palette-tool-eraser"]
        XCTAssertTrue(eraserChoice.waitForExistence(timeout: 5), "GES-09 squeeze tool palette did not open")
        eraserChoice.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["tool"] as? String == "eraser" }, debug.label)
    }

    // MARK: - KEY-01 (Single-letter tool shortcuts)

    func testKEY01_SingleKeyToolShortcutsSwitchAllTools() {
        let (app, debug) = QAHelpers.launchCanvas()
        let bindings: [(String, String)] = [
            ("h", "highlighter"),
            ("e", "eraser"),
            ("s", "select"),
            ("t", "text"),
            ("a", "shape"),
            ("l", "laser"),
            ("v", "select"),
            ("p", "pen"),
        ]
        for (key, expected) in bindings {
            QAHelpers.typeKey(app, key, modifierFlags: [])
            XCTAssertTrue(
                QAHelpers.waitUntil(debug, timeout: 6) { $0["tool"] as? String == expected },
                "KEY-01 key '\(key)' expected tool '\(expected)', got: \(debug.label)"
            )
        }
        // Holding Command modifier must not fire single-key shortcut.
        QAHelpers.typeKey(app, "h", modifierFlags: .command)
        usleep(200_000)
        XCTAssertEqual(QAHelpers.json(debug.label)["tool"] as? String, "pen", "KEY-01 Cmd+H must not switch to highlighter")
    }

    // MARK: - KEY-02 (Cmd+Z / Cmd+Shift+Z)

    func testKEY02_CommandZUndoesAndCommandShiftZRedoes() {
        let (app, debug) = QAHelpers.launchCanvas()
        QAHelpers.enableFingerDraws(app, debug: debug)
        QAHelpers.dragCanvas(app)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0) == [1] }, debug.label)

        QAHelpers.typeKey(app, "z", modifierFlags: .command)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0) == [0] }, debug.label)

        QAHelpers.typeKey(app, "z", modifierFlags: [.command, .shift])
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0) == [1] }, debug.label)
    }

    // MARK: - KEY-04 (Cmd+C, Cmd+V, Cmd+X, Delete)

    func testKEY04_CopyPasteCutAndDeleteKeyboardShortcuts() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplay", "select-ready"])
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "selected") == 1 }, debug.label)

        // Cmd+C then Cmd+V duplicates the selected stroke.
        QAHelpers.typeKey(app, "c", modifierFlags: .command)
        usleep(150_000)
        QAHelpers.typeKey(app, "v", modifierFlags: .command)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0) == [2] }, debug.label)

        // Delete removes the newly pasted (selected) stroke.
        QAHelpers.pressSystemKey(app, .delete)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0) == [1] }, debug.label)

        // Re-select and Cmd+X cuts it.
        app.buttons["run-replay"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "selected") >= 1 }, debug.label)
        let countBeforeCut = QAHelpers.strokes(QAHelpers.json(debug.label)).first ?? 0
        QAHelpers.typeKey(app, "x", modifierFlags: .command)
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            (QAHelpers.strokes($0).first ?? -1) < countBeforeCut
        }, debug.label)
    }

    // MARK: - KEY-05 (Cmd+=, Cmd+-, Cmd+0 zoom)

    func testKEY05_ZoomKeyboardShortcutsInOutAndFit() {
        let (app, debug) = QAHelpers.launchCanvas()
        let fitZoom = QAHelpers.number(QAHelpers.json(debug.label), "zoom")
        XCTAssertGreaterThan(fitZoom, 0.2)

        QAHelpers.typeKey(app, "=", modifierFlags: .command)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.number($0, "zoom") > fitZoom + 0.05 }, debug.label)
        let zoomedIn = QAHelpers.number(QAHelpers.json(debug.label), "zoom")

        QAHelpers.typeKey(app, "-", modifierFlags: .command)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.number($0, "zoom") < zoomedIn - 0.05 }, debug.label)

        QAHelpers.typeKey(app, "=", modifierFlags: .command)
        QAHelpers.typeKey(app, "=", modifierFlags: .command)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.number($0, "zoom") > fitZoom + 0.1 }, debug.label)

        QAHelpers.typeKey(app, "0", modifierFlags: .command)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { abs(QAHelpers.number($0, "zoom") - fitZoom) < 0.04 }, debug.label)
    }

    // MARK: - KEY-03 (Missing Cmd+W / Cmd+T / Cmd+S)

    func testKEY03_CommandWClosesActiveTab() {
        let app = QAHelpers.launchLibrary(preview: true, reset: true)
        let card = app.buttons["Open Kinematics worksheet"]
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        card.tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.settledReady($0) })

        QAHelpers.typeKey(app, "w", modifierFlags: .command)
        XCTAssertTrue(
            app.buttons["new-notebook"].waitForExistence(timeout: 4),
            "KEY-03: Cmd+W must close the active tab"
        )
    }

    // MARK: - KEY-06 (Keyboard shortcuts cheatsheet '?')

    func testKEY06_QuestionMarkOpensKeyboardShortcutsCheatsheet() {
        let (app, debug) = QAHelpers.launchCanvas()
        QAHelpers.typeKey(app, "?", modifierFlags: .shift)
        let cheatsheet = app.staticTexts["Keyboard shortcuts"].waitForExistence(timeout: 3)
            || app.navigationBars["Keyboard shortcuts"].exists
            || app.otherElements["shortcuts-sheet"].exists
        XCTAssertTrue(cheatsheet, "KEY-06: Pressing '?' must open the Keyboard Shortcuts cheatsheet")
        // It lists the live bindings with their keys.
        XCTAssertTrue(app.cells["shortcut-Undo"].waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertEqual(app.cells["shortcut-Undo"].label, "Undo, ⌘Z")
        XCTAssertEqual(app.cells["shortcut-Select"].label, "Select, S or V")
        XCTAssertFalse(app.cells["shortcut-Test key e"].exists, "debug-only test keys are not listed")
        app.buttons["shortcuts-done"].tap()
        XCTAssertTrue(app.navigationBars["Keyboard shortcuts"].waitForNonExistence(timeout: 5))

        // Also in the File menu; the editor's keys work again once it is closed.
        QAHelpers.openFileMenuItem(app, "Keyboard shortcuts")
        XCTAssertTrue(app.navigationBars["Keyboard shortcuts"].waitForExistence(timeout: 5))
        app.buttons["shortcuts-done"].tap()
        XCTAssertTrue(app.navigationBars["Keyboard shortcuts"].waitForNonExistence(timeout: 5))
        QAHelpers.typeKey(app, "h")
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 6) { $0["tool"] as? String == "highlighter" }, debug.label)
    }

    // MARK: - ZOM-06 (Space+drag pan)

    func testZOM06_SpaceDragPansWithoutDrawing() {
        // XCUITest cannot hold Space through a drag, so the replay sets the state Space-down sets
        // (`pressesBegan` → `setSpacePan(true)`) and Space-up clears.
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPages", "5", "-xwReplayActions", "space-down,space-up"])
        QAHelpers.enableFingerDraws(app, debug: debug)
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["spacePan"] as? Bool == true }, debug.label)
        let beforeOffset = QAHelpers.number(QAHelpers.json(debug.label), "offsetY")
        let beforeStrokes = QAHelpers.strokes(QAHelpers.json(debug.label)).reduce(0, +)
        let scroll = app.scrollViews["document-scroll"]
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            abs(QAHelpers.number(report, "offsetY") - beforeOffset) > 10 && report["settled"] as? Bool == true
        }, "ZOM-06: Space+drag must pan: \(debug.label)")
        XCTAssertEqual(QAHelpers.strokes(QAHelpers.json(debug.label)).reduce(0, +), beforeStrokes, "ZOM-06: Space+drag must not draw: \(debug.label)")

        // Space up: the same finger drag draws again.
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 2)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["spacePan"] as? Bool == false }, debug.label)
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0).reduce(0, +) == beforeStrokes + 1 }, debug.label)
    }

    // MARK: - ZOM-07 (Page jump via Go button and hardware Return key)

    func testZOM07_PageJumpViaGoButtonKeepsEditorFocus() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPages", "6", "-xwReplay", "end-editing"])
        let field = app.textFields["Go to page"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("4")
        let goButton = app.buttons["Go to page"]
        let winH = app.windows.firstMatch.frame.height
        if goButton.waitForExistence(timeout: 2),
           goButton.frame.width > 1,
           goButton.frame.minY > 0,
           goButton.frame.maxY <= winH {
            goButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        if !QAHelpers.waitUntil(debug, timeout: 3) { QAHelpers.intValue($0, "page") == 4 } {
            // Earlier app.typeKey(...) tests toggle the simulator into hardware-keyboard mode,
            // collapsing inputAccessoryView ("Go") (Issue #39) and breaking XCUITest's element hit-point
            // calculation while a numberPad UITextField is focused. Tapping run-replay by coordinate
            // invokes view.endEditing(true) -> PageJumpField.textFieldDidEndEditing -> commit() -> onEndEditing().
            let replay = app.buttons["run-replay"]
            XCTAssertTrue(replay.waitForExistence(timeout: 5))
            replay.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 10) {
                QAHelpers.intValue($0, "replayStep") >= 1 && $0["replayDone"] as? Bool == true
            }, debug.label)
        }
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "page") == 4 }, debug.label)

        // Focus returned to editor: single-key shortcut works right away.
        QAHelpers.typeKey(app, "h", modifierFlags: [])
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 6) { $0["tool"] as? String == "highlighter" }, debug.label)
    }

    func testZOM07_PageJumpViaHardwareReturnKey() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPages", "6"])
        let field = app.textFields["Go to page"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("5\r")
        XCTAssertTrue(
            QAHelpers.waitUntil(debug, timeout: 4) { QAHelpers.intValue($0, "page") == 5 },
            "ZOM-07: Typing a page number and pressing Return must jump directly to page 5: \(debug.label)"
        )
    }

    // MARK: - A11-02 (Escape dismisses popovers and dialogs)

    func testA1102_EscapeDismissesSharePopover() {
        let (app, _) = QAHelpers.launchCanvas()
        app.buttons["toolbar-share"].tap()
        XCTAssertTrue(app.buttons["share-action-pdf"].waitForExistence(timeout: 5))
        QAHelpers.pressSystemKey(app, .escape)
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: app.buttons["share-action-pdf"])], timeout: 5),
            .completed
        )
    }

    func testA1102_EscapeDismissesPenOptionsPopoverAndMoreToolsMenu() {
        let (app, _) = QAHelpers.launchCanvas()
        // Open Pen options popover, then press Escape.
        app.buttons["tool-pen"].tap()
        XCTAssertTrue(app.buttons["pen-fountain"].waitForExistence(timeout: 5))
        QAHelpers.pressSystemKey(app, .escape)
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: app.buttons["pen-fountain"])], timeout: 3),
            .completed,
            "A11-02: Escape must dismiss Pen options popover"
        )
        // Open More tools popover, then press Escape.
        app.buttons["more-tools"].tap()
        XCTAssertTrue(app.buttons["tool-laser"].waitForExistence(timeout: 5))
        QAHelpers.pressSystemKey(app, .escape)
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: app.buttons["tool-laser"])], timeout: 3),
            .completed,
            "A11-02: Escape must dismiss More tools popover"
        )
    }

    // MARK: - A11-03 (WCAG AA >= 4.5:1 contrast in Light and Dark modes)

    func testA1103_EditorBarChromeMeetsWCAGAAInLightAndDark() {
        for (mode, args) in [("light", []), ("dark", ["-xwDark", "1"])] {
            let (app, debug) = QAHelpers.launchCanvas(extra: args)
            let colors = QAHelpers.json(debug.label)["uiColors"] as? [String: String] ?? [:]
            let bar = colors["bar"] ?? ""
            let ink = colors["ink"] ?? ""
            let muted = colors["muted"] ?? ""
            let accent = colors["accent"] ?? ""
            let onAccent = colors["onAccent"] ?? ""
            let pop = colors["pop"] ?? ""

            XCTAssertGreaterThanOrEqual(QAHelpers.contrastRatio(ink, bar), 4.5, "A11-03 \(mode) ink/bar (\(ink) on \(bar))")
            XCTAssertGreaterThanOrEqual(QAHelpers.contrastRatio(muted, bar), 4.5, "A11-03 \(mode) muted/bar (\(muted) on \(bar))")
            XCTAssertGreaterThanOrEqual(QAHelpers.contrastRatio(ink, pop), 4.5, "A11-03 \(mode) ink/pop (\(ink) on \(pop))")
            // #ffffff on #3b6bf0 (UI_SPEC dark accent since 2 Dec) is 4.62:1, WCAG AA.
            XCTAssertGreaterThanOrEqual(QAHelpers.contrastRatio(onAccent, accent), 4.5, "A11-03 \(mode) onAccent/accent (\(onAccent) on \(accent))")
            app.terminate()
        }
    }

    func testA1103_LibraryDarkAccentMeetsWCAGAAWithWhiteForeground() {
        let (_, debug) = QAHelpers.launchCanvas(extra: ["-xwDark", "1"])
        let colors = QAHelpers.json(debug.label)["uiColors"] as? [String: String] ?? [:]
        let libAccent = colors["libAccent"] ?? ""
        let ratio = QAHelpers.contrastRatio("#ffffff", libAccent)
        XCTAssertGreaterThanOrEqual(
            ratio,
            4.5,
            "A11-03: Library dark accent \(libAccent) with white text has contrast \(String(format: "%.2f", ratio)):1 (< 4.5:1 AA)"
        )
    }

    // MARK: - A11-04 (Popovers/drawers toggle cleanly without hanging animations)

    func testA1104_PopoversAndPageSidebarToggleInstantlyWithoutHanging() {
        let (app, _) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPages", "3"])
        app.buttons["toolbar-pages"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["page-sidebar"].waitForExistence(timeout: 2))
        app.buttons["Close pages"].tap()
        XCTAssertFalse(app.descendants(matching: .any)["page-sidebar"].exists)

        app.buttons["tool-pen"].tap()
        XCTAssertTrue(app.buttons["pen-fountain"].waitForExistence(timeout: 2))
        app.buttons["tool-pen"].tap()
        XCTAssertFalse(app.buttons["pen-fountain"].exists)
    }
}
