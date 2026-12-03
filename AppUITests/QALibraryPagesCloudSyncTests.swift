import XCTest

/// Phase 2 Kallio Notes QA tests for Library, Pages/Layers, Camera Scan, Whiteboard perf,
/// Large PDF Export, Offline/Conflict Cloud Sync, and Parity Gaps:
/// LIB-05, LIB-11, LIB-13, PAG-02, PAG-05, PAG-08, PAG-13, PAG-15, PAG-16,
/// IMG-04, WBD-07, EXP-06, SAV-05, SAV-06,
/// plus parity checks: TAB-11, PDF-08..12, ERS-04, TLS-02, FND-01..03, CLD-06.
final class QALibraryPagesCloudSyncTests: XCTestCase {
    private enum PreviewIds {
        static let kinematics = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1"
        static let marking = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2"
        static let quiz = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5"
        static let graph = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb6"
    }

    // MARK: - LIB-05: Rename & move an open notebook

    func testLIB05_RenameAndMoveOpenNotebookUpdatesTabAndSavesCleanly() {
        let app = QAHelpers.launchLibrary(preview: true, reset: true)
        app.buttons["Open Kinematics worksheet"].tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            ($0["notebookId"] as? String) == PreviewIds.kinematics && QAHelpers.settledReady($0)
        }, debug.label)

        // Return to Library keeping tab open, then rename & move the open notebook.
        app.buttons["toolbar-documents"].tap()
        XCTAssertTrue(app.buttons["Actions for Kinematics worksheet"].waitForExistence(timeout: 15))
        app.buttons["Actions for Kinematics worksheet"].tap()
        let rename = app.buttons["Rename"]
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        rename.tap()

        let field = app.textFields["Name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        QAHelpers.clearAndType(field, text: "Kinematics Renamed", app: app)
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Open Kinematics Renamed"].waitForExistence(timeout: 10))

        // Move the renamed open notebook into the Physics folder.
        app.buttons["Actions for Kinematics Renamed"].tap()
        let move = app.buttons["Move to…"]
        XCTAssertTrue(move.waitForExistence(timeout: 5))
        move.tap()
        let moveList = app.collectionViews.buttons["Physics"].firstMatch.exists
            ? app.collectionViews.buttons["Physics"].firstMatch
            : app.tables.buttons["Physics"].firstMatch
        XCTAssertTrue(moveList.waitForExistence(timeout: 5))
        moveList.tap()
        app.buttons["Move here"].tap()
        let movedGone = NSPredicate(format: "exists == false")
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: movedGone, object: app.buttons["Open Kinematics Renamed"])], timeout: 8),
            .completed
        )

        // Return to the still-open editor tab, confirm updated title, and draw + save cleanly.
        app.buttons["return-to-editor"].tap()
        XCTAssertTrue(debug.waitForExistence(timeout: 15))
        let tab = app.buttons["tab-\(PreviewIds.kinematics)"]
        XCTAssertTrue(tab.waitForExistence(timeout: 8))
        XCTAssertTrue(tab.label.contains("Kinematics Renamed"), "Tab title should reflect rename: \(tab.label)")

        XCTAssertTrue(app.buttons["debug-draw"].waitForExistence(timeout: 8))
        app.buttons["debug-draw"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 15) {
            QAHelpers.strokes($0).first == 1 && (($0["saveError"] as? String) ?? "").isEmpty
        }, debug.label)

        // Verify the moved notebook lives inside Physics with the stroke saved.
        app.buttons["toolbar-documents"].tap()
        let physicsCard = app.buttons["Open Physics"]
        XCTAssertTrue(physicsCard.waitForExistence(timeout: 15))
        physicsCard.tap()
        XCTAssertTrue(app.buttons["Open Kinematics Renamed"].waitForExistence(timeout: 10))
    }

    // MARK: - LIB-11: Sort order (Modified, Name, Created)

    func testLIB11_SortByModifiedNameAndCreatedReordersCards() {
        let app = QAHelpers.launchLibrary(preview: true, reset: true)
        if app.buttons["List view"].waitForExistence(timeout: 5) {
            app.buttons["List view"].tap()
        }
        XCTAssertTrue(app.buttons["Open Marking notes"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Open Graph paper"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Open Weekly quiz"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Open Kinematics worksheet"].waitForExistence(timeout: 10))

        func pickSort(_ label: String) {
            let sort = app.buttons["sort-menu"]
            XCTAssertTrue(sort.waitForExistence(timeout: 5))
            sort.tap()
            let item = app.buttons[label]
            XCTAssertTrue(item.waitForExistence(timeout: 5), "Missing sort option \(label)")
            item.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        }

        // Modified (newest first): Marking notes -> Weekly quiz -> Kinematics worksheet -> Graph paper
        pickSort("Date modified")
        let modMarking = app.buttons["Open Marking notes"].frame.minY
        let modQuiz = app.buttons["Open Weekly quiz"].frame.minY
        let modKin = app.buttons["Open Kinematics worksheet"].frame.minY
        let modGraph = app.buttons["Open Graph paper"].frame.minY
        XCTAssertLessThan(modMarking, modQuiz, "Modified sort should place Marking notes before Weekly quiz")
        XCTAssertLessThan(modQuiz, modKin, "Modified sort should place Weekly quiz before Kinematics")
        XCTAssertLessThan(modKin, modGraph, "Modified sort should place Kinematics before Graph paper")

        // Name (A-Z): Graph paper -> Kinematics worksheet -> Marking notes -> Weekly quiz
        pickSort("Name")
        let nameGraph = app.buttons["Open Graph paper"].frame.minY
        let nameKin = app.buttons["Open Kinematics worksheet"].frame.minY
        let nameMarking = app.buttons["Open Marking notes"].frame.minY
        let nameQuiz = app.buttons["Open Weekly quiz"].frame.minY
        XCTAssertLessThan(nameGraph, nameKin, "Name sort should place Graph paper before Kinematics")
        XCTAssertLessThan(nameKin, nameMarking, "Name sort should place Kinematics before Marking notes")
        XCTAssertLessThan(nameMarking, nameQuiz, "Name sort should place Marking notes before Weekly quiz")

        // Created (newest first): Weekly quiz (-1d) -> Marking notes (-3d) -> Graph paper (-10d) -> Kinematics (-20d)
        pickSort("Date created")
        let crQuiz = app.buttons["Open Weekly quiz"].frame.minY
        let crMarking = app.buttons["Open Marking notes"].frame.minY
        let crGraph = app.buttons["Open Graph paper"].frame.minY
        let crKin = app.buttons["Open Kinematics worksheet"].frame.minY
        XCTAssertLessThan(crQuiz, crMarking, "Created sort should place Weekly quiz before Marking notes")
        XCTAssertLessThan(crMarking, crGraph, "Created sort should place Marking notes before Graph paper")
        XCTAssertLessThan(crGraph, crKin, "Created sort should place Graph paper before Kinematics")
    }

    // MARK: - LIB-13: Multi-select bulk Star, Move, Trash

    func testLIB13_BulkSelectStarMoveAndTrash() {
        let app = QAHelpers.launchLibrary(preview: true, reset: true)
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 10))
        app.buttons["Select"].tap()

        app.buttons["Open Kinematics worksheet"].tap()
        app.buttons["Open Weekly quiz"].tap()

        // Bulk Star
        let bulkStar = app.buttons["bulk-star"]
        XCTAssertTrue(bulkStar.waitForExistence(timeout: 5))
        bulkStar.tap()

        // Bulk Move to Physics
        let bulkMove = app.buttons["bulk-move"]
        XCTAssertTrue(bulkMove.waitForExistence(timeout: 5))
        bulkMove.tap()
        let physics = app.collectionViews.buttons["Physics"].firstMatch.exists
            ? app.collectionViews.buttons["Physics"].firstMatch
            : app.tables.buttons["Physics"].firstMatch
        XCTAssertTrue(physics.waitForExistence(timeout: 5))
        physics.tap()
        app.buttons["Move here"].tap()

        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: app.buttons["Open Weekly quiz"])], timeout: 8),
            .completed
        )

        // Exit Select mode and check Favourites shows both newly starred notebooks.
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Favourites"].waitForExistence(timeout: 5))
        app.buttons["Favourites"].tap()
        XCTAssertTrue(app.buttons["Open Kinematics worksheet"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Open Weekly quiz"].waitForExistence(timeout: 8))

        // Enter Physics folder, bulk select both and Move to Trash.
        app.buttons["Documents"].tap()
        XCTAssertTrue(app.buttons["Open Physics"].waitForExistence(timeout: 8))
        app.buttons["Open Physics"].tap()
        XCTAssertTrue(app.buttons["Open Kinematics worksheet"].waitForExistence(timeout: 8))
        app.buttons["Select"].tap()
        app.buttons["Open Kinematics worksheet"].tap()
        app.buttons["Open Weekly quiz"].tap()
        let bulkTrash = app.buttons["bulk-trash"]
        XCTAssertTrue(bulkTrash.waitForExistence(timeout: 5))
        bulkTrash.tap()
        app.buttons["Done"].tap()

        // Verify both appear in Trash.
        app.buttons["Trash"].tap()
        XCTAssertTrue(app.buttons["Open Kinematics worksheet"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Open Weekly quiz"].waitForExistence(timeout: 8))
    }

    // MARK: - PAG-02: Duplicate page + Undo

    func testPAG02_DuplicatePageCopiesStrokeAndBackgroundAndUndoReverts() {
        let (app, debug) = QAHelpers.launchCanvas()
        QAHelpers.enableFingerDraws(app, debug: debug)
        QAHelpers.dragCanvas(app)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0) == [1] }, debug.label)
        let originalBg = QAHelpers.json(debug.label)["pageBackgrounds"] as? String ?? ""

        QAHelpers.openFileMenuItem(app, "Duplicate page")
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 10) {
            QAHelpers.intValue($0, "pageCount") == 2 && QAHelpers.strokes($0) == [1, 1]
        }, debug.label)
        let bgs = (QAHelpers.json(debug.label)["pageBackgrounds"] as? String ?? "").split(separator: "|").map(String.init)
        XCTAssertEqual(bgs.count, 2)
        XCTAssertEqual(bgs[0], bgs[1], "Duplicated page should preserve page background (\(originalBg))")

        app.buttons["undo"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 10) {
            QAHelpers.intValue($0, "pageCount") == 1 && QAHelpers.strokes($0) == [1]
        }, debug.label)
    }

    // MARK: - PAG-05: Multi-select pages in sidebar + bulk delete in single Undo

    func testPAG05_SidebarMultiSelectBulkDeleteAndSingleUndo() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwMarkedPages", "1"])
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["writtenMarks"] as? String) == "1,2,3" }, debug.label)

        app.buttons["toolbar-pages"].tap()
        let selectPages = app.buttons["Select pages"]
        XCTAssertTrue(selectPages.waitForExistence(timeout: 6))
        selectPages.tap()

        let p2 = app.descendants(matching: .any)["page-thumb-2"]
        let p3 = app.descendants(matching: .any)["page-thumb-3"]
        XCTAssertTrue(p2.waitForExistence(timeout: 5))
        XCTAssertTrue(p3.waitForExistence(timeout: 5))
        p2.tap()
        p3.tap()

        let deleteBtn = app.buttons["Delete pages"]
        XCTAssertTrue(deleteBtn.waitForExistence(timeout: 5))
        XCTAssertTrue(
            deleteBtn.frame.height >= 24 && deleteBtn.isHittable,
            "PAG-05: Delete pages button must lay out to non-zero height and be tappable (frame=\(deleteBtn.frame))"
        )
        guard deleteBtn.frame.height >= 24 && deleteBtn.isHittable else { return }
        deleteBtn.tap()
        if app.alerts.firstMatch.waitForExistence(timeout: 4) {
            let destructive = app.alerts.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Delete'")).firstMatch
            if destructive.exists { destructive.tap() } else { app.alerts.buttons.element(boundBy: 1).tap() }
        }

        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 10) {
            QAHelpers.intValue($0, "pageCount") == 1 && ($0["writtenMarks"] as? String) == "1"
        }, debug.label)

        // Single undo restores both deleted pages at once.
        app.buttons["undo"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 10) {
            QAHelpers.intValue($0, "pageCount") == 3 && ($0["writtenMarks"] as? String) == "1,2,3"
        }, debug.label)
    }

    // MARK: - PAG-08: Change existing page background / style / colour / dimensions (missing feature)

    func testPAG08_ChangeExistingPageBackgroundOptionExists() {
        let (app, debug) = QAHelpers.launchCanvas()
        // The File menu is shortest in portrait (an earlier test may leave landscape).
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(QAHelpers.waitForOrientation(app, landscape: false))
        let before = QAHelpers.json(debug.label)["pageBackgrounds"] as? String ?? ""
        XCTAssertTrue(before.hasPrefix("solid:"), debug.label)
        QAHelpers.enableFingerDraws(app, debug: debug)
        QAHelpers.dragCanvas(app)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0).first == 1 }, debug.label)
        let depth = QAHelpers.intValue(QAHelpers.json(debug.label), "undoDepth")

        QAHelpers.openFileMenuItem(app, "Page paper…")
        XCTAssertTrue(app.otherElements["page-paper-picker"].waitForExistence(timeout: 5)
            || app.buttons["paper-apply"].waitForExistence(timeout: 2), "PAG-08: File/Pages menu should offer Page paper…")
        app.buttons["paper-style-graph"].tap()
        app.buttons["paper-color-yellow"].tap()
        app.buttons["paper-size-letter"].tap()
        app.buttons["paper-apply"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            let backgrounds = report["pageBackgrounds"] as? String ?? ""
            return backgrounds.hasPrefix("solid:graph:#ffff80ff:612.0x792.0")
        }, debug.label)
        let after = QAHelpers.json(debug.label)
        XCTAssertEqual(QAHelpers.strokes(after).first, 1, "the ink stays: \(debug.label)")
        XCTAssertEqual(QAHelpers.intValue(after, "undoDepth"), depth + 1, debug.label)

        app.buttons["undo"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["pageBackgrounds"] as? String) == before }, debug.label)
        XCTAssertEqual(QAHelpers.strokes(QAHelpers.json(debug.label)).first, 1, debug.label)
    }

    func testPAG08_PdfPagesKeepTheirBackground() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "3"])
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["pdfAttached"] as? Bool) == true }, debug.label)
        app.buttons["tool-options"].tap()
        let item = app.buttons["Page paper…"]
        if item.waitForExistence(timeout: 3) {
            XCTAssertFalse(item.isEnabled, "a PDF page has no paper to change")
        }
    }

    // MARK: - PAG-13, PAG-15, PAG-16: Layer rename persistence, move up/down + undo, delete + undo, and 1-layer delete disabled

    func testPAG13_PAG15_PAG16_LayerRenamePersistsMoveAndDeleteUndo() {
        let app = QAHelpers.launchLibrary(preview: false, reset: true)
        app.buttons["new-notebook"].tap()
        app.buttons["Blank notebook"].tap()
        app.buttons["create-blank-notebook"].tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.settledReady($0) }, debug.label)
        let id = QAHelpers.json(debug.label)["notebookId"] as? String ?? ""
        XCTAssertFalse(id.isEmpty)

        QAHelpers.openFileMenuItem(app, "Layers")
        XCTAssertTrue(app.buttons["Add layer"].waitForExistence(timeout: 5))
        app.buttons["Add layer"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            ($0["layerDump"] as? String ?? "").components(separatedBy: "<layer").count - 1 == 2
        }, debug.label)

        // Rename layer 2 to "Notes"
        app.buttons["Rename layer 2"].tap()
        let field = app.textFields["Layer name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Notes\n")
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            ($0["layerDump"] as? String ?? "").contains("name=\"Notes\"")
        }, debug.label)

        // Move layer 2 down (below layer 1), then Undo restores order.
        let downBtn = app.buttons["Move layer 2 down"]
        XCTAssertTrue(downBtn.waitForExistence(timeout: 5))
        XCTAssertTrue(downBtn.isEnabled)
        downBtn.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            let dump = $0["layerDump"] as? String ?? ""
            let notes = dump.range(of: "name=\"Notes\"")?.lowerBound
            let unnamed = dump.range(of: "<layer />", options: .backwards)?.lowerBound
            return notes != nil && unnamed != nil && notes! < unnamed!
        }, debug.label)

        app.buttons["undo"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            let dump = $0["layerDump"] as? String ?? ""
            let notes = dump.range(of: "name=\"Notes\"")?.lowerBound
            let unnamed = dump.range(of: "<layer />")?.lowerBound
            return notes != nil && unnamed != nil && unnamed! < notes!
        }, debug.label)

        // Delete layer 2 (with confirmation) then Undo restores it.
        app.buttons["Delete layer 2"].tap()
        let deleteAlert = app.alerts.firstMatch
        XCTAssertTrue(deleteAlert.waitForExistence(timeout: 5))
        let confirm = deleteAlert.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Delete'")).firstMatch
        XCTAssertTrue(confirm.exists)
        confirm.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            ($0["layerDump"] as? String ?? "").components(separatedBy: "<layer").count - 1 == 1
        }, debug.label)

        app.buttons["undo"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            let dump = $0["layerDump"] as? String ?? ""
            return dump.components(separatedBy: "<layer").count - 1 == 2 && dump.contains("name=\"Notes\"")
        }, debug.label)

        // Close to library and reopen: renamed layer must persist across save/reopen (PAG-13).
        app.buttons["toolbar-documents"].tap()
        let card = app.buttons["notebook-\(id)"]
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        card.tap()
        let reopened = app.staticTexts["xw-debug"]
        XCTAssertTrue(reopened.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(reopened, timeout: 15) {
            ($0["layerDump"] as? String ?? "").contains("name=\"Notes\"")
        }, reopened.label)
    }

    func testPAG16_SingleLayerDeleteButtonMustBeDisabled() {
        let (app, _) = QAHelpers.launchCanvas()
        QAHelpers.openFileMenuItem(app, "Layers")
        let deleteOnly = app.buttons["Delete layer 1"]
        XCTAssertTrue(deleteOnly.waitForExistence(timeout: 5))
        XCTAssertFalse(
            deleteOnly.isEnabled,
            "PAG-16: Delete button must be disabled when the page only has 1 layer"
        )
    }

    // MARK: - IMG-04: Scan with Camera (simulator fixture)

    func testIMG04_ScanWithCameraCreatesMultiPageNotebook() {
        let app = QAHelpers.launchLibrary(preview: false, reset: true)
        app.buttons["new-notebook"].tap()
        app.buttons["new-from-photos"].tap()

        let scan = app.buttons["scan-with-camera"]
        XCTAssertTrue(scan.waitForExistence(timeout: 5))
        scan.tap()

        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 25) { report in
            QAHelpers.intValue(report, "pageCount") == 3
                && report["pdfAttached"] as? Bool == true
                && report["pageNotWhite"] as? Bool == true
        }, debug.label)
    }

    // MARK: - WBD-07: Dense whiteboard pan performance & memory cap

    func testWBD07_DenseWhiteboardPanStaysResponsiveAndBounded() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwWhiteboard", "1", "-xwReplay", "whiteboard-dense"])
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1, timeout: 30)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 15) {
            (QAHelpers.strokes($0).first ?? 0) >= 2000 && QAHelpers.settledReady($0)
        }, debug.label)

        // Pan across the dense whiteboard with finger-draws off.
        QAHelpers.setFingerDraws(app, debug: debug, on: false)
        let scroll = app.scrollViews["document-scroll"]
        for _ in 0..<3 {
            scroll.swipeLeft()
            scroll.swipeUp()
        }
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 15) { QAHelpers.settledReady($0) }, debug.label)
        let report = QAHelpers.json(debug.label)
        let tileBytes = QAHelpers.number(report, "tileBytes")
        let tileCount = QAHelpers.intValue(report, "tileCount")
        let tileLimit = QAHelpers.intValue(report, "tileLimit")
        XCTAssertLessThan(tileBytes, 64_000_000, "Whiteboard tile cache exceeded 64 MB: \(report)")
        XCTAssertLessThanOrEqual(tileCount, max(tileLimit, 1), "Whiteboard live tile count exceeded tileLimit: \(report)")
    }

    // MARK: - EXP-06: Large 30-page PDF export

    func testEXP06_Large30PagePdfExportCompletesCleanly() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "30"])
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 25) {
            QAHelpers.intValue($0, "pageCount") == 30 && ($0["pdfAttached"] as? Bool) == true
        }, debug.label)

        app.buttons["toolbar-share"].tap()
        let pdfItem = app.buttons["share-action-pdf"]
        XCTAssertTrue(pdfItem.waitForExistence(timeout: 5))
        pdfItem.tap()

        let sheet = NSPredicate { _, _ in
            app.otherElements["ActivityListView"].exists
                || app.buttons["Copy"].exists
                || app.buttons["Save to Files"].exists
                || app.navigationBars.buttons["Close"].exists
        }
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: sheet, object: nil)], timeout: 35),
            .completed,
            "30-page PDF export did not present share sheet within 35s"
        )
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 10) {
            ($0["shareName"] as? String ?? "").hasSuffix(".pdf")
        }, debug.label)
    }

    // MARK: - SAV-05: Offline edit & reconnect auto-sync

    func testSAV05_OfflineEditQueuesAndSyncsAutomaticallyOnReconnect() {
        let app = QAHelpers.launchLibrary(
            preview: true,
            reset: true,
            extra: ["-xwAutosaveMs", "400", "-xwReplayActions", "cloud-offline,cloud-online"]
        )
        app.buttons["Open Kinematics worksheet"].tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) {
            ($0["notebookId"] as? String) == PreviewIds.kinematics
                && QAHelpers.intValue($0, "cloudPreviewVersion") == 1
                && QAHelpers.settledReady($0)
        }, debug.label)

        // Step 1: Go offline and draw a stroke.
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        QAHelpers.enableFingerDraws(app, debug: debug)
        QAHelpers.dragCanvas(app)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 10) { QAHelpers.strokes($0).first == 1 }, debug.label)

        // Wait for local autosave to land; cloud version must stay 1 while offline and status reflects Offline/Unsaved.
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        XCTAssertEqual(QAHelpers.intValue(QAHelpers.json(debug.label), "cloudPreviewVersion"), 1, debug.label)
        let chip = app.descendants(matching: .any)["cloud-status"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        let offlineLabel = chip.label
        XCTAssertTrue(
            offlineLabel.localizedCaseInsensitiveContains("offline")
                || offlineLabel.localizedCaseInsensitiveContains("unsaved")
                || offlineLabel.localizedCaseInsensitiveContains("local"),
            "Expected offline/unsaved status while disconnected, got: \(offlineLabel)"
        )

        // Step 2: Reconnect — queued edit should auto-sync to cloud v2 without closing the editor.
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 2)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) {
            QAHelpers.intValue($0, "cloudPreviewVersion") >= 2
        }, "Queued offline edit did not sync on reconnect: \(debug.label)")
    }

    // MARK: - SAV-06: Remote version bump / conflict handling

    func testSAV06_ConflictPreservesWorkAsConflictCopy() {
        let app = QAHelpers.launchLibrary(
            preview: true,
            reset: true,
            extra: ["-xwAutosaveMs", "400", "-xwReplayActions", "cloud-remote-bump,cloud-save-now"]
        )
        app.buttons["Open Kinematics worksheet"].tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) {
            ($0["notebookId"] as? String) == PreviewIds.kinematics && QAHelpers.settledReady($0)
        }, debug.label)

        // Bump remote version to 2, then draw locally and save to cloud.
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        QAHelpers.enableFingerDraws(app, debug: debug)
        QAHelpers.dragCanvas(app)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 10) { QAHelpers.strokes($0).first == 1 }, debug.label)
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 2)

        // The newer save is never written over: the upload waits for an answer (#43).
        let keepMine = app.buttons["Keep mine as a copy"]
        XCTAssertTrue(keepMine.waitForExistence(timeout: 10), debug.label)
        XCTAssertEqual(QAHelpers.intValue(QAHelpers.json(debug.label), "cloudPreviewVersion"), 2, debug.label)
        XCTAssertEqual(QAHelpers.intValue(QAHelpers.json(debug.label), "cloudPreviewConflicts"), 0, debug.label)
        keepMine.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 15) {
            QAHelpers.intValue($0, "cloudPreviewConflicts") >= 1
        }, "Expected conflict copy to be preserved on version clash: \(debug.label)")
        // The tab now shows the other device's version (one red stroke), the newer row untouched.
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { report in
            QAHelpers.intValue(report, "cloudReloads") >= 1 && QAHelpers.strokes(report) == [1]
                && (report["notebookId"] as? String) == PreviewIds.kinematics && QAHelpers.settledReady(report)
        }, debug.label)
        let report = QAHelpers.json(debug.label)
        XCTAssertEqual(QAHelpers.intValue(report, "cloudPreviewVersion"), 2, debug.label)
        XCTAssertEqual(QAHelpers.intValue(report, "cloudStale"), -1, debug.label)
        XCTAssertFalse(app.buttons["Keep mine as a copy"].exists)
    }

    func testSAV06_ConflictBannerOffersKeepMineOrLoadTheirs() {
        let app = QAHelpers.launchLibrary(
            preview: true,
            reset: true,
            extra: ["-xwAutosaveMs", "400", "-xwReplayActions", "cloud-remote-bump,cloud-save-now"]
        )
        app.buttons["Open Kinematics worksheet"].tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) {
            ($0["notebookId"] as? String) == PreviewIds.kinematics && QAHelpers.settledReady($0)
        }, debug.label)

        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        QAHelpers.enableFingerDraws(app, debug: debug)
        QAHelpers.dragCanvas(app)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 10) { QAHelpers.strokes($0).first == 1 }, debug.label)
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 2)

        let keepMine = app.buttons["Keep mine as a copy"]
        let loadTheirs = app.buttons["Load theirs"]
        XCTAssertTrue(
            keepMine.waitForExistence(timeout: 6) && loadTheirs.exists,
            "SAV-06: Conflict should offer 'Keep mine as a copy' and 'Load theirs' actions"
        )
        XCTAssertTrue(app.staticTexts["Changed on another device"].exists)
        // Held, not written over: still the other device's version 2, no copy yet.
        XCTAssertEqual(QAHelpers.intValue(QAHelpers.json(debug.label), "cloudPreviewVersion"), 2, debug.label)
        XCTAssertEqual(QAHelpers.intValue(QAHelpers.json(debug.label), "cloudPreviewConflicts"), 0, debug.label)

        // Load theirs: this tab's stroke is dropped and the newer save shows in place; no copy.
        loadTheirs.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { report in
            QAHelpers.intValue(report, "cloudReloads") >= 1 && QAHelpers.strokes(report) == [1]
                && (report["notebookId"] as? String) == PreviewIds.kinematics && QAHelpers.settledReady(report)
        }, debug.label)
        let report = QAHelpers.json(debug.label)
        XCTAssertEqual(QAHelpers.intValue(report, "cloudPreviewConflicts"), 0, debug.label)
        XCTAssertEqual(QAHelpers.intValue(report, "cloudPreviewVersion"), 2, debug.label)
        XCTAssertEqual((QAHelpers.strokeFacts(report).first?["color"] as? String)?.prefix(7), "#dc2626", debug.label)
        XCTAssertFalse(app.buttons["Load theirs"].exists)
    }

    func testSAV06_CleanTabReloadsNewerVersionInPlace() {
        let app = QAHelpers.launchLibrary(
            preview: true,
            reset: true,
            extra: ["-xwReplayActions", "cloud-remote-bump,cloud-check-now"]
        )
        app.buttons["Open Kinematics worksheet"].tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) {
            ($0["notebookId"] as? String) == PreviewIds.kinematics && QAHelpers.settledReady($0)
        }, debug.label)
        let zoom = QAHelpers.number(QAHelpers.json(debug.label), "zoom")
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        // The check replaces the canvas (the reload), so wait on the reload, not the replay step.
        app.buttons["run-replay"].tap()
        // Nothing unsaved here: no question, the newer save just loads, at the same zoom.
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { report in
            QAHelpers.intValue(report, "cloudReloads") == 1 && QAHelpers.strokes(report) == [1]
                && QAHelpers.settledReady(report)
        }, debug.label)
        let report = QAHelpers.json(debug.label)
        XCTAssertEqual(QAHelpers.number(report, "zoom"), zoom, accuracy: 0.01, debug.label)
        XCTAssertEqual(QAHelpers.intValue(report, "cloudStale"), -1, debug.label)
        XCTAssertFalse(app.buttons["Keep mine as a copy"].exists)
        XCTAssertEqual(QAHelpers.intValue(report, "cloudPreviewConflicts"), 0, debug.label)
    }

    /// #79: a stroke committed after the stale check left for the sync queue (before its "clean"
    /// answer) is kept: the check asks instead of reloading over it.
    func testSAV06_StrokeDuringStaleCheckIsKept() {
        let app = QAHelpers.launchLibrary(
            preview: true,
            reset: true,
            extra: ["-xwAutosaveMs", "400", "-xwReplayActions", "cloud-remote-bump,cloud-check-race"]
        )
        app.buttons["Open Kinematics worksheet"].tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) {
            ($0["notebookId"] as? String) == PreviewIds.kinematics && QAHelpers.settledReady($0)
        }, debug.label)
        XCTAssertEqual(QAHelpers.strokes(QAHelpers.json(debug.label)).reduce(0, +), 0, debug.label)
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        app.buttons["run-replay"].tap()

        // Asked, not reloaded: the stroke drawn during the check is still on the page.
        let keepMine = app.buttons["Keep mine as a copy"]
        XCTAssertTrue(keepMine.waitForExistence(timeout: 10), "#79: expected the conflict banner: \(debug.label)")
        var report = QAHelpers.json(debug.label)
        XCTAssertEqual(QAHelpers.intValue(report, "cloudReloads"), 0, debug.label)
        XCTAssertEqual(QAHelpers.strokes(report).first, 1, debug.label)
        XCTAssertNotEqual((QAHelpers.strokeFacts(report).first?["color"] as? String)?.prefix(7), "#dc2626", debug.label)

        // Keep mine: the stroke becomes a conflict copy, then the tab shows the other device's save.
        // (Give the 400 ms local save time to land: the copy is made from the saved bytes.)
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        keepMine.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { report in
            QAHelpers.intValue(report, "cloudPreviewConflicts") >= 1 && QAHelpers.intValue(report, "cloudReloads") >= 1
                && QAHelpers.strokes(report) == [1] && QAHelpers.settledReady(report)
        }, debug.label)
        report = QAHelpers.json(debug.label)
        XCTAssertEqual((QAHelpers.strokeFacts(report).first?["color"] as? String)?.prefix(7), "#dc2626", debug.label)
        XCTAssertEqual(QAHelpers.intValue(report, "cloudStale"), -1, debug.label)
    }

    /// #79: while the newer save downloads, the canvas takes no ink (the overlay covers it), and
    /// the reload then lands as before.
    func testSAV06_CanvasBlockedWhileReloadDownloads() {
        let app = QAHelpers.launchLibrary(
            preview: true,
            reset: true,
            extra: ["-xwCloudReloadDelayMs", "4000", "-xwReplayActions", "cloud-remote-bump,cloud-check-now"]
        )
        app.buttons["Open Kinematics worksheet"].tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) {
            ($0["notebookId"] as? String) == PreviewIds.kinematics && QAHelpers.settledReady($0)
        }, debug.label)
        QAHelpers.enableFingerDraws(app, debug: debug)
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        app.buttons["run-replay"].tap()

        let overlay = app.staticTexts["opening-progress"]
        XCTAssertTrue(overlay.waitForExistence(timeout: 5), "#79: expected the loading overlay during the reload")
        XCTAssertEqual(overlay.label, "Loading the newer version…")
        // A finger stroke on the canvas while the download runs draws nothing.
        QAHelpers.dragCanvas(app)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        XCTAssertTrue(overlay.exists, "The reload finished before the stroke; raise -xwCloudReloadDelayMs")
        XCTAssertEqual(QAHelpers.strokes(QAHelpers.json(debug.label)).reduce(0, +), 0, debug.label)

        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 25) { report in
            QAHelpers.intValue(report, "cloudReloads") == 1 && QAHelpers.strokes(report) == [1]
                && QAHelpers.settledReady(report)
        }, debug.label)
        XCTAssertFalse(overlay.exists)
        let report = QAHelpers.json(debug.label)
        XCTAssertEqual((QAHelpers.strokeFacts(report).first?["color"] as? String)?.prefix(7), "#dc2626", debug.label)
        XCTAssertEqual(QAHelpers.intValue(report, "cloudStale"), -1, debug.label)
        XCTAssertFalse(app.buttons["Keep mine as a copy"].exists)
    }

    /// #79: an edit that still reaches the document during the download (not through the
    /// overlay, e.g. a keyboard command) is kept: no swap, the tab asks Keep mine / Load theirs.
    func testSAV06_EditDuringReloadDownloadIsKept() {
        let app = QAHelpers.launchLibrary(
            preview: true,
            reset: true,
            extra: [
                "-xwAutosaveMs", "400", "-xwCloudReloadDelayMs", "2500",
                "-xwReplayActions", "cloud-remote-bump,cloud-check-then-edit",
            ]
        )
        app.buttons["Open Kinematics worksheet"].tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) {
            ($0["notebookId"] as? String) == PreviewIds.kinematics && QAHelpers.settledReady($0)
        }, debug.label)
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        app.buttons["run-replay"].tap()

        let keepMine = app.buttons["Keep mine as a copy"]
        XCTAssertTrue(keepMine.waitForExistence(timeout: 20), "#79: expected the conflict banner: \(debug.label)")
        XCTAssertFalse(app.staticTexts["opening-progress"].exists)
        var report = QAHelpers.json(debug.label)
        XCTAssertEqual(QAHelpers.intValue(report, "cloudReloads"), 0, debug.label)
        XCTAssertEqual(QAHelpers.strokes(report).first, 1, debug.label)
        XCTAssertNotEqual((QAHelpers.strokeFacts(report).first?["color"] as? String)?.prefix(7), "#dc2626", debug.label)

        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        keepMine.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 25) { report in
            QAHelpers.intValue(report, "cloudPreviewConflicts") >= 1 && QAHelpers.intValue(report, "cloudReloads") >= 1
                && QAHelpers.strokes(report) == [1] && QAHelpers.settledReady(report)
        }, debug.label)
        report = QAHelpers.json(debug.label)
        XCTAssertEqual((QAHelpers.strokeFacts(report).first?["color"] as? String)?.prefix(7), "#dc2626", debug.label)
    }

    // MARK: - Parity gap tests (TAB-11, PDF-08..12, ERS-04, TLS-02, FND-01..03, CLD-06)

    func testTAB11_TabDragToReorderChangesTabOrder() {
        let app = QAHelpers.launchLibrary(preview: true, reset: true)
        app.buttons["Open Kinematics worksheet"].tap()
        let debug = app.staticTexts["xw-debug"]
        XCTAssertTrue(debug.waitForExistence(timeout: 20))
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.settledReady($0) }, debug.label)
        app.buttons["toolbar-documents"].tap()
        app.buttons["Open Marking notes"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            QAHelpers.intValue($0, "tabCount") == 2 && QAHelpers.settledReady($0)
        }, debug.label)

        let tab1 = app.buttons["tab-\(PreviewIds.kinematics)"]
        let tab2 = app.buttons["tab-\(PreviewIds.marking)"]
        XCTAssertTrue(tab1.waitForExistence(timeout: 5))
        XCTAssertTrue(tab2.waitForExistence(timeout: 5))
        tab2.press(forDuration: 0.6, thenDragTo: tab1)

        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 5) {
            let ids = $0["tabIds"] as? [String] ?? []
            return ids.first == PreviewIds.marking
        }, "TAB-11: Dragging tab 2 before tab 1 should reorder tabs: \(debug.label)")
        // Document state kept: same tabs, the active tab is still Marking notes, nothing reloaded.
        let report = QAHelpers.json(debug.label)
        XCTAssertEqual(report["tabIds"] as? [String], [PreviewIds.marking, PreviewIds.kinematics], debug.label)
        XCTAssertEqual(report["activeTabId"] as? String, PreviewIds.marking, debug.label)
        XCTAssertEqual(report["notebookId"] as? String, PreviewIds.marking, debug.label)
        XCTAssertTrue(QAHelpers.waitUntil(debug) { _ in tab2.frame.maxX <= tab1.frame.minX + 1 }, "\(tab2.frame) \(tab1.frame)")
        // A tap after the drag still switches tabs.
        tab1.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) {
            ($0["activeTabId"] as? String) == PreviewIds.kinematics && QAHelpers.settledReady($0)
        }, debug.label)
    }

    func testPDF08_AppendPdfPagesActionExists() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "3"])
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["pdfAttached"] as? Bool) == true }, debug.label)
        app.buttons["tool-options"].tap()
        let appendPdf = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Append PDF' OR label CONTAINS[c] 'Insert PDF' OR label CONTAINS[c] 'Import PDF'")).firstMatch
        XCTAssertTrue(appendPdf.waitForExistence(timeout: 3), "PDF-08: File menu should offer Append PDF pages")
    }

    func testPDF09_PDF10_PdfOutlineAndBookmarksInSidebar() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "3"])
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["pdfAttached"] as? Bool) == true }, debug.label)
        app.buttons["toolbar-pages"].tap()
        let outline = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Outline' OR label CONTAINS[c] 'Contents'")).firstMatch
        let bookmarks = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Bookmark'")).firstMatch
        XCTAssertTrue(
            outline.waitForExistence(timeout: 3) && bookmarks.exists,
            "PDF-09 / PDF-10: Page sidebar should include Outline and Bookmarks views"
        )
    }

    func testPDF11_PDF12_ReadModeAndPdfTextSelection() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "3"])
        XCTAssertTrue(QAHelpers.waitUntil(debug) { ($0["pdfAttached"] as? Bool) == true }, debug.label)
        // Read lives behind More tools (UI_SPEC §5).
        app.buttons["more-tools"].tap()
        let readBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Read' OR identifier == 'tool-hand' OR identifier == 'tool-read'")).firstMatch
        XCTAssertTrue(readBtn.waitForExistence(timeout: 3), "PDF-11 / PDF-12: Toolbar should expose Read mode / PDF text selection")
    }

    func testERS04_HighlighterOnlyEraserModeExists() {
        let (app, debug) = QAHelpers.launchCanvas(extra: ["-xwReplay", "erase-highlighter-only", "-xwStabilizer", "off"])
        app.buttons["tool-eraser"].tap()
        let hlOnly = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Highlighter only' OR label CONTAINS[c] 'Highlight only'")).firstMatch
        if !hlOnly.waitForExistence(timeout: 2) {
            app.buttons["tool-eraser"].tap()
        }
        XCTAssertTrue(hlOnly.waitForExistence(timeout: 3), "ERS-04: Eraser options should include Highlighter-only mode")
        app.buttons["eraser-stroke"].tap()
        hlOnly.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { report in
            report["eraserHighlighterOnly"] as? Bool == true && report["eraserMode"] as? String == "stroke"
        }, debug.label)
        XCTAssertEqual(hlOnly.value as? String, "on")

        // A pen line and a highlighter line, one eraser pass through both: only the highlighter goes.
        QAHelpers.runReplayStep(app, debug: debug, expectedStep: 1)
        XCTAssertTrue(QAHelpers.waitUntil(debug, timeout: 20) { report in
            report["replayDone"] as? Bool == true && QAHelpers.strokes(report) == [1]
        }, debug.label)
        let facts = QAHelpers.strokeFacts(QAHelpers.json(debug.label))
        XCTAssertEqual(facts.first?["tool"] as? String, "pen", debug.label)

        // One undo brings the highlighter back.
        app.buttons["undo"].tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.strokes($0) == [2] }, debug.label)

        // Toggle off again: the next pass would take any stroke.
        hlOnly.tap()
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["eraserHighlighterOnly"] as? Bool == false }, debug.label)
    }

    func testTLS02_StudyTapeToolExists() {
        let (app, _) = QAHelpers.launchCanvas()
        app.buttons["more-tools"].tap()
        let tape = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Tape'")).firstMatch
        XCTAssertTrue(tape.waitForExistence(timeout: 3), "TLS-02: More tools menu should include Study tape")
    }

    func testFND01_FindInDocumentShortcutOpensSearchBar() {
        let (app, debug) = QAHelpers.launchCanvas(blank: false, extra: ["-xwPdfPages", "3", "-xwPdfText"])
        QAHelpers.typeKey(app, "f", modifierFlags: .command)
        let findField = app.searchFields.firstMatch.exists
            ? app.searchFields.firstMatch
            : app.textFields.matching(NSPredicate(format: "placeholderValue CONTAINS[c] 'Find' OR label CONTAINS[c] 'Find'")).firstMatch
        XCTAssertTrue(findField.waitForExistence(timeout: 3), "FND-01..03: Cmd+F should open Find in document bar")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { $0["findOpen"] as? Bool == true }, debug.label)
        // The field has the keyboard focus: typing searches straight away.
        app.typeText("momentum")
        XCTAssertTrue(QAHelpers.waitUntil(debug) { QAHelpers.intValue($0, "findCount") == 3 }, debug.label)
    }

    func testCLD06_GoogleDriveAndProPlanInSettings() {
        XCTExpectFailure("Issues #3 and #4: Google Drive sync (#3) and Pro plan (#4) are not yet implemented on iOS")
        let app = QAHelpers.launchLibrary(preview: false, reset: true)
        app.buttons["open-settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings-sheet"].waitForExistence(timeout: 5))
        let drive = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Google Drive'")).firstMatch
        let pro = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Pro'")).firstMatch
        XCTAssertTrue(drive.exists && pro.exists, "CLD-06: Settings should show Google Drive sync (#3) and Pro plan (#4)")
    }
}
