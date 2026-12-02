import XCTest

/// Phase 2 Kallio Notes QA tests for Settings, Dark Mode, Phase 1 confirmed bugs,
/// and UI_SPEC.md cross-platform consistency checks:
/// ERS-01, SET-01, SET-03, SET-06, DRK-02, DRK-03, DRK-04, UI-SPEC §3/§5/§6/§7/§8/§10.
final class QAUISpecAndSettingsTests: XCTestCase {
    // MARK: - ERS-01 & UI-SPEC §5: Eraser options pill interaction

    func testERS01_EraserOptionsPillDoesNotAutoOpenAndTogglesClosedOnRepeatTap() {
        let (app, debug) = QAHelpers.launchCanvas()
        let eraser = app.buttons["tool-eraser"]
        XCTAssertTrue(eraser.waitForExistence(timeout: 8))

        // First tap selects Eraser without auto-opening the options pill.
        eraser.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 6) { ($0["tool"] as? String) == "eraser" }, debug.label)
        XCTAssertEqual(
            QAHelpers.json(debug.label)["eraserPillVisible"] as? Bool,
            false,
            "ERS-01 / UI_SPEC §5: First tap on Eraser must switch tools without auto-opening the options pill"
        )

        // Second tap opens the options pill; third tap closes it again.
        eraser.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 6) { $0["eraserPillVisible"] as? Bool == true }, debug.label)
        eraser.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 6) {
            $0["eraserPillVisible"] as? Bool == false
        }, "ERS-01 / UI_SPEC §5: Repeat tap on active Eraser must close the options pill")
    }

    func testERS01_UISpec_EraserModeLabelsMatchCanonicalWording() {
        let (app, _) = QAHelpers.launchCanvas()
        app.buttons["tool-eraser"].tap()
        let whole = app.buttons["eraser-stroke"]
        let split = app.buttons["eraser-standard"]
        if !whole.waitForExistence(timeout: 3) {
            app.buttons["tool-eraser"].tap()
        }
        XCTAssertTrue(whole.waitForExistence(timeout: 5))
        XCTAssertTrue(split.waitForExistence(timeout: 5))
        XCTAssertEqual(whole.label, "Whole stroke", "UI_SPEC §10: Whole eraser mode must be labeled 'Whole stroke'")
        XCTAssertEqual(split.label, "Split stroke", "UI_SPEC §10: Split eraser mode must be labeled 'Split stroke'")
    }

    // MARK: - SET-06: Latency HUD (File menu works; Settings toggle disconnected & leaked in Release)

    func testSET06_FileMenuLatencyHudToggleActivatesLiveHud() {
        let (app, _) = QAHelpers.launchCanvas()
        XCTAssertFalse(app.staticTexts["latency-hud"].exists)
        QAHelpers.openFileMenuItem(app, "Latency HUD")
        XCTAssertTrue(app.staticTexts["latency-hud"].waitForExistence(timeout: 6), "File menu Latency HUD did not appear")
    }

    func testSET06_SettingsLatencyHudToggleActivatesCanvasHud() {
        let app = QAHelpers.launchLibrary(preview: false, reset: true)
        app.buttons["new-notebook"].tap()
        app.buttons["Blank notebook"].tap()
        app.buttons["create-blank-notebook"].tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.settledReady($0) }, debug.label)

        XCTAssertFalse(app.staticTexts["latency-hud"].exists)
        // Settings opens from the editor's File menu (UI_SPEC §8; the tab-bar gear is gone).
        QAHelpers.openFileMenuItem(app, "Settings")
        XCTAssertTrue(app.descendants(matching: .any)["settings-sheet"].waitForExistence(timeout: 6))
        let toggle = app.switches["settings-latency-hud"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        if toggle.value as? String != "1" {
            QAHelpers.flipToggle(toggle)
        }
        let turnedOn = NSPredicate(format: "value == '1'")
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: turnedOn, object: toggle)], timeout: 5),
            .completed,
            "Settings Latency HUD toggle did not flip to ON"
        )
        app.buttons["settings-done"].tap()

        XCTAssertTrue(
            app.staticTexts["latency-hud"].waitForExistence(timeout: 5),
            "SET-06: Turning on Latency HUD in Settings should activate the canvas HUD (and should be DEBUG-only)"
        )
    }

    // MARK: - SET-01: Duplicate test-only pen value row in Settings

    func testSET01_SettingsDoesNotShowDuplicatePenValueRow() {
        let app = QAHelpers.launchLibrary(preview: false, reset: true)
        app.buttons["open-settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings-sheet"].waitForExistence(timeout: 6))
        let duplicate = app.staticTexts["settings-pen-value"]
        XCTAssertFalse(
            duplicate.exists && duplicate.isHittable,
            "SET-01: Settings must not display a redundant visible 'settings-pen-value' text row beneath the Pen type picker"
        )
    }

    // MARK: - SET-03: Squiggle to erase & Hold to snap shapes toggles in Settings

    func testSET03_SettingsExposesSquiggleAndHoldToSnapToggles() {
        let app = QAHelpers.launchLibrary(preview: false, reset: true)
        app.buttons["open-settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings-sheet"].waitForExistence(timeout: 6))
        let squiggle = app.switches.matching(NSPredicate(format: "label CONTAINS[c] 'Squiggle'")).firstMatch
        let holdSnap = app.switches.matching(NSPredicate(format: "label CONTAINS[c] 'Hold to snap' OR label CONTAINS[c] 'Hold-to-snap'")).firstMatch
        XCTAssertTrue(
            squiggle.exists && holdSnap.exists,
            "SET-03 / UI_SPEC §8: Settings must expose 'Squiggle to erase' and 'Hold to snap shapes' toggles"
        )
    }

    // MARK: - DRK-02: Appearance (System / Light / Dark) picker

    func testDRK02_SettingsExposesAppearancePicker() {
        let app = QAHelpers.launchLibrary(preview: false, reset: true)
        app.buttons["open-settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings-sheet"].waitForExistence(timeout: 6))
        let appearance = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS[c] 'Appearance' OR label CONTAINS[c] 'Theme'")
        ).firstMatch
        XCTAssertTrue(
            appearance.exists,
            "DRK-02 / UI_SPEC §8: Settings must expose an Appearance (System / Light / Dark) picker"
        )
    }

    func testDRK02_FileMenuAppearanceDarkAppliesAndPersists() {
        let (app, debug) = QAHelpers.launchCanvas()
        XCTAssertEqual(QAHelpers.json(debug.label)["interfaceStyle"] as? String, "light", debug.label)
        QAHelpers.openFileMenuItem(app, "Appearance")
        let dark = app.buttons["Dark"]
        XCTAssertTrue(dark.waitForExistence(timeout: 4))
        dark.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 5) { $0["interfaceStyle"] as? String == "dark" }, debug.label)
        let colors = QAHelpers.json(debug.label)["uiColors"] as? [String: String] ?? [:]
        XCTAssertEqual(colors["bar"], "#1f2430", "Chrome must follow the in-app Appearance: \(colors)")

        // Survives a relaunch.
        app.terminate()
        app.launchArguments = ["-xwUITest", "1", "-xwBlank", "1", "-xwKeepPrefs", "1"]
        app.launch()
        let again = app.staticTexts["xw-debug"]
        XCTAssertTrue(again.waitForExistence(timeout: 25))
        XCTAssertTrue(QAHelpers.waitUntil(again, timeout: 10) { $0["interfaceStyle"] as? String == "dark" }, again.label)

        // Back to System.
        QAHelpers.openFileMenuItem(app, "Appearance")
        XCTAssertTrue(app.buttons["System"].waitForExistence(timeout: 4))
        app.buttons["System"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(again, timeout: 5) { $0["interfaceStyle"] as? String == "light" }, again.label)
    }

    // MARK: - DRK-03 & DRK-04: Dark Mode Editor Chrome Palette & Canvas Desk Backdrop

    func testDRK03_DRK04_DarkModeEditorChromePaletteMatchesSpec() {
        let (_, debug) = QAHelpers.launchCanvas(extra: ["-xwDark", "1"])
        let report = QAHelpers.json(debug.label)
        XCTAssertEqual(report["interfaceStyle"] as? String, "dark", debug.label)
        let colors = report["uiColors"] as? [String: String] ?? [:]
        XCTAssertEqual(colors["bar"], "#1f2430", "Dark bar colour mismatch: \(colors)")
        XCTAssertEqual(colors["ink"], "#f4f6fb", "Dark ink colour mismatch: \(colors)")
        XCTAssertEqual(colors["muted"], "#c5cada", "Dark muted colour mismatch: \(colors)")
        XCTAssertEqual(colors["chip"], "#2e3648", "Dark chip colour mismatch: \(colors)")
        XCTAssertEqual(colors["pop"], "#2a3142", "Dark popover colour mismatch: \(colors)")
        XCTAssertEqual(colors["line"], "#343b4c", "Dark line colour mismatch: \(colors)")
        XCTAssertEqual(colors["accent"], "#3b6bf0", "Dark accent colour mismatch: \(colors)")
        XCTAssertEqual(colors["onAccent"], "#ffffff", "Dark on-accent colour mismatch: \(colors)")
    }

    func testDRK03_CanvasDeskBackdropUsesSpecColoursInDarkMode() {
        let (_, debug) = QAHelpers.launchCanvas(extra: ["-xwDark", "1"])
        let colors = QAHelpers.json(debug.label)["uiColors"] as? [String: String] ?? [:]
        XCTAssertEqual(
            colors["desk"],
            "#141821",
            "DRK-03 / UI_SPEC §3: Dark-mode canvas desk backdrop must be #141821 (currently \(colors["desk"] ?? "nil"))"
        )
    }

    // MARK: - UI_SPEC §3: Unified brand accent colour

    func testUISpec_PaletteAccentUnifiedAcrossGlobalLibraryAndEditor() {
        let (_, debug) = QAHelpers.launchCanvas()
        let colors = QAHelpers.json(debug.label)["uiColors"] as? [String: String] ?? [:]
        XCTAssertEqual(
            colors["globalAccent"],
            "#2f62e6",
            "UI_SPEC §3: Global AccentColor must be #2f62e6, not \(colors["globalAccent"] ?? "nil")"
        )
        XCTAssertEqual(
            colors["libAccent"],
            "#2f62e6",
            "UI_SPEC §3: Library light accent must be #2f62e6, not \(colors["libAccent"] ?? "nil")"
        )
        XCTAssertEqual(colors["accent"], "#2f62e6", "UI_SPEC §3: editor light accent")
        XCTAssertEqual(colors["desk"], "#d5d8e0", "UI_SPEC §3: light canvas desk")
    }

    // MARK: - UI_SPEC §5 & §6: Clean TabBar (no duplicate Library, Cloud, or Settings; 2px top accent bar)

    func testUISpec_TabBarCleanNoDuplicateLibraryCloudOrSettingsAndHasTopAccentBar() {
        let app = QAHelpers.launchLibrary(preview: true, reset: true)
        app.buttons["Open Kinematics worksheet"].tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.settledReady($0) }, debug.label)

        // Single Documents/Library button only (no duplicate back-to-library in TabBar above toolbar-documents).
        let duplicateLib = app.buttons["back-to-library"]
        let toolbarDocs = app.buttons["toolbar-documents"]
        XCTAssertTrue(toolbarDocs.exists)
        XCTAssertFalse(
            duplicateLib.exists && toolbarDocs.exists,
            "UI_SPEC §5 & §6: Editor must not show duplicate Library ('back-to-library') and Documents ('toolbar-documents') buttons"
        )

        // TabBar must not host Settings gear.
        let tabBarSettings = app.buttons["open-settings"]
        XCTAssertFalse(
            tabBarSettings.exists && tabBarSettings.frame.maxY <= toolbarDocs.frame.minY + 4,
            "UI_SPEC §6: TabBar must contain only open tabs and '+', not Settings gear"
        )

        // Active tab must render a 2pt top accent bar (#2f62e6).
        let activeTab = app.buttons["tab-bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1"]
        if activeTab.exists {
            let topEdge = CGPoint(x: activeTab.frame.midX, y: activeTab.frame.minY + 1)
            if let rgb = QAHelpers.screenshotRGB(atPoint: topEdge) {
                XCTAssertTrue(
                    rgb.b > rgb.r + 60 && rgb.b > 170,
                    "UI_SPEC §6: Active tab should have a 2px #2f62e6 blue top accent bar (sampled RGB=\(rgb))"
                )
            }
        }
    }

    // MARK: - UI_SPEC §5: Toolbar zone order, More Tools contents, no top-level Ruler or Hide

    func testUISpec_ToolbarZoneOrderAndMoreToolsContents() {
        let (app, _) = QAHelpers.launchCanvas()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(QAHelpers.waitForOrientation(app, landscape: true))

        // Top-level Ruler and Hide toolbar should not be top-level toolbar items.
        XCTAssertFalse(
            app.buttons["tool-ruler"].exists && app.buttons["tool-ruler"].isHittable,
            "UI_SPEC §5: Ruler belongs inside More tools ('…') popover, not top-level toolbar"
        )
        XCTAssertFalse(
            app.buttons["hide-toolbar"].exists && app.buttons["hide-toolbar"].isHittable,
            "UI_SPEC §5: Hide toolbar belongs in the File menu, not top-level toolbar"
        )

        // Undo/Redo should sit in Centre zone right next to Favourites/tools, not separated in Right zone.
        let presetsRight = app.buttons["preset-size-2"].frame.maxX
        let undoLeft = app.buttons["undo"].frame.minX
        let pagesLeft = app.textFields["Go to page"].frame.minX
        if presetsRight > 0 && pagesLeft > 0 {
            let gapToPresets = undoLeft - presetsRight
            let gapToRightZone = pagesLeft - app.buttons["redo"].frame.maxX
            XCTAssertLessThan(
                gapToPresets,
                gapToRightZone,
                "UI_SPEC §5: Undo/Redo should sit in Centre zone immediately right of Favourites (gapToPresets=\(gapToPresets), gapToRightZone=\(gapToRightZone))"
            )
        }

        // More tools popover should contain LaTeX, Laser pointer, and Ruler.
        app.buttons["more-tools"].tap()
        XCTAssertTrue(app.buttons["tool-laser"].waitForExistence(timeout: 4))
        let hasLatex = app.buttons["tool-latex"].exists
            || app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'LaTeX' OR label CONTAINS[c] 'Formula'")).firstMatch.exists
        let hasRuler = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Ruler'")).firstMatch.exists
        XCTAssertTrue(hasLatex && hasRuler, "UI_SPEC §5: More tools popover must hold LaTeX, Laser pointer, and Ruler")
    }

    // MARK: - UI_SPEC §5: Inline presets hidden for non-ink tools

    func testUISpec_InlinePresetsHiddenForEraserSelectAndText() {
        let (app, debug) = QAHelpers.launchCanvas()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(QAHelpers.waitForOrientation(app, landscape: true))

        // On wide landscape iPad, presets are inline for Pen.
        XCTAssertEqual(QAHelpers.json(debug.label)["presetsInlineVisible"] as? Bool, true, debug.label)

        // Switching to Eraser or Select must hide inline ink presets.
        app.buttons["tool-eraser"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 5) { ($0["tool"] as? String) == "eraser" }, debug.label)
        XCTAssertEqual(
            QAHelpers.json(debug.label)["presetsInlineVisible"] as? Bool,
            false,
            "UI_SPEC §5: Inline colour/size presets must be hidden when Eraser is active"
        )

        app.buttons["tool-select"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 5) { ($0["tool"] as? String) == "select" }, debug.label)
        XCTAssertEqual(
            QAHelpers.json(debug.label)["presetsInlineVisible"] as? Bool,
            false,
            "UI_SPEC §5: Inline colour/size presets must be hidden when Select is active"
        )
    }

    // MARK: - UI_SPEC §8 & §10: Canonical Library wording & no duplicate Export/Print in File menu

    func testUISpec_LibraryNewAndSortWordingMatchesCanonicalSpec() {
        let app = QAHelpers.launchLibrary(preview: true, reset: true)
        app.buttons["new-notebook"].tap()
        let fromPhotos = app.buttons["new-from-photos"]
        XCTAssertTrue(fromPhotos.waitForExistence(timeout: 5))
        let newPhotosLabel = fromPhotos.label
        // Dismiss New menu
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.9)).tap()

        app.buttons["sort-menu"].tap()
        let hasDateModified = app.buttons["Date modified"].waitForExistence(timeout: 3)
        let hasDateCreated = app.buttons["Date created"].exists

        XCTAssertEqual(newPhotosLabel, "From photos", "UI_SPEC §10: New menu item must say 'From photos', not '\(newPhotosLabel)'")
        XCTAssertTrue(hasDateModified && hasDateCreated, "UI_SPEC §7: Sort dropdown must use 'Date modified' and 'Date created'")
    }

    func testUISpec_FileMenuDoesNotDuplicateShareExportAndPrint() {
        // Hide the test-only floating Export PDF / Print buttons so only the File menu is checked.
        let (app, _) = QAHelpers.launchCanvas(extra: ["-xwHideDebugChrome", "1"])
        XCTAssertTrue(app.buttons["toolbar-share"].waitForExistence(timeout: 8))
        app.buttons["tool-options"].tap()
        let dupExport = app.buttons["Export PDF"].waitForExistence(timeout: 2)
        let dupPrint = app.buttons["Print"].exists
        XCTAssertFalse(
            dupExport || dupPrint,
            "UI_SPEC §8: File menu should not duplicate Export PDF / Print when the toolbar Share button owns them"
        )
    }

    func testUISpec_PencilSqueezePaletteSaysHighlighterNotMarker() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplay", "pencil-squeeze"])
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        let hlBtn = app.buttons["Highlighter"]
        let markerBtn = app.buttons["Marker"]
        XCTAssertTrue(
            hlBtn.waitForExistence(timeout: 4) && !markerBtn.exists,
            "UI_SPEC §10: Pencil Pro squeeze palette must label Highlighter as 'Highlighter', not 'Marker'"
        )
    }

    // MARK: - #70 (batch-2 review polish)

    /// UI_SPEC §5: the toolbar chip is the editor's one page number. The floating pill only stands
    /// in while the toolbar is hidden.
    func testUISpec_EditorShowsOnePageNumberInTheToolbar() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPages", "3"])
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(QAHelpers.waitForOrientation(app, landscape: true))
        let numbers = app.staticTexts.matching(identifier: "page-indicator")
        XCTAssertTrue(numbers.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(numbers.count, 1, app.debugDescription)
        let report = QAHelpers.json(debug.label)
        let barBottom = QAHelpers.number(report, "editorWindowY") + QAHelpers.number(report, "toolbarBottom")
        XCTAssertLessThanOrEqual(numbers.firstMatch.frame.maxY, barBottom + 0.5, "\(numbers.firstMatch.frame) bar \(barBottom)")
        XCTAssertEqual(numbers.firstMatch.label, "1 / 3")

        QAHelpers.openFileMenuItem(app, "Hide toolbar")
        XCTAssertTrue(app.buttons["show-toolbar"].waitForExistence(timeout: 5))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { _ in numbers.count == 1 }, app.debugDescription)
        XCTAssertEqual(numbers.firstMatch.label, "1 / 3")
        XCTAssertGreaterThan(numbers.firstMatch.frame.minY, app.windows.firstMatch.frame.midY)
    }

    /// The folder card's `…` menu sits inside the card's bottom-right corner, like a notebook card's.
    func testUISpec_FolderCardActionsSitInsideTheCard() {
        let app = QAHelpers.launchLibrary(preview: true, reset: true)
        let card = app.descendants(matching: .any)["folder-card-Physics"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), app.debugDescription)
        let actions = app.buttons["folder-actions-Physics"]
        XCTAssertTrue(actions.exists)
        let c = card.frame
        let a = actions.frame
        XCTAssertTrue(c.contains(a), "actions \(a) outside card \(c)")
        XCTAssertLessThan(c.maxX - a.maxX, 24, "actions \(a) not at the right of \(c)")
        XCTAssertLessThan(c.maxY - a.maxY, 24, "actions \(a) not at the bottom of \(c)")
    }
}
