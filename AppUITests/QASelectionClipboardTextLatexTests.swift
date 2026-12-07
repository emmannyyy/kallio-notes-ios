import XCTest

/// Phase 2 QA coverage for Selection (tap, lasso, resize, rotate, restyle), Clipboard (cut, external paste),
/// Text styling / shortcuts / wrap, and LaTeX edit-in-place & colour.
/// Covers: SEL-02, SEL-03, SEL-05, SEL-06, SEL-08, CLP-02, CLP-04, IMG-05, TXT-03, TXT-04, TXT-05, TXT-06, TEX-03, TEX-04.
final class QASelectionClipboardTextLatexTests: XCTestCase {
    // MARK: - SEL-02 & SEL-03 (Lasso & Tap Select)

    func testSEL03_TapSingleStrokeSelectsIt() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplay", "select-tap"])
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "selected") == 1 }, debug.label)
        XCTAssertTrue(app.buttons["selection-copy"].waitForExistence(timeout: 5), "SEL-03: selection action bar should appear")
    }

    func testSEL02_SelectOptionsAreTwoIconButtonsWithRectangleFirst() {
        let (app, _) = QAHelpers.launchCanvas()
        app.buttons["tool-select"].tap()
        let rect = app.buttons["select-rect"]
        if !rect.waitForExistence(timeout: 2) { app.buttons["tool-select"].tap() }
        XCTAssertTrue(rect.waitForExistence(timeout: 3))
        let lasso = app.buttons["select-lasso"]
        XCTAssertEqual(rect.label, "Rectangle select")
        XCTAssertEqual(lasso.label, "Lasso select")
        XCTAssertTrue(rect.isSelected, "Rectangle is the default shape")
        XCTAssertFalse(lasso.isSelected)
        for button in [rect, lasso] {
            XCTAssertGreaterThanOrEqual(button.frame.width, 43.5)
            XCTAssertGreaterThanOrEqual(button.frame.height, 43.5)
        }
        lasso.tap()
        if !lasso.waitForExistence(timeout: 2) { app.buttons["tool-select"].tap() }
        XCTAssertTrue(lasso.waitForExistence(timeout: 3))
        XCTAssertTrue(lasso.isSelected)
        XCTAssertFalse(rect.isSelected)
    }

    func testSEL02_LassoEnclosesOnlyTargetStroke() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplay", "select-lasso"])
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            QAHelpers.strokes($0) == [2] && QAHelpers.intValue($0, "selected") == 1
        }, debug.label)
    }

    // MARK: - SEL-05 (Resize corner & flat line + undo; Keep width toggle)

    func testSEL05_ResizeFlatHorizontalLineAndCornerHandleWithUndo() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplay", "select-resize-flat"])
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            guard let first = QAHelpers.strokeFacts($0).first else { return false }
            return (QAHelpers.number(first, "maxX") - QAHelpers.number(first, "minX")) > 160
        }, debug.label)
        let resized = QAHelpers.strokeFacts(QAHelpers.json(debug.label))[0]
        XCTAssertEqual(QAHelpers.number(resized, "maxX") - QAHelpers.number(resized, "minX"), 200, accuracy: 8.0)

        app.buttons["undo"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            guard let first = QAHelpers.strokeFacts($0).first else { return false }
            return abs((QAHelpers.number(first, "maxX") - QAHelpers.number(first, "minX")) - 100) < 4
        }, debug.label)
        app.terminate()

        let (cornerApp, cornerDebug) = QAHelpers.launchCanvas(extra: ["-xwReplay", "select-resize-corner"])
        QAHelpers.runReplayStep(cornerApp, debug: cornerDebug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(cornerDebug) {
            guard let first = QAHelpers.strokeFacts($0).first else { return false }
            return (QAHelpers.number(first, "maxX") - QAHelpers.number(first, "minX")) > 160
        }, cornerDebug.label)
    }

    func testSEL05_KeepWidthToggleExposedWhenSelected() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplayActions", "select-ready,select-resize-corner"])
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(app.buttons["selection-copy"].waitForExistence(timeout: 5))
        let keep = app.buttons["selection-keep-width"]
        if !keep.waitForExistence(timeout: 2) { app.buttons["tool-select"].tap() }
        let hasKeepWidth = keep.waitForExistence(timeout: 3)
            || app.buttons["Keep width"].exists
            || app.switches["Keep width"].exists
        XCTAssertTrue(hasKeepWidth, "SEL-05: Selection chrome/options must expose 'Keep width' toggle")
        keep.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["selectKeepWidth"] as? Bool == true }, debug.label)
        XCTAssertEqual(keep.value as? String, "on")

        // A corner resize (the stroke grows about 1.75×) keeps the 1.5 pt width.
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 2)
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            guard let last = QAHelpers.strokeFacts($0).last else { return false }
            return (QAHelpers.number(last, "maxX") - QAHelpers.number(last, "minX")) > 160
        }, debug.label)
        let width = Double(QAHelpers.strokeFacts(QAHelpers.json(debug.label)).last?["width"] as? String ?? "") ?? -1
        XCTAssertEqual(width, 1.5, accuracy: 0.01, debug.label)
    }

    // MARK: - SEL-06 (Rotate via 90° action and rotation handle)

    func testSEL06_RotateByHandleAnd90DegreeActionWithUndo() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplay", "select-rotate-handle"])
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            guard let first = QAHelpers.strokeFacts($0).first else { return false }
            let h = QAHelpers.number(first, "maxY") - QAHelpers.number(first, "minY")
            let w = QAHelpers.number(first, "maxX") - QAHelpers.number(first, "minX")
            return h > 90 && w < 15
        }, debug.label)

        // Tap 90° button to rotate back to horizontal.
        let rotateBtn = app.buttons["selection-rotate"]
        XCTAssertTrue(rotateBtn.waitForExistence(timeout: 5))
        rotateBtn.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            guard let first = QAHelpers.strokeFacts($0).first else { return false }
            let w = QAHelpers.number(first, "maxX") - QAHelpers.number(first, "minX")
            let h = QAHelpers.number(first, "maxY") - QAHelpers.number(first, "minY")
            return w > 90 && h < 15
        }, debug.label)

        // Undo reverts 90° rotation back to vertical.
        app.buttons["undo"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            guard let first = QAHelpers.strokeFacts($0).first else { return false }
            return (QAHelpers.number(first, "maxY") - QAHelpers.number(first, "minY")) > 90
        }, debug.label)
    }

    // MARK: - SEL-08 (Restyle selected elements)

    func testSEL08_RecolourSelectionAndUndo() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplay", "select-ready"])
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(QAHelpers.waitForOrientation(app, landscape: true))
        // Switch pen colour to Red (#ff0000) via preset-color-2 before selecting so Recolour applies Red.
        app.buttons["preset-color-2"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["penColor"] as? String) == "#ff0000" }, debug.label)

        // Seed stroke with blue first? Note select-ready uses current penColor; switch back to black after seed.
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(app.buttons["selection-recolour"].waitForExistence(timeout: 5))
        // Favourites are hidden for Select (UI_SPEC §5): pick Black in the Select options pill
        // (open while Select is active; a tap on Select reopens it), which recolours the selection.
        let black = app.buttons["select-color-0"]
        if !black.waitForExistence(timeout: 2) { app.buttons["tool-select"].tap() }
        XCTAssertTrue(black.waitForExistence(timeout: 4))
        black.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["penColor"] as? String) == "#000000" }, debug.label)
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            QAHelpers.strokeFacts($0).first?["color"] as? String == "#000000"
        }, debug.label)

        // One undo restores red.
        app.buttons["undo"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            QAHelpers.strokeFacts($0).first?["color"] as? String == "#ff0000"
        }, debug.label)
    }

    func testSEL08_ChangingStrokeWidthRestylesActiveSelection() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplay", "select-ready"])
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(QAHelpers.waitForOrientation(app, landscape: true))
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "selected") == 1 }, debug.label)
        let beforeWidth = QAHelpers.strokeFacts(QAHelpers.json(debug.label)).first?["width"] as? String ?? ""
        let depth = QAHelpers.intValue(QAHelpers.json(debug.label), "undoDepth")
        // Favourites are hidden for Select (UI_SPEC §5): the width row is in the Select options pill.
        let large = app.buttons["select-size-2"]
        if !large.waitForExistence(timeout: 2) { app.buttons["tool-select"].tap() }
        XCTAssertTrue(large.waitForExistence(timeout: 4))
        large.tap()
        XCTAssertTrue(
            QAHelpers.waitUntil(debug, timeout: 4) {
                let next = QAHelpers.strokeFacts($0).first?["width"] as? String ?? ""
                return !next.isEmpty && next != beforeWidth
            },
            "SEL-08: Changing stroke width while selected must restyle selected strokes (stayed \(beforeWidth))"
        )
        let after = QAHelpers.json(debug.label)
        XCTAssertEqual(Double(QAHelpers.strokeFacts(after).first?["width"] as? String ?? "") ?? -1, 2.26, accuracy: 0.01, debug.label)
        XCTAssertEqual(QAHelpers.intValue(after, "undoDepth"), depth + 1, "one undo step: \(debug.label)")
        XCTAssertEqual(QAHelpers.intValue(after, "selected"), 1, "still selected: \(debug.label)")

        // One undo restores the old width.
        app.buttons["undo"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            QAHelpers.strokeFacts($0).first?["width"] as? String == beforeWidth
        }, debug.label)
    }

    // MARK: - CLP-02 (Cut & Paste & 1-step Undo)

    func testCLP02_CutRemovesSelectionCopiesToClipboardAndOneUndoRestores() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplayActions", "select-ready,select-pick-existing"])
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        let cut = app.buttons["selection-cut"]
        XCTAssertTrue(cut.waitForExistence(timeout: 5))
        let depthBefore = QAHelpers.intValue(QAHelpers.json(debug.label), "undoDepth")
        cut.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            QAHelpers.strokes($0) == [0] && QAHelpers.intValue($0, "undoDepth") == depthBefore + 1
        }, debug.label)

        // Single undo restores the cut stroke cleanly.
        app.buttons["undo"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0) == [1] }, debug.label)

        // Re-select the restored stroke and tap Paste: proves Cut placed the stroke onto the clipboard.
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 2)
        let paste = app.buttons["selection-paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 5) && paste.isEnabled, "Cut stroke should enable Paste")
        paste.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0) == [2] }, debug.label)
    }

    // MARK: - IMG-05 (Paste external OS clipboard image)

    func testIMG05_PasteExternalImageFromOSClipboardInsertsImageElement() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplay", "seed-external-image"])
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        QAHelpers.openFileMenuItem(app, "Paste image")
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 10) {
            QAHelpers.intValue($0, "imageCount") == 1 && QAHelpers.intValue($0, "selected") == 1
        }, debug.label)
    }

    // MARK: - CLP-04 (Empty internal clipboard + external OS text paste & enabled Paste button)

    func testCLP04_ExternalPlainTextPasteInsertsTextElement() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplay", "seed-external-text"])
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        QAHelpers.typeKey(app, "v", modifierFlags: .command)
        XCTAssertTrue(
            QAHelpers.waitUntil(debug, timeout: 5) {
                QAHelpers.intValue($0, "textCount") == 1
                    && ($0["textBody"] as? String)?.contains("External note") == true
            },
            "CLP-04: Cmd+V with external plain text on OS clipboard must paste a text element: \(debug.label)"
        )
    }

    // MARK: - TXT-03, TXT-04, TXT-05, TXT-06

    func testTXT03_TXT04_TextFontSizeAndColourCommitAndUpdateLive() {
        let (app, debug) = QAHelpers.launchCanvas()
        app.buttons["tool-text"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["tool"] as? String == "text" }, debug.label)

        // Select Serif (font-4), 24 pt (text-size-24), Red (text-color-6)
        let serif = app.buttons["font-4"]
        XCTAssertTrue(serif.waitForExistence(timeout: 5))
        serif.tap()
        app.buttons["text-size-24"].tap()
        app.buttons["text-color-6"].tap()

        // Tap well above the landscape software keyboard.
        QAHelpers.tapPage(app, debug, x: 100, y: 110)
        let editor = app.textViews["text-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.typeText("Styled")

        // Commit by tapping away above the keyboard.
        QAHelpers.tapPage(app, debug, x: 350, y: 110)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 8) { report in
            QAHelpers.intValue(report, "textCount") == 1
                && report["textBody"] as? String == "Styled"
                && report["textFont"] as? String == "Serif"
                && QAHelpers.number(report, "textSize") == 24
                && report["textColor"] as? String == "#ff0000"
        }, debug.label)

        // Reopen existing box, change size live to 36 pt, commit.
        QAHelpers.tapPage(app, debug, x: 112, y: 118)
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        app.buttons["text-size-36"].tap()
        QAHelpers.tapPage(app, debug, x: 350, y: 110)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 8) { report in
            QAHelpers.number(report, "textSize") == 36
        }, debug.label)
    }

    func testTXT05_RightEdgeHandleWrapsLiveAndBakesLineBreaksOnCommit() {
        let long = "Supply and demand set the market price of a good while elasticity measures how strongly the quantity responds"
        let (app, debug) = QAHelpers.launchCanvas()
        app.buttons["tool-text"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["tool"] as? String == "text" }, debug.label)
        QAHelpers.tapPage(app, debug, x: 60, y: 110)
        let editor = app.textViews["text-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let handle = app.descendants(matching: .any)["text-wrap-handle"]
        XCTAssertTrue(handle.waitForExistence(timeout: 5), "TXT-05: the open text box must show a right-edge wrap-width handle")
        XCTAssertGreaterThanOrEqual(handle.frame.width, 24, "A finger or the Pencil must be able to hit the handle")
        XCTAssertLessThan(abs(handle.frame.midX - editor.frame.minX - 48 * QAHelpers.number(QAHelpers.json(debug.label), "zoom")), 6,
                          "The handle sits on the box's right edge: \(handle.frame) vs \(editor.frame)")
        XCTAssertEqual(QAHelpers.number(QAHelpers.json(debug.label), "textWrap"), -1)

        // Drag the handle out to about 200 pt.
        let zoom = QAHelpers.number(QAHelpers.json(debug.label), "zoom")
        let start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.15, thenDragTo: start.withOffset(CGVector(dx: (200 - 48) * zoom, dy: 0)))
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            let wrap = QAHelpers.number($0, "textWrap")
            return wrap >= 180 && wrap <= 220
        }, debug.label)
        let wrap = QAHelpers.number(QAHelpers.json(debug.label), "textWrap")
        XCTAssertEqual(wrap, wrap.rounded(), "The width is whole points")
        XCTAssertLessThan(abs(handle.frame.midX - editor.frame.minX - wrap * zoom), 6, "The handle follows the new edge")

        // The editor kept focus: typing goes into the box, and it wraps while typing.
        let heightBefore = QAHelpers.number(QAHelpers.json(debug.label), "textBoxHeight")
        editor.typeText(long)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["textEditor"] as? String == long }, debug.label)
        let typed = QAHelpers.json(debug.label)
        XCTAssertEqual(QAHelpers.number(typed, "textBoxWidth"), wrap, accuracy: 0.5, "The box stays at its wrap width: \(debug.label)")
        XCTAssertGreaterThan(QAHelpers.number(typed, "textBoxHeight"), heightBefore * 3, "The box grows several lines tall while typing")

        // Commit by leaving the Text tool (a tap on the page could land on the on-screen keyboard).
        app.buttons["tool-pen"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 8) { report in
            QAHelpers.intValue(report, "textCount") == 1 && (report["textBody"] as? String)?.contains("\n") == true
        }, debug.label)
        let report = QAHelpers.json(debug.label)
        let body = report["textBody"] as? String ?? ""
        XCTAssertGreaterThanOrEqual(body.components(separatedBy: "\n").count, 3, body)
        XCTAssertEqual(body.replacingOccurrences(of: "\n", with: " "), long)
        XCTAssertLessThanOrEqual(QAHelpers.number(report, "textWidestLine"), wrap + 0.01, debug.label)
        XCTAssertEqual(QAHelpers.number(report, "textSavedWrap"), -1, "Files without wrap widths store none (Xournal++ 1.2.x)")
    }

    func testTXT06_TypingToolShortcutLettersInsideTextBoxTypesTextNotToolSwitch() {
        let (app, debug) = QAHelpers.launchCanvas()
        app.buttons["tool-text"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["tool"] as? String == "text" }, debug.label)

        QAHelpers.tapPage(app, debug, x: 100, y: 110)
        let editor = app.textViews["text-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.typeText("phestal")

        XCTAssertEqual(QAHelpers.json(debug.label)["tool"] as? String, "text", "TXT-06: single-letter keys must not switch tools while typing")
        QAHelpers.tapPage(app, debug, x: 340, y: 110)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 8) { report in
            QAHelpers.intValue(report, "textCount") == 1
                && (report["textBody"] as? String)?.lowercased() == "phestal"
        }, debug.label)
    }

    // MARK: - TEX-03, TEX-04 (LaTeX edit in place & active colour)

    func testTEX03_EditExistingFormulaInPlaceAndUndo() {
        let (app, debug) = QAHelpers.launchCanvas()
        app.buttons["tool-text"].tap()
        let formulaBtn = app.buttons["tool-latex"]
        XCTAssertTrue(formulaBtn.waitForExistence(timeout: 5))
        formulaBtn.tap()

        QAHelpers.tapPage(app, debug, x: 120, y: 220)
        let source = app.textViews["latex-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.typeText("x^{2}")
        let insert = app.buttons["latex-insert"]
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 5) { _ in insert.isEnabled })
        insert.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            QAHelpers.intValue($0, "texCount") == 1 && $0["texText"] as? String == "x^{2}"
        }, debug.label)

        // Tap existing formula to reopen pre-filled, update it in place.
        QAHelpers.tapPage(app, debug, x: 128, y: 228)
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertEqual(source.value as? String, "x^{2}")
        source.typeText("+1")
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 5) { _ in insert.isEnabled })
        insert.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            QAHelpers.intValue($0, "texCount") == 1 && $0["texText"] as? String == "x^{2}+1"
        }, debug.label)

        // Undo reverts to x^{2}.
        app.buttons["undo"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            QAHelpers.intValue($0, "texCount") == 1 && $0["texText"] as? String == "x^{2}"
        }, debug.label)
    }

    func testTEX04_FormulaColourFollowsActiveToolColour() {
        let (app, debug) = QAHelpers.launchCanvas()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(QAHelpers.waitForOrientation(app, landscape: true))
        // Pick Red on Pen and Text colour.
        app.buttons["preset-color-2"].tap()
        app.buttons["tool-text"].tap()
        app.buttons["text-color-6"].tap()
        app.buttons["tool-latex"].tap()

        QAHelpers.tapPage(app, debug, x: 120, y: 220)
        let source = app.textViews["latex-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.typeText("E=mc^{2}")
        let insert = app.buttons["latex-insert"]
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 5) { _ in insert.isEnabled })
        insert.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "texCount") == 1 }, debug.label)

        let rgb = (QAHelpers.json(debug.label)["texRGB"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
        XCTAssertEqual(rgb.count, 3, "Expected rendered formula RGB pixels: \(debug.label)")
        if rgb.count == 3 {
            XCTAssertGreaterThan(rgb[0], rgb[2] + 80, "TEX-04: Formula rendered with Red active must be red, got RGB \(rgb)")
        }
    }
}
