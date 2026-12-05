import UIKit
import XoppCore
import XoppRender
import XoppSync
import Observation

enum CanvasInkGesture {
    case draw
    case ruler
    case shape
    case edge
    case laser
    case read
    case tapeHold
    case tapeErase
}

extension CanvasViewController {
    func setupInk() {
        pipeline = InkInputPipeline(surface: wetView, counters: counters)
        laserController = LaserController(overlay: laserView, scrollView: scrollView)
        laserController.onStateChange = { [weak self] in
            self?.publishDebug()
        }
        eraser = EraserController()
        eraser.mode = EraserController.storedMode()
        eraser.highlighterOnly = EraserController.storedHighlighterOnly()
        toolbar.setEraserHighlighterOnly(eraser.highlighterOnly)
        eraser.attach(to: wetView)
        eraser.document = { [weak self] in self?.document }
        eraser.repaint = { [weak self] page, strokes, from in
            self?.repaintAffected(page: page, strokes: strokes, fromRevision: from)
        }
        eraser.push = { [weak self] edits in
            self?.coordinator.push(edits)
        }
        pencil = PencilInteractionController()
        pencil.attach(to: view)
        pencil.allowsActions = { [weak self] in self?.penDown != true }
        pencil.onSwitchEraser = { [weak self] in self?.switchEraserFromPencil() }
        pencil.onSwitchPrevious = { [weak self] in self?.switchToPreviousTool() }
        pencil.onColor = { [weak self] color in
            guard let self, !self.penDown, self.editorTool != .laser else { return }
            self.inkColor = color
            self.formulaColor = color
            self.saveInk()
            self.toolbar.setInk(color: self.inkColor, width: self.inkWidth, style: self.inkStyle)
            self.publishDebug()
        }
        pencil.onTool = { [weak self] tool in self?.setEditorTool(tool) }
        pencil.onSizeSlot = { [weak self] slot in self?.applySizeSlot(slot) }
        hover.onHover = { [weak self] point in
            self?.eraserHover(point)
        }
        coordinator = CommitCoordinator(document: document, history: session?.history)
        coordinator.onEdit = { [weak self] in
            self?.cachedStrokeCounts = nil
            self?.session?.noteEdit()
            self?.publishDebug()
        }
        wetView.render = { [weak self] context, rect in
            self?.pipeline?.render(in: context, mustCover: rect)
        }
        coordinator.onHistory = { [weak self] undo, redo in
            self?.toolbar.setHistory(canUndo: undo, canRedo: redo)
        }
        toolbar.onTool = { [weak self] tool in
            self?.setEditorTool(tool)
        }
        toolbar.onTapeErase = { [weak self] on in
            guard let self, !self.penDown else { return }
            self.tapeErase = on
            self.toolbar.reflect(tapeErase: on)
            self.publishDebug()
        }
        toolbar.onEraserMode = { [weak self] mode in
            guard let self, !self.penDown else { return }
            self.eraser.mode = mode
            UserDefaults.standard.set(mode.rawValue, forKey: PrefKeys.eraserMode)
            self.toolbar.reflect(tool: self.editorTool, mode: mode)
            self.publishDebug()
        }
        toolbar.onEraserHighlighterOnly = { [weak self] on in
            guard let self, !self.penDown else { return }
            self.eraser.highlighterOnly = on
            UserDefaults.standard.set(on, forKey: EraserController.highlighterOnlyKey)
            self.toolbar.setEraserHighlighterOnly(on)
            self.publishDebug()
        }
        toolbar.onWidth = { [weak self] width in
            guard let self, !self.penDown, self.editorTool != .laser else { return }
            self.inkWidth = width
            self.saveInk()
            self.toolbar.setInk(color: self.inkColor, width: self.inkWidth, style: self.inkStyle)
            self.publishDebug()
        }
        toolbar.onColor = { [weak self] color in
            guard let self, !self.penDown, self.editorTool != .laser else { return }
            self.inkColor = color
            self.formulaColor = color
            self.saveInk()
            self.toolbar.setInk(color: self.inkColor, width: self.inkWidth, style: self.inkStyle)
            self.publishDebug()
        }
        toolbar.onStyle = { [weak self] style in
            guard let self else { return }
            guard !self.penDown, self.editorTool != .laser else {
                // Refused mid-stroke: put the card back on the style the tool is really using.
                self.toolbar.setInk(color: self.inkColor, width: self.inkWidth, style: self.inkStyle)
                return
            }
            self.inkStyle = style
            self.saveInk()
            self.toolbar.setInk(color: self.inkColor, width: self.inkWidth, style: self.inkStyle)
            self.publishDebug()
        }
        toolbar.onUndo = { [weak self] in self?.performUndo() }
        toolbar.onRedo = { [weak self] in self?.performRedo() }
        toolbar.onPenType = { [weak self] type in
            self?.setPenType(type, save: true)
        }
        toolbar.onStabilizer = { [weak self] level in
            self?.setStabilizer(level, save: true)
        }
        toolbar.onFingerDrawsMenu = { [weak self] on in
            self?.setFingerDraws(on, save: true)
        }
        toolbar.onChromeChanged = { [weak self] in
            self?.publishDebug()
        }
        toolbar.onLatency = { [weak self] on in
            #if DEBUG
            guard let self else { return }
            self.showLatency = on
            self.hud.setShown(on)
            var settings = AppSettings.load()
            settings.latencyHUD = on
            settings.saveLatency()
            self.toolbar.setOptions(
                penType: self.penType,
                stabilizer: self.stabilizerLevel,
                fingerDraws: self.fingerDraws,
                showLatency: on
            )
            self.publishDebug()
            #endif
        }
        holdSnap = HoldToSnapController()
        holdSnap.pipeline = pipeline
        holdSnap.feedbackView = wetView
        shapeTool = ShapeToolController()
        shapeTool.onCommit = { [weak self] stroke, page in
            self?.pipeline.cancel()
            self?.commit(stroke, pageIndex: page)
        }
        shapeTool.onPreview = { [weak self] stroke, anchor in
            self?.pipeline.showPreview(
                stroke,
                pageWidth: anchor.pageWidth,
                pageHeight: anchor.pageHeight,
                view: InkGeometry.inkView(anchor: anchor),
                clip: InkGeometry.pageClip(anchor: anchor)
            )
        }
        shapeTool.onClear = { [weak self] in self?.pipeline.cancel() }
        shapeTool.onSplineActive = { [weak self] active in self?.setSplineBarVisible(active) }
        splineBar.onDone = { [weak self] in self?.finishSpline(keep: true) }
        splineBar.onCancel = { [weak self] in self?.finishSpline(keep: false) }
        splineDoubleTap.numberOfTapsRequired = 2
        splineDoubleTap.cancelsTouchesInView = false
        splineDoubleTap.delaysTouchesBegan = false
        splineDoubleTap.delaysTouchesEnded = false
        splineDoubleTap.delegate = SimultaneousGestureDelegate.shared
        splineDoubleTap.isEnabled = false
        splineDoubleTap.addTarget(self, action: #selector(splineDoubleTapped))
        view.addGestureRecognizer(splineDoubleTap)
        rulerController = RulerController()
        toolbar.onRuler = { [weak self] _ in self?.toggleRuler() }
        toolbar.onCloud = { MainActor.assumeIsolated { CloudSession.shared.saveToCloud() } }
        observeCloudStatus()
        toolbar.onShape = { [weak self] kind in
            guard let self else { return }
            // Picking another shape keeps the curve built so far.
            if kind != self.shapeTool.kind { self.finishSpline(keep: true) }
            self.shapeTool.kind = kind
        }
        toolbar.onHighlightShape = { [weak self] kind in self?.shapeTool.highlight = kind }
        toolbar.onShapeFill = { [weak self] fill in
            self?.shapeTool.fill = fill
            self?.publishDebug()
        }
        let tools = ToolState.load()
        squiggleEnabled = storedSquiggle()
        #if DEBUG
        showLatency = AppSettings.load().latencyHUD
        hud.setShown(showLatency)
        #endif
        toolbar.reflect(tool: editorTool, mode: eraser.mode)
        setPenType(tools.penType, save: false)
        setStabilizer(tools.stabilizer, save: false)
        penSeen = tools.penSeen
        fingerDrawsChosen = tools.fingerDrawsChosen
        setFingerDraws(tools.fingerDraws, save: false)
        holdShape = storedHoldShape()
        loadInk()
        shapeTool.kind = toolbar.selectedShape
        shapeTool.highlight = toolbar.selectedHighlight
        shapeTool.fill = toolbar.shapeFill
        toolbar.setInk(color: inkColor, width: inkWidth, style: inkStyle)

        let finger = NSNumber(value: UITouch.TouchType.direct.rawValue)
        scrollView.panGestureRecognizer.allowedTouchTypes = [finger]
        scrollView.pinchGestureRecognizer?.allowedTouchTypes = [finger]
        strokeGesture.accepts = { [weak self] touch, event in
            self?.inkAccepts(touch, event) ?? false
        }
        strokeGesture.onBegin = { [weak self] touch, event in
            self?.inkBegan(touch, event)
        }
        strokeGesture.onMove = { [weak self] touch, event in
            self?.inkMoved(touch, event)
        }
        strokeGesture.onEnd = { [weak self] touch, event in
            self?.inkEnded(touch, event)
        }
        strokeGesture.onCancel = { [weak self] in
            self?.inkCancelled()
        }
        strokeGesture.onEstimate = { [weak self] touch in
            guard let index = touch.estimationUpdateIndex?.intValue else { return }
            guard let pressure = PencilSampling.pressure(of: touch) else { return }
            let final = !PencilSampling.expectsForceUpdate(touch)
            self?.pipeline.updateEstimatedForce(index: index, pressure: pressure, final: final)
        }
        strokeGesture.onArmed = { [weak self] in
            self?.setPenDown(true)
        }
        palm.attach(scrollView)
        scrollView.requiresFailure = { [weak self] gesture, other in
            guard let self, self.fingerDraws, !self.spacePanHeld, other === self.strokeGesture else { return false }
            return gesture === self.scrollView.panGestureRecognizer || gesture === self.scrollView.pinchGestureRecognizer
        }
        view.addGestureRecognizer(strokeGesture)
        selection = SelectionController()
        selection.attach(self)
        selection.setEnabled(false)
        selection.onBoardChange = { ClipboardService.shared.store($0) }
        touchCommands = MultiTouchCommandRecognizer()
        touchCommands.penIsDown = { [weak self] in self?.penDown == true }
        touchCommands.lastPenAt = { [weak self] in self?.palm.lastPenAt }
        touchCommands.onCommand = { [weak self] command in self?.runTouchCommand(command) }
        touchCommands.onThreeFingers = { [weak self] down in self?.holdZoomForThreeFingers(down) }
        view.addGestureRecognizer(touchCommands)
        images = ImageInsertController()
        images.canvas = self
        textTool = TextToolController()
        textTool.attach(self)
        toolbar.onTextFont = { [weak self] font in self?.textTool.setFont(font) }
        toolbar.onTextSize = { [weak self] size in self?.textTool.setSize(size) }
        toolbar.onTextColor = { [weak self] color in
            self?.textTool.setColor(color)
            self?.formulaColor = color
        }
        latex = LatexController()
        latex.attach(self)
        toolbar.onFormula = { [weak self] in
            self?.textTool.commit()
            self?.setEditorTool(.latex)
        }
        FileMenu.onInsertPhotos = { [weak self] in self?.images.presentPhotos() }
        FileMenu.onInsertFiles = { [weak self] in self?.images.presentFiles() }
        FileMenu.onPasteImage = { [weak self] in self?.images.pasteFromSystem() }
        FileMenu.onShortcuts = { [weak self] in self?.keyShortcuts() }
        toolbar.onSelectColor = { [weak self] color in
            // Picks the pen colour and recolours the selection in one undo step (SEL-08).
            guard let self, !self.penDown else { return }
            self.penColor = color
            self.saveInk()
            self.selection.recolour()
            self.publishDebug()
        }
        toolbar.onSelectWidth = { [weak self] width in
            guard let self, !self.penDown else { return }
            self.selection.restyleWidth(width)
            self.publishDebug()
        }
        toolbar.onKeepWidth = { [weak self] on in
            guard let self else { return }
            self.selection.keepWidth = on
            self.publishDebug()
        }
        toolbar.onSelectMode = { [weak self] lasso in
            self?.selection.mode = lasso ? .lasso : .rect
            self?.toolbar.selectLasso = lasso
            self?.toolbar.reflect(tool: .select, mode: self?.eraser.mode ?? .stroke)
        }

        #if DEBUG
        let args = LaunchArgs.current
        if let index = args.firstIndex(of: "-xwReplayActions"), args.index(after: index) < args.endIndex {
            let raw = args[args.index(after: index)]
            let names = raw.split(separator: ",").map(String.init).filter { !$0.isEmpty }
            if !names.isEmpty {
                replayActionQueue = names
                runReplayButton.isHidden = !debug.uiTest
            }
        }
        if let index = args.firstIndex(of: "-xwReplay"), args.index(after: index) < args.endIndex {
            let name = args[args.index(after: index)]
            if !name.hasPrefix("-") {
                if SelectionReplay.isScript(name) || TouchReplay.isScript(name) {
                    replayScript = name
                } else {
                    let file = StrokeReplay.load(named: name)
                    replayStrokes = file?.strokes ?? []
                    replayPan = file?.panPoints
                    if let age = file?.panAgeMs { replayPanAgeMs = age }
                    if replayStrokes.isEmpty {
                        replayError = "missing \(name)"
                    }
                }
                runReplayButton.isHidden = !debug.uiTest
            }
        }
        #endif
    }

    func setPenType(_ type: PenType, save: Bool) {
        guard !penDown else { return }
        penType = type
        if save {
            let state = ToolState(penType: type, stabilizer: stabilizerLevel, fingerDraws: fingerDraws, penSeen: penSeen, fingerDrawsChosen: fingerDrawsChosen)
            state.savePenType()
        }
        toolbar.setOptions(penType: penType, stabilizer: stabilizerLevel, fingerDraws: fingerDraws, showLatency: showLatency)
        publishDebug()
    }

    func setStabilizer(_ level: StabilizerLevel, save: Bool) {
        guard !penDown else { return }
        stabilizerLevel = level
        if save {
            let state = ToolState(penType: penType, stabilizer: level, fingerDraws: fingerDraws, penSeen: penSeen, fingerDrawsChosen: fingerDrawsChosen)
            state.saveStabilizer()
        }
        toolbar.setOptions(penType: penType, stabilizer: stabilizerLevel, fingerDraws: fingerDraws, showLatency: showLatency)
        publishDebug()
    }

    @objc func toggleFingerDraws() {
        setFingerDraws(!fingerDraws, save: true)
    }

    func setFingerDraws(_ on: Bool, save: Bool) {
        guard !penDown else { return }
        fingerDraws = on
        strokeGesture.setFingerDraws(on)
        fingerButton.accessibilityValue = on ? "on" : "off"
        if save {
            fingerDrawsChosen = true
            let state = ToolState(penType: penType, stabilizer: stabilizerLevel, fingerDraws: on, penSeen: penSeen, fingerDrawsChosen: true)
            state.saveFingerDraws()
        }
        toolbar.setOptions(penType: penType, stabilizer: stabilizerLevel, fingerDraws: fingerDraws, showLatency: showLatency)
        publishDebug()
    }

    #if DEBUG
    @objc func runReplay() {
        guard !penDown else { return }
        if !replayActionQueue.isEmpty {
            let script = replayActionQueue.removeFirst()
            replayDone = false
            if TouchReplay.isScript(script) {
                TouchReplay.run(script, on: self)
            } else if SelectionReplay.isScript(script) {
                SelectionReplay.run(script, on: self)
            }
            replayStep += 1
            replayDone = true
            publishDebug()
            return
        }
        if let script = replayScript {
            replayDone = false
            if TouchReplay.isScript(script) {
                TouchReplay.run(script, on: self)
            } else {
                SelectionReplay.run(script, on: self)
            }
            replayStep += 1
            replayDone = true
            publishDebug()
            return
        }
        guard !replayStrokes.isEmpty else { return }
        replayDone = false
        wetView.meter.reset()
        publishHashes = false
        let now = ProcessInfo.processInfo.systemUptime * 1000
        var rolled = false
        if let pan = replayPan {
            let start = scrollView.contentOffset
            let zoom = scrollView.zoomScale
            palm.simulateGesture(
                savedOffset: start,
                savedZoom: zoom,
                startedAt: now - replayPanAgeMs,
                moved: pan,
                active: true
            )
            scrollView.setContentOffset(CGPoint(x: start.x, y: start.y + pan), animated: false)
            rolled = palm.rollBackIfNeeded(penAt: now)
        }
        let stopped = scrollView.stopMotion()
        if rolled || stopped {
            markFrameDirty()
            sync(.settled, refreshPreviews: false)
        }
        let clock = ProcessInfo.processInfo.systemUptime * 1000
        for stroke in replayStrokes {
            guard scrollView.pageViews.indices.contains(stroke.page) else { continue }
            let pageView = scrollView.pageViews[stroke.page]
            let anchor = StrokeAnchor(
                pageIndex: pageView.index,
                pageFrame: pageView.frame,
                zoom: scrollView.zoomScale,
                contentOffset: scrollView.contentOffset,
                screenScale: scrollView.screenScale,
                pageWidth: pageView.page.width,
                pageHeight: pageView.page.height
            )
            var samples = stroke.samples.map { sample in
                placedSample(sample, anchor: anchor, clock: clock)
            }
            if let offset = stroke.edgeOffset, let ruler = rulerController.model {
                samples = samples.enumerated().map { index, sample in
                    let y = ruler.y + offset + sin(Double(index)) * 3
                    return InkSample(
                        x: sample.x,
                        y: min(max(0, y), anchor.pageHeight),
                        time: sample.time,
                        pressure: sample.pressure,
                        estimateIndex: sample.estimateIndex
                    )
                }
            }
            let predicted = stroke.predicted.map { group in
                group.map { placedSample($0, anchor: anchor, clock: clock) }
            }
            guard let first = samples.first else { continue }
            if stroke.erases {
                setPenDown(true)
                eraser.begin(
                    pageIndex: anchor.pageIndex,
                    pagePoint: CGPoint(x: first.x, y: first.y),
                    screenPoint: InkGeometry.screenPoint(page: CGPoint(x: first.x, y: first.y), anchor: anchor),
                    anchor: anchor
                )
                for sample in samples.dropFirst() {
                    let page = CGPoint(x: sample.x, y: sample.y)
                    eraser.move(pagePoints: [page], screenPoint: InkGeometry.screenPoint(page: page, anchor: anchor))
                }
                eraser.end()
                setPenDown(false)
                continue
            }
            if let last = samples.last,
               let side = rulerController.edge(
                pagePoint: CGPoint(x: first.x, y: first.y),
                zoom: anchor.zoom,
                tool: stroke.tool == .highlighter ? .highlighter : .pen,
                highlight: .free
               ),
               let ends = rulerController.lockedEnds(
                start: CGPoint(x: first.x, y: first.y),
                current: CGPoint(x: last.x, y: last.y),
                side: side,
                width: stroke.width
               ) {
                let locked = pathStroke(stroke.tool, [ends.0, ends.1], stroke.color, stroke.width, kind: "line")
                rulerController.clearLabel()
                commit(locked, pageIndex: anchor.pageIndex)
                continue
            }
            setPenDown(true)
            pipeline.begin(
                pageIndex: anchor.pageIndex,
                pageWidth: anchor.pageWidth,
                pageHeight: anchor.pageHeight,
                tool: stroke.tool,
                color: stroke.color,
                width: stroke.width,
                sample: first,
                view: InkGeometry.inkView(anchor: anchor),
                clip: InkGeometry.pageClip(anchor: anchor),
                penType: penType,
                stabilizer: stabilizerLevel,
                pointer: "pen"
            )
            wetView.layer.displayIfNeeded()
            applyReplayUpdates(stroke.updates, stored: 1, tail: false, sampleCount: samples.count)
            if let firstPredicted = predicted.first, !firstPredicted.isEmpty {
                pipeline.move(coalesced: [], predicted: firstPredicted)
                wetView.layer.displayIfNeeded()
            }
            if samples.count > 1 {
                for (offset, sample) in samples.dropFirst().enumerated() {
                    let index = offset + 1
                    let ahead = index < predicted.count ? predicted[index] : []
                    pipeline.move(coalesced: [sample], predicted: ahead)
                    wetView.layer.displayIfNeeded()
                    applyReplayUpdates(stroke.updates, stored: index + 1, tail: false, sampleCount: samples.count)
                }
            }
            applyReplayUpdates(stroke.updates, stored: samples.count, tail: true, sampleCount: samples.count)
            if stroke.restMs > 0 {
                holdSnap.reset()
                holdSnap.zoom = anchor.zoom
                holdSnap.enabled = holdShape
                holdSnap.note(screen: InkGeometry.screenPoint(page: CGPoint(x: first.x, y: first.y), anchor: anchor))
                for sample in samples.dropFirst() {
                    if holdSnap.snapped {
                        if holdSnap.kind == .line || holdSnap.kind == .curve {
                            holdSnap.follow(to: Pt(x: sample.x, y: sample.y))
                        }
                    } else {
                        holdSnap.note(screen: InkGeometry.screenPoint(page: CGPoint(x: sample.x, y: sample.y), anchor: anchor))
                    }
                }
                let until = Date().addingTimeInterval(stroke.restMs / 1000)
                while Date() < until {
                    RunLoop.current.run(mode: .default, before: until)
                }
                holdSnap.cancelPending()
            }
            guard let finished = pipeline.end(sample: samples.last ?? first, squiggle: squiggleCheck(pageIndex: anchor.pageIndex)) else {
                setPenDown(false)
                continue
            }
            setPenDown(false)
            finishInk(finished, pageIndex: anchor.pageIndex)
        }
        publishHashes = true
        replayDone = true
        replayStep += 1
        publishDebug()
    }
    #endif

    @objc func forceRerender() {
        publishHashes = true
        for pageView in scrollView.pageViews {
            for record in pageView.tiles.records.values {
                record.imageRevision = nil
            }
        }
        markFrameDirty()
        sync(.settled)
    }

    func performUndo() {
        guard !penDown else { return }
        textTool?.closeWithoutCommit()
        selection?.clear()
        pageSidebar.selected.removeAll()
        let structure = document.structureGeneration
        let before = document.pages.map(\.revision)
        let strokes = coordinator.peekUndoStrokes()
        let pages = coordinator.undo()
        cachedStrokeCounts = nil
        if document.structureGeneration != structure {
            flushPageIndexCaches()
        } else if strokes.isEmpty {
            for page in pages { invalidatePageTiles(page) }
        } else {
            for item in strokes {
                let from = item.page < before.count ? before[item.page] : 0
                refreshTiles(page: item.page, stroke: item.stroke, fromRevision: from)
            }
        }
        markFrameDirty()
        sync(.settled)
        refreshStructureChrome()
        publishDebug()
    }

    func performRedo() {
        guard !penDown else { return }
        textTool?.closeWithoutCommit()
        selection?.clear()
        pageSidebar.selected.removeAll()
        let structure = document.structureGeneration
        let before = document.pages.map(\.revision)
        let strokes = coordinator.peekRedoStrokes()
        let pages = coordinator.redo()
        cachedStrokeCounts = nil
        if document.structureGeneration != structure {
            flushPageIndexCaches()
        } else if strokes.isEmpty {
            for page in pages { invalidatePageTiles(page) }
        } else {
            for item in strokes {
                guard scrollView.pageViews.indices.contains(item.page) else { continue }
                let from = item.page < before.count ? before[item.page] : 0
                let pageView = scrollView.pageViews[item.page]
                let result = pageView.appendStroke(
                    item.stroke,
                    layerIndex: item.layer,
                    fromRevision: from,
                    counters: counters
                )
                if !result.committed {
                    refreshTiles(page: item.page, stroke: item.stroke, fromRevision: from)
                }
            }
        }
        markFrameDirty()
        sync(.settled)
        refreshStructureChrome()
        publishDebug()
    }

    #if DEBUG
    private func placedSample(_ sample: InkSample, anchor: StrokeAnchor, clock: Double) -> InkSample {
        InkSample(
            x: min(max(0, sample.x), anchor.pageWidth),
            y: min(max(0, sample.y), anchor.pageHeight),
            time: clock + sample.time,
            pressure: sample.pressure,
            estimateIndex: sample.estimateIndex
        )
    }

    private func applyReplayUpdates(_ updates: [ReplayUpdate], stored: Int, tail: Bool, sampleCount: Int) {
        if !tail {
            for update in updates where !update.afterAll && update.at == stored {
                pipeline.updateEstimatedForce(index: update.index, pressure: update.pressure, final: true)
            }
            return
        }
        for update in updates where !update.afterAll && update.at > sampleCount {
            pipeline.updateEstimatedForce(index: update.index, pressure: update.pressure, final: true)
        }
        for update in updates where update.afterAll {
            pipeline.updateEstimatedForce(index: update.index, pressure: update.pressure, final: true)
        }
    }
    #endif

    private func inkAccepts(_ touch: UITouch, _ event: UIEvent) -> Bool {
        // ZOM-06: while Space is held every contact pans.
        if spacePanHeld { return false }
        // SHP-17: a contact on a shape handle of a finger-tap edit drags the handle (Select recogniser).
        if selection?.shapeEditOpen == true, selection.handleHit(screen: touch.location(in: view)) { return false }
        let pencil = touch.type == .pencil
        let mouse = touch.type == .indirectPointer
        let screen = touch.preciseLocation(in: wetView)
        if let pageView = pageView(at: screen) {
            let point = pagePoint(screen, on: pageView)
            if rulerController.hit(pagePoint: point, zoom: scrollView.zoomScale) != nil {
                let location = touch.location(in: view)
                if let hit = view.hitTest(location, with: event), isChrome(hit) { return false }
                return true
            }
        }
        if editorTool == .read {
            // Read mode: a pen, mouse or finger-draws contact that lands on PDF text selects it;
            // everything else pans (PDF-11 / PDF-12).
            guard pencil || mouse || fingerDraws else { return false }
            guard readAccepts(screen: touch.preciseLocation(in: wetView)) else { return false }
            guard let hit = view.hitTest(touch.location(in: view), with: event) else { return true }
            return !isChrome(hit)
        }
        switch editorTool {
        case .pen, .highlighter, .eraser, .shape, .laser, .tape:
            break
        case .select, .text, .latex, .read:
            return false
        }
        if !pencil && !mouse && !fingerDraws { return false }
        if !pencil && !mouse && palm.shouldReject(touch) { return false }
        let point = touch.location(in: view)
        guard let hit = view.hitTest(point, with: event) else { return true }
        return !isChrome(hit)
    }

    private func isChrome(_ view: UIView) -> Bool {
        var current: UIView? = view
        while let item = current {
            if item is UIControl || item is EditorToolbar || item is OptionsPill || item is ToolPopover || item is MoreToolsPopover || item is SelectionActionBar || item is LatexDialog || item is SplineFinishBar { return true }
            if item === self.view { break }
            current = item.superview
        }
        return false
    }

    private func inkBegan(_ touch: UITouch, _ event: UIEvent) {
        guard !penDown else { return }
        toolbar.closePresetEditors()
        // SHP-17: a pen down away from the handles closes the finger-tap edit and draws as usual.
        selection?.closeShapeEdit()
        let penAt = touch.timestamp * 1000
        if touch.type == .pencil {
            palm.notePen(at: penAt)
            if !penSeen {
                penSeen = true
                let state = ToolState(
                    penType: penType,
                    stabilizer: stabilizerLevel,
                    fingerDraws: fingerDraws,
                    penSeen: true,
                    fingerDrawsChosen: fingerDrawsChosen
                )
                state.savePenSeen()
                if !fingerDrawsChosen {
                    pendingFingerOff = true
                }
            }
        }
        let rolled = palm.rollBackIfNeeded(penAt: penAt)
        let stopped = scrollView.stopMotion()
        if rolled || stopped {
            markFrameDirty()
            sync(.settled, refreshPreviews: false)
        }
        scrollView.snapPageOrigins()
        guard let pageView = pageView(for: touch) else {
            applyPendingFingerOff()
            return
        }
        noteWorkingPage(pageView.index)
        if editorTool == .read {
            inkGesture = .read
            if strokeGesture.state == .began || strokeGesture.state == .changed { setPenDown(true) }
            readBegan(screen: touch.preciseLocation(in: wetView))
            return
        }
        if editorTool == .tape {
            let screen = touch.preciseLocation(in: wetView)
            let point = pagePoint(screen, on: pageView)
            if tapeErase {
                inkGesture = .tapeErase
                tapeEraseEdits = []
                if strokeGesture.state == .began || strokeGesture.state == .changed { setPenDown(true) }
                self.anchor = makeAnchor(pageView)
                tapeEraseSample(pageIndex: pageView.index, x: Double(point.x), y: Double(point.y))
                return
            }
            if beginTapeHold(pageIndex: pageView.index, x: Double(point.x), y: Double(point.y)) {
                inkGesture = .tapeHold
                if strokeGesture.state == .began || strokeGesture.state == .changed { setPenDown(true) }
                self.anchor = makeAnchor(pageView)
                return
            }
        }
        if editorTool == .eraser {
            let anchor = StrokeAnchor(
                pageIndex: pageView.index,
                pageFrame: pageView.frame,
                zoom: scrollView.zoomScale,
                contentOffset: scrollView.contentOffset,
                screenScale: scrollView.screenScale,
                pageWidth: pageView.page.width,
                pageHeight: pageView.page.height
            )
            self.anchor = anchor
            if strokeGesture.state == .began || strokeGesture.state == .changed {
                setPenDown(true)
            }
            let screen = touch.preciseLocation(in: wetView)
            let point = InkGeometry.pagePoint(screen: screen, anchor: anchor)
            eraser.begin(pageIndex: anchor.pageIndex, pagePoint: point, screenPoint: screen, anchor: anchor)
            return
        }
        let screen = touch.preciseLocation(in: wetView)
        let anchor = makeAnchor(pageView)
        let point = pagePoint(screen, on: pageView)
        if rulerController.beginDrag(pagePoint: point, zoom: scrollView.zoomScale) {
            inkGesture = .ruler
            self.anchor = anchor
            rulerController.setZoom(scrollView.zoomScale)
            if strokeGesture.state == .began || strokeGesture.state == .changed { setPenDown(true) }
            return
        }
        if editorTool == .laser {
            inkGesture = .laser
            self.anchor = anchor
            if strokeGesture.state == .began || strokeGesture.state == .changed { setPenDown(true) }
            let clamped = InkGeometry.pagePoint(screen: screen, anchor: anchor)
            laserController.begin(page: anchor.pageIndex, x: clamped.x, y: clamped.y)
            return
        }
        if shapeTool.wantsSpline(tool: editorTool) || shapeTool.wantsDrag(tool: editorTool) {
            inkGesture = .shape
            self.anchor = anchor
            if strokeGesture.state == .began || strokeGesture.state == .changed { setPenDown(true) }
            shapeTool.begin(anchor: anchor, point: point, tool: editorTool, color: inkColor, width: inkWidth, style: inkStyle)
            return
        }
        if let side = rulerController.edge(pagePoint: point, zoom: scrollView.zoomScale, tool: editorTool, highlight: shapeTool.highlight) {
            inkGesture = .edge
            edgeSide = side
            edgeStart = point
            self.anchor = anchor
            if strokeGesture.state == .began || strokeGesture.state == .changed { setPenDown(true) }
            previewLocked(from: point, to: point, anchor: anchor)
            return
        }
        if wetHold != nil {
            heldHold = wetHold
            wetHold = nil
            pipeline.handOffHeldInk()
        }
        self.anchor = anchor
        inkGesture = .draw
        if strokeGesture.state == .began || strokeGesture.state == .changed {
            setPenDown(true)
        }
        let sample = inkSample(touch, anchor: anchor, estimate: true)
        pipeline.begin(
            pageIndex: anchor.pageIndex,
            pageWidth: anchor.pageWidth,
            pageHeight: anchor.pageHeight,
            tool: drawingTool,
            color: inkColor,
            width: inkWidth,
            dashes: dashesFor(inkStyle, width: inkWidth),
            sample: sample,
            view: InkGeometry.inkView(anchor: anchor),
            clip: InkGeometry.pageClip(anchor: anchor),
            // Tape is one even width: no fountain pressure.
            penType: editorTool == .tape ? .ball : penType,
            stabilizer: stabilizerLevel,
            pointer: touch.type == .pencil ? "pen" : (touch.type == .indirectPointer ? "mouse" : "touch")
        )
        hud.drawing = true
        holdSnap.reset()
        holdSnap.zoom = scrollView.zoomScale
        holdSnap.enabled = holdShape && (editorTool == .pen || (editorTool == .highlighter && shapeTool.highlight == .free))
        holdSnap.note(screen: screen)
        let beganCoalesced = event.coalescedTouches(for: touch) ?? [touch]
        noteDelivery(touch, coalesced: beganCoalesced)
        hud.armCommit()
    }

    private func inkMoved(_ touch: UITouch, _ event: UIEvent) {
        if inkGesture == .read {
            readMoved(screen: touch.preciseLocation(in: wetView))
            return
        }
        if inkGesture == .tapeHold || inkGesture == .tapeErase, let anchor {
            let points = (event.coalescedTouches(for: touch) ?? [touch]).map { sample in
                InkGeometry.pagePoint(screen: sample.preciseLocation(in: wetView), anchor: anchor)
            }
            for point in points {
                if inkGesture == .tapeHold {
                    moveTapeHold(x: Double(point.x), y: Double(point.y))
                } else {
                    tapeEraseSample(pageIndex: anchor.pageIndex, x: Double(point.x), y: Double(point.y))
                }
            }
            return
        }
        if inkGesture == .laser, let anchor {
            if touch.type == .pencil {
                palm.notePen(at: touch.timestamp * 1000)
            }
            let samples = event.coalescedTouches(for: touch) ?? [touch]
            for sample in samples {
                let point = InkGeometry.pagePoint(screen: sample.preciseLocation(in: wetView), anchor: anchor)
                laserController.move(x: point.x, y: point.y)
            }
            return
        }
        if inkGesture == .ruler, let anchor {
            let screen = touch.preciseLocation(in: wetView)
            let point = InkGeometry.pagePoint(screen: screen, anchor: anchor)
            rulerController.moveDrag(pagePoint: point, zoom: anchor.zoom)
            return
        }
        if inkGesture == .shape, let anchor {
            let screen = touch.preciseLocation(in: wetView)
            let point = InkGeometry.pagePoint(screen: screen, anchor: anchor)
            shapeTool.move(to: point, constrain: event.modifierFlags.contains(.shift))
            return
        }
        if inkGesture == .edge, let anchor, let start = edgeStart {
            let screen = touch.preciseLocation(in: wetView)
            let point = InkGeometry.pagePoint(screen: screen, anchor: anchor)
            previewLocked(from: start, to: point, anchor: anchor)
            return
        }
        if eraser.isActive, let anchor {
            let screen = touch.preciseLocation(in: wetView)
            let points = (event.coalescedTouches(for: touch) ?? [touch]).map { sample in
                InkGeometry.pagePoint(screen: sample.preciseLocation(in: wetView), anchor: anchor)
            }
            eraser.move(pagePoints: points, screenPoint: screen)
            return
        }
        guard pipeline.isDrawing, let anchor else { return }
        if touch.type == .pencil {
            palm.notePen(at: touch.timestamp * 1000)
        }
        if scrollView.contentOffset != anchor.contentOffset || abs(scrollView.zoomScale - anchor.zoom) > 0.0001 {
            scrollView.performWithoutEvents {
                scrollView.setZoomScale(anchor.zoom, animated: false)
                scrollView.setContentOffset(anchor.contentOffset, animated: false)
            }
        }
        let screen = touch.preciseLocation(in: wetView)
        if holdSnap.snapped {
            if holdSnap.kind == .line || holdSnap.kind == .curve {
                let point = InkGeometry.pagePoint(screen: screen, anchor: anchor)
                holdSnap.follow(to: Pt(x: point.x, y: point.y))
            }
            return
        }
        let coalescedTouches = event.coalescedTouches(for: touch) ?? [touch]
        let coalesced = coalescedTouches.map { inkSample($0, anchor: anchor, estimate: true) }
        let predicted = (event.predictedTouches(for: touch) ?? []).map { inkSample($0, anchor: anchor, estimate: false) }
        noteDelivery(touch, coalesced: coalescedTouches)
        pipeline.move(coalesced: coalesced, predicted: predicted)
        holdSnap.zoom = anchor.zoom
        holdSnap.note(screen: screen)
        hud.armCommit()
    }

    private func inkEnded(_ touch: UITouch, _ event: UIEvent) {
        if inkGesture == .tapeHold || inkGesture == .tapeErase {
            let hold = inkGesture == .tapeHold
            inkGesture = .draw
            setPenDown(false)
            anchor = nil
            if hold { endTapeHold() } else { endTapeErase() }
            applyPendingFingerOff()
            publishDebug()
            return
        }
        if inkGesture == .read {
            inkGesture = .draw
            setPenDown(false)
            anchor = nil
            readEnded(screen: touch.preciseLocation(in: wetView))
            applyPendingFingerOff()
            publishDebug()
            return
        }
        if inkGesture == .laser {
            if let anchor {
                let samples = event.coalescedTouches(for: touch) ?? [touch]
                for sample in samples {
                    let point = InkGeometry.pagePoint(screen: sample.preciseLocation(in: wetView), anchor: anchor)
                    laserController.move(x: point.x, y: point.y)
                }
            }
            if touch.type == .pencil {
                palm.notePen(at: touch.timestamp * 1000)
            }
            inkGesture = .draw
            setPenDown(false)
            anchor = nil
            laserController.end()
            applyPendingFingerOff()
            publishDebug()
            return
        }
        if inkGesture == .ruler {
            rulerController.endDrag()
            inkGesture = .draw
            setPenDown(false)
            anchor = nil
            publishDebug()
            return
        }
        if inkGesture == .shape, let anchor {
            let screen = touch.preciseLocation(in: wetView)
            let point = InkGeometry.pagePoint(screen: screen, anchor: anchor)
            shapeTool.end(at: point, constrain: event.modifierFlags.contains(.shift))
            inkGesture = .draw
            setPenDown(false)
            self.anchor = nil
            publishDebug()
            return
        }
        if inkGesture == .edge, let anchor, let start = edgeStart, let side = edgeSide {
            let screen = touch.preciseLocation(in: wetView)
            let point = InkGeometry.pagePoint(screen: screen, anchor: anchor)
            if let ends = rulerController.lockedEnds(start: start, current: point, side: side, width: inkWidth) {
                let tool: DrawingTool = editorTool == .highlighter ? .highlighter : .pen
                let stroke = pathStroke(tool, [ends.0, ends.1], inkColor, inkWidth, dashes: dashesFor(inkStyle, width: inkWidth), kind: "line")
                pipeline.cancel()
                commit(stroke, pageIndex: anchor.pageIndex)
            }
            rulerController.clearLabel()
            inkGesture = .draw
            edgeSide = nil
            edgeStart = nil
            setPenDown(false)
            self.anchor = nil
            publishDebug()
            return
        }
        if eraser.isActive, let anchor {
            let screen = touch.preciseLocation(in: wetView)
            let point = InkGeometry.pagePoint(screen: screen, anchor: anchor)
            eraser.move(pagePoints: [point], screenPoint: screen)
            setPenDown(false)
            self.anchor = nil
            eraser.end()
            applyPendingFingerOff()
            publishDebug()
            return
        }
        guard penDown, let anchor else {
            setPenDown(false)
            applyPendingFingerOff()
            return
        }
        let coalesced = (event.coalescedTouches(for: touch) ?? []).map { inkSample($0, anchor: anchor, estimate: false) }
        let sample = inkSample(touch, anchor: anchor, estimate: false)
        if touch.type == .pencil {
            palm.notePen(at: touch.timestamp * 1000)
        }
        setPenDown(false)
        self.anchor = nil
        hud.drawing = false
        let started = CACurrentMediaTime()
        guard let finished = pipeline.end(coalesced: coalesced, sample: sample, squiggle: squiggleCheck(pageIndex: anchor.pageIndex)) else {
            applyPendingFingerOff()
            hud.refresh(force: true)
            return
        }
        finishInk(finished, pageIndex: anchor.pageIndex)
        applyPendingFingerOff()
        hud.notePenUp(milliseconds: (CACurrentMediaTime() - started) * 1000, tiles: counters.lastCommitTiles)
        hud.refresh(force: true)
        publishDebug()
    }

    private func inkCancelled() {
        if eraser.isActive {
            eraser.cancel()
        }
        if inkGesture == .laser {
            // TLS-01 rule 7: drop only the cancelled stroke; the rest of the session starts its grace now.
            laserController.cancelActive()
        }
        if inkGesture == .ruler { rulerController.endDrag() }
        if inkGesture == .read { readCancelled() }
        if inkGesture == .tapeHold { cancelTapeHold() }
        if inkGesture == .tapeErase { endTapeErase() }
        if inkGesture == .shape { shapeTool.cancel() }
        if inkGesture == .edge {
            rulerController.clearLabel()
            edgeSide = nil
            edgeStart = nil
        }
        holdSnap?.cancelPending()
        inkGesture = .draw
        setPenDown(false)
        anchor = nil
        wetHold = nil
        pipeline.cancel()
        applyPendingFingerOff()
    }

    private func applyPendingFingerOff() {
        guard pendingFingerOff else { return }
        pendingFingerOff = false
        setFingerDraws(false, save: false)
    }

    func commitStroke(_ stroke: Stroke, pageIndex: Int) {
        commit(stroke, pageIndex: pageIndex)
    }

    private func commit(_ stroke: Stroke, pageIndex: Int) {
        if debug.uiTest {
            if let first = stroke.points.first {
                lastStrokeX = first.x
                lastStrokeY = first.y
            }
            lastStrokePage = pageIndex
            lastStrokeXML = strokeXML(stroke)
            let stored = stroke.points.dropLast().map(\.z).filter { $0 > 0 }
            lastStrokeMinWidth = stored.min() ?? 0
        }
        var drew = false
        var needsTiles = false
        // Tape goes on the page's "Tape" layer (made on top the first time), web `namedLayer`.
        let layer = editorTool == .tape && document.pages.indices.contains(pageIndex)
            ? namedLayer(document.pages[pageIndex], Tape.layerName)
            : nil
        coordinator.commit(
            pageIndex: pageIndex,
            stroke: stroke,
            layer: layer,
            append: { [weak self] stroke, layer, fromRevision in
                guard let self, self.scrollView.pageViews.indices.contains(pageIndex) else {
                    return AppendStrokeResult(committed: false, tileCount: 0, missed: [])
                }
                let result = self.scrollView.pageViews[pageIndex].appendStroke(
                    stroke,
                    layerIndex: layer,
                    fromRevision: fromRevision,
                    counters: self.counters
                )
                needsTiles = result.needsTiles
                return result
            },
            renderNow: { [weak self] page, indexes in
                self?.renderTilesNow(pageIndex: page, indexes: indexes) ?? indexes
            },
            clearWet: { [weak self] in
                drew = true
                self?.pipeline.releaseOverlay(drawFinal: false)
            },
            holdWet: { [weak self] page, indexes in
                self?.pipeline.releaseOverlay(drawFinal: true)
                self?.wetHold = (page, Set(indexes))
                self?.armHoldTimeout()
            }
        )
        cachedStrokeCounts = nil
        let stale = tilesStale
        tilesStale = false
        if needsTiles {
            markFrameDirty()
            sync(.settled, refreshPreviews: false)
            holdOverlayUntilTiles(pageIndex)
        } else if stale || wetHold != nil || !drew {
            markFrameDirty()
            sync(.settled, refreshPreviews: false)
        } else {
            noteCommittedRevision(pageIndex)
        }
        schedulePreviewRefresh()
    }

    /// Tiles for a stroke that landed on an empty page. The overlay stays until those bitmaps arrive.
    private func holdOverlayUntilTiles(_ page: Int) {
        guard scrollView.pageViews.indices.contains(page), document.pages.indices.contains(page) else {
            pipeline.releaseOverlay(drawFinal: false)
            return
        }
        let revision = document.pages[page].revision
        let pending = scrollView.pageViews[page].tiles.records.values.compactMap { record -> TileIndex? in
            record.imageRevision == revision ? nil : record.index
        }
        if pending.isEmpty {
            pipeline.releaseOverlay(drawFinal: false)
            return
        }
        wetHold = (page, Set(pending))
        armHoldTimeout()
    }

    /// Viewport point. The scroll view's own coordinate system already has its origin at
    /// `contentOffset`, so a point read there must not have the offset added again.
    private func noteDelivery(_ touch: UITouch, coalesced: [UITouch]) {
        let now = CACurrentMediaTime()
        let newest = coalesced.last?.timestamp ?? touch.timestamp
        hud.beginDelivery(ageMs: (now - newest) * 1000, coalesced: coalesced.count, now: now)
    }

    private func inkSample(_ touch: UITouch, anchor: StrokeAnchor, estimate: Bool) -> InkSample {
        let screen = touch.preciseLocation(in: wetView)
        let point = InkGeometry.pagePoint(screen: screen, anchor: anchor)
        let index: Int? = estimate && PencilSampling.expectsForceUpdate(touch) ? touch.estimationUpdateIndex?.intValue : nil
        return InkSample(
            x: point.x,
            y: point.y,
            time: touch.timestamp * 1000,
            pressure: PencilSampling.pressure(of: touch),
            estimateIndex: index
        )
    }

    private func pageView(for touch: UITouch) -> PageView? {
        pageView(at: touch.preciseLocation(in: wetView))
    }

    func pageView(atScreen screen: CGPoint) -> PageView? {
        pageView(at: screen)
    }

    func pagePointOnPage(_ screen: CGPoint, _ pageView: PageView) -> CGPoint {
        pagePoint(screen, on: pageView)
    }

    func lockPage(_ down: Bool) {
        setPenDown(down)
    }

    func touchIsChrome(_ view: UIView) -> Bool {
        isChrome(view)
    }

    private func pageView(at screen: CGPoint) -> PageView? {
        let zoom = max(scrollView.zoomScale, 0.0001)
        let content = CGPoint(
            x: (screen.x + scrollView.contentOffset.x) / zoom,
            y: (screen.y + scrollView.contentOffset.y) / zoom
        )
        return scrollView.pageViews.first { $0.frame.contains(content) }
    }

    func makeAnchor(_ pageView: PageView) -> StrokeAnchor {
        StrokeAnchor(
            pageIndex: pageView.index,
            pageFrame: pageView.frame,
            zoom: scrollView.zoomScale,
            contentOffset: scrollView.contentOffset,
            screenScale: scrollView.screenScale,
            pageWidth: pageView.page.width,
            pageHeight: pageView.page.height
        )
    }

    /// Page point without clamping, so a stroke that starts just off a ruler edge still maps there.
    private func pagePoint(_ screen: CGPoint, on pageView: PageView) -> CGPoint {
        let zoom = max(scrollView.zoomScale, 0.0001)
        return CGPoint(
            x: (screen.x + scrollView.contentOffset.x) / zoom - pageView.frame.minX,
            y: (screen.y + scrollView.contentOffset.y) / zoom - pageView.frame.minY
        )
    }

    private func previewLocked(from: CGPoint, to: CGPoint, anchor: StrokeAnchor) {
        guard let side = edgeSide,
              let ends = rulerController.lockedEnds(start: from, current: to, side: side, width: inkWidth) else { return }
        let tool: DrawingTool = editorTool == .highlighter ? .highlighter : .pen
        let stroke = pathStroke(tool, [ends.0, ends.1], inkColor, inkWidth, dashes: dashesFor(inkStyle, width: inkWidth), kind: "line")
        pipeline.showPreview(
            stroke,
            pageWidth: anchor.pageWidth,
            pageHeight: anchor.pageHeight,
            view: InkGeometry.inkView(anchor: anchor),
            clip: InkGeometry.pageClip(anchor: anchor)
        )
    }

    private func toggleRuler() {
        let index = min(max(0, scrollView.pageNearestCenter), max(0, scrollView.pageViews.count - 1))
        guard scrollView.pageViews.indices.contains(index) else { return }
        let pageView = scrollView.pageViews[index]
        let mid = pagePoint(CGPoint(x: wetView.bounds.midX, y: wetView.bounds.midY), on: pageView)
        rulerController.toggle(
            pageView: pageView,
            pageIndex: pageView.index,
            pageWidth: pageView.page.width,
            pageHeight: pageView.page.height,
            midY: mid.y
        )
        rulerController.setZoom(scrollView.zoomScale)
        publishDebug()
    }

    private func loadInk() {
        let args = LaunchArgs.current
        if args.contains("-xwUITest"), !args.contains("-xwKeepPrefs") { return }
        let defaults = UserDefaults.standard
        penColor = storedColor(defaults.string(forKey: prefPenColor) ?? "", fallback: penColor)
        highlighterColor = storedColor(defaults.string(forKey: prefHighlighterColor) ?? "", fallback: highlighterColor)
        penWidth = storedWidth(defaults.string(forKey: prefPenWidth) ?? "", fallback: penWidth)
        highlighterWidth = storedWidth(defaults.string(forKey: prefHighlighterWidth) ?? "", fallback: highlighterWidth)
        penStyle = storedLineStyle(defaults.string(forKey: prefPenLineStyle) ?? "")
        highlighterStyle = storedLineStyle(defaults.string(forKey: prefHighlighterLineStyle) ?? "")
    }

    func saveInk() {
        let prefs = UserDefaultsPrefs()
        writePref(prefs, prefPenColor, colorToHex(penColor))
        writePref(prefs, prefHighlighterColor, colorToHex(highlighterColor))
        writePref(prefs, prefPenWidth, String(penWidth))
        writePref(prefs, prefHighlighterWidth, String(highlighterWidth))
        writePref(prefs, prefPenLineStyle, penStyle.rawValue)
        writePref(prefs, prefHighlighterLineStyle, highlighterStyle.rawValue)
    }

    func storedHoldShape(arguments: [String] = LaunchArgs.current) -> Bool {
        if arguments.contains("-xwUITest"), !arguments.contains("-xwKeepPrefs") { return true }
        return UserDefaults.standard.string(forKey: "xournal-hold-shape") != "0"
    }

    func strokeFacts() -> [[String: Any]] {
        guard let page = document.pages.first else { return [] }
        var rows: [[String: Any]] = []
        for layer in page.layers {
            for element in layer.elements {
                guard rows.count < 50 else { return rows }
                guard let stroke = element.stroke, let first = stroke.points.first, let last = stroke.points.last else { continue }
                var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
                var sumY = 0.0
                for pt in stroke.points {
                    minX = min(minX, pt.x)
                    maxX = max(maxX, pt.x)
                    minY = min(minY, pt.y)
                    maxY = max(maxY, pt.y)
                    sumY += pt.y
                }
                let meanY = sumY / Double(max(stroke.points.count, 1))
                let interior = stroke.points.count > 4 ? Array(stroke.points.dropFirst(2).dropLast(2)) : stroke.points
                let ySpread = interior.map { abs($0.y - meanY) }.max() ?? 0
                rows.append([
                    "tool": stroke.tool,
                    "color": colorToHex(stroke.color),
                    "fill": stroke.fill,
                    "points": stroke.points.count,
                    "width": formatStrokeWidth(stroke),
                    "style": formatLineStyle(stroke.dashes) ?? "solid",
                    "dashes": stroke.dashes.filter(\.isFinite), // JSONSerialization throws on inf/nan
                    "x0": first.x,
                    "y0": first.y,
                    "x1": last.x,
                    "y1": last.y,
                    "minX": minX,
                    "minY": minY,
                    "maxX": maxX,
                    "maxY": maxY,
                    "ySpread": ySpread,
                ])
            }
        }
        return rows
    }

    private func setPenDown(_ down: Bool) {
        guard penDown != down else { return }
        penDown = down
        scrollView.panGestureRecognizer.isEnabled = !down
        scrollView.pinchGestureRecognizer?.isEnabled = !down
    }

    /// Tiles the stroke crosses. Four or fewer are painted here; the rest wait for the raster queue.
    private func refreshTiles(page: Int, stroke: Stroke, fromRevision: Int) {
        guard scrollView.pageViews.indices.contains(page) else { return }
        let pageView = scrollView.pageViews[page]
        let revision = pageView.page.revision
        let crossed = pageView.tiles.records.values.filter { record in
            record.scale > 0 && StrokeCull.intersects(stroke, region: record.region, scale: record.scale)
        }.map(\.index)
        let crossedSet = Set(crossed)
        pageView.tiles.stampRevision(revision, from: fromRevision, except: crossedSet)
        if crossed.count <= 4 {
            _ = renderTilesNow(pageIndex: page, indexes: crossed)
        }
    }

    /// Undo, then a short stroke, in this turn. The long stroke's tiles are still the old bitmaps.
    @objc func runGhostCheck() {
        guard !penDown else { return }
        performUndo()
        guard let pageView = scrollView.pageViews.first else { return }
        let anchor = StrokeAnchor(
            pageIndex: pageView.index,
            pageFrame: pageView.frame,
            zoom: scrollView.zoomScale,
            contentOffset: scrollView.contentOffset,
            screenScale: scrollView.screenScale,
            pageWidth: pageView.page.width,
            pageHeight: pageView.page.height
        )
        let clock = ProcessInfo.processInfo.systemUptime * 1000
        let first = InkSample(x: 80, y: 140, time: clock)
        let next = InkSample(x: 220, y: 170, time: clock + 16)
        setPenDown(true)
        pipeline.begin(
            pageIndex: anchor.pageIndex,
            pageWidth: anchor.pageWidth,
            pageHeight: anchor.pageHeight,
            tool: .pen,
            color: inkColor,
            width: inkWidth,
            sample: first,
            view: InkGeometry.inkView(anchor: anchor),
            clip: InkGeometry.pageClip(anchor: anchor)
        )
        pipeline.move(coalesced: [next], predicted: [])
        setPenDown(false)
        guard let finished = pipeline.end(sample: next, squiggle: squiggleCheck(pageIndex: anchor.pageIndex)) else { return }
        publishHashes = true
        finishInk(finished, pageIndex: anchor.pageIndex)
        publishDebug()
    }

    func invalidatePageTiles(_ page: Int) {
        guard scrollView.pageViews.indices.contains(page) else { return }
        for record in scrollView.pageViews[page].tiles.records.values {
            record.imageRevision = nil
        }
    }

    func renderTilesNow(pageIndex: Int, indexes: [TileIndex], snapshot: PageSnapshot? = nil) -> [TileIndex] {
        guard scrollView.pageViews.indices.contains(pageIndex) else { return indexes }
        let pageView = scrollView.pageViews[pageIndex]
        let shot = snapshot ?? PageSnapshot(page: pageView.page, revealedTape: tapeRevealed)
        var cover = CGRect.null
        for index in indexes {
            guard let region = pageView.tiles.records[index]?.region else { continue }
            cover = cover.isNull ? region : cover.union(region)
        }
        var pending: [TileIndex] = []
        for index in indexes {
            guard let record = pageView.tiles.records[index] else {
                pending.append(index)
                continue
            }
            guard let image = rasterizer.renderTileImage(
                snapshot: shot,
                page: pageIndex,
                region: record.region,
                cover: cover.isNull ? record.region : cover,
                scale: record.scale,
                pixelWidth: tilePixels(record.region.width, scale: record.scale),
                pixelHeight: tilePixels(record.region.height, scale: record.scale),
                counters: counters
            ) else {
                pending.append(index)
                continue
            }
            pageView.tiles.setImage(
                image,
                scale: record.scale,
                at: index,
                backdrop: rasterizer.backdrops.epoch,
                revision: shot.revision,
                transaction: false
            )
        }
        return pending
    }

    private func finishInk(_ finished: InkFinish, pageIndex: Int) {
        switch finished {
        case .stroke(let stroke):
            commit(snappedFill(stroke), pageIndex: pageIndex)
        case .squiggle(let stroke, let indexes):
            applySquiggle(stroke, indexes: indexes, pageIndex: pageIndex)
        }
    }

    /// PEN-06: a pen stroke that hold-to-snap turned into a closed shape takes the shape fill, as on the web.
    /// SHP-16: every snapped shape saves its `kshape` hint, so it stays editable (pen and highlighter).
    private func snappedFill(_ stroke: Stroke) -> Stroke {
        guard holdSnap.snapped, let kind = holdSnap.kind else { return stroke }
        let hinted = withKShape(stroke, kshapeFor(kind.rawValue))
        guard stroke.tool == DrawingTool.pen.rawValue else { return hinted }
        let fill = shapeFill(kind.rawValue, Double(shapeTool.fill))
        guard fill != hinted.fill else { return hinted }
        return withFill(hinted, fill)
    }

    private func applySquiggle(_ stroke: Stroke, indexes: [Int], pageIndex: Int) {
        guard document.pages.indices.contains(pageIndex) else {
            pipeline.releaseOverlay(drawFinal: false)
            return
        }
        let page = document.pages[pageIndex]
        let (_, layerIndex) = editingLayer(page)
        let from = page.revision
        do {
            let edits = try deleteSelection(
                document,
                Selection(pageIndex: pageIndex, layerIndex: layerIndex, indexes: indexes)
            )
            var removed: [Stroke] = []
            for edit in edits {
                for piece in edit.removed {
                    if let stroke = piece.model.stroke { removed.append(stroke) }
                }
            }
            repaintAffected(page: pageIndex, strokes: removed, fromRevision: from)
            pipeline.releaseOverlay(drawFinal: false)
            coordinator.push(edits)
        } catch {
            commit(stroke, pageIndex: pageIndex)
        }
    }

    private func squiggleCheck(pageIndex: Int) -> SquiggleCheck? {
        guard squiggleEnabled, document.pages.indices.contains(pageIndex) else { return nil }
        let (layer, _) = editingLayer(document.pages[pageIndex])
        return SquiggleCheck(enabled: true, elements: layer.elements, measure: measureTextBox)
    }

    /// Tiles the changed strokes cross are painted here. Every other tile is stamped to the
    /// new revision so a later sync does not repaint the page.
    func repaintAffected(page: Int, strokes: [Stroke], fromRevision: Int) {
        guard scrollView.pageViews.indices.contains(page), !strokes.isEmpty else { return }
        let pageView = scrollView.pageViews[page]
        let revision = pageView.page.revision
        var indexes: [TileIndex] = []
        for record in pageView.tiles.records.values where record.scale > 0 {
            if strokes.contains(where: { StrokeCull.intersects($0, region: record.region, scale: record.scale) }) {
                indexes.append(record.index)
            }
        }
        pageView.tiles.stampRevision(revision, from: fromRevision, except: Set(indexes))
        if !indexes.isEmpty {
            _ = renderTilesNow(pageIndex: page, indexes: indexes)
        }
    }

    func setEditorTool(_ tool: CanvasTool) {
        guard !penDown else { return }
        // Leaving Shapes keeps an in-progress spline rather than discarding it (#36).
        if tool != editorTool { finishSpline(keep: true) }
        if tool != editorTool {
            previousEditorTool = editorTool
        }
        editorTool = tool
        switch tool {
        case .pen:
            drawingTool = .pen
        case .highlighter:
            drawingTool = .highlighter
        case .latex:
            if previousEditorTool == .text {
                formulaColor = textTool?.color ?? penColor
            } else if previousEditorTool == .highlighter {
                formulaColor = highlighterColor
            } else {
                formulaColor = penColor
            }
        case .tape:
            drawingTool = .pen
        case .eraser, .select, .text, .shape, .laser, .read:
            break
        }
        if tool != .text { textTool?.commit() }
        textTool?.setEnabled(tool == .text)
        latex?.setEnabled(tool == .latex)
        hover.cursorSuppressed = tool == .eraser
        if tool != .eraser {
            eraser?.hideRing()
        }
        let color = tool == .highlighter ? highlighterColor : penColor
        let width = tool == .highlighter ? highlighterWidth : penWidth
        let style = tool == .highlighter ? highlighterStyle : penStyle
        toolbar.setInk(color: color, width: width, style: style)
        toolbar.reflect(tool: tool, mode: eraser?.mode ?? .stroke)
        selection?.setEnabled(tool == .select)
        if (tool == .read) != !readChip.isHidden {
            readModeChanged()
        }
        publishDebug()
    }

    private func switchEraserFromPencil() {
        if editorTool == .eraser {
            let back = previousEditorTool == .eraser ? CanvasTool.pen : previousEditorTool
            setEditorTool(back)
        } else {
            setEditorTool(.eraser)
        }
    }

    private func switchToPreviousTool() {
        setEditorTool(previousEditorTool)
    }

    private func applySizeSlot(_ index: Int) {
        guard !penDown else { return }
        if editorTool == .eraser {
            let widths = [2.83, 8.5, 12.0]
            guard widths.indices.contains(index) else { return }
            eraser.width = widths[index]
            return
        }
        guard editorTool == .pen || editorTool == .highlighter || editorTool == .shape else { return }
        let widths = toolbar.presetSizes(for: editorTool == .highlighter ? .highlighter : .pen)
        guard widths.indices.contains(index) else { return }
        inkWidth = widths[index]
        saveInk()
        toolbar.setInk(color: inkColor, width: inkWidth, style: inkStyle)
        publishDebug()
    }

    @objc func keyZoomIn() {
        guard !EditorKeyCommands.typing(view) else { return }
        zoom(by: 1.2)
    }

    @objc func keyZoomOut() {
        guard !EditorKeyCommands.typing(view) else { return }
        zoom(by: 1 / 1.2)
    }

    @objc func keyFit() {
        guard !EditorKeyCommands.typing(view) else { return }
        fitFromToolbar()
    }

    @objc func keyReturn() {
        guard !EditorKeyCommands.typing(view) else { return }
        shapeTool.finishSpline(keep: true)
    }

    @objc func keyEscape() {
        if latex?.isOpen == true {
            latex.dismiss()
            becomeFirstResponder()
            return
        }
        if textTool?.isEditing == true {
            textTool.commit()
            becomeFirstResponder()
            return
        }
        if findState.open, findBar.field.isFirstResponder || !EditorKeyCommands.typing(view) {
            // Esc closes find from its field or from the canvas (web FindBar).
            closeFind()
            return
        }
        if EditorKeyCommands.typing(view) {
            view.endEditing(true)
            becomeFirstResponder()
            return
        }
        if readMode {
            if toolbar.dismissOverlays() {
                publishDebug()
            } else {
                readEscape()
            }
            return
        }
        if shapeTool?.hasActiveSpline == true {
            finishSpline(keep: false)
            return
        }
        if toolbar.dismissOverlays() {
            publishDebug()
            return
        }
        if !layerPanel.isHidden {
            layerPanel.isHidden = true
            publishDebug()
            return
        }
        if !pageSidebar.isHidden {
            pageSidebar.isHidden = true
            publishDebug()
            return
        }
        if selection?.selection != nil {
            selection.clear()
        }
    }

    @objc func keyCloseTab() {
        guard !penDown, !EditorKeyCommands.typing(view) else { return }
        guard let id = AppModel.shared.activeTabId else { return }
        AppModel.shared.closeTab(id)
    }

    @objc func keyNewTab() {
        guard !penDown, !EditorKeyCommands.typing(view) else { return }
        AppModel.shared.newBlank()
    }

    @objc func keyNewNotebook() {
        guard !penDown, !EditorKeyCommands.typing(view) else { return }
        AppModel.shared.newBlank()
    }

    @objc func keyNewWhiteboard() {
        guard !penDown, !EditorKeyCommands.typing(view) else { return }
        AppModel.shared.newWhiteboard()
    }

    @objc func keySave() {
        guard !penDown, !EditorKeyCommands.typing(view) else { return }
        if let session {
            session.save()
        }
        MainActor.assumeIsolated {
            if CloudSession.shared.linked {
                CloudSession.shared.saveToCloud()
            }
        }
    }

    /// Ends a tap-built spline: `keep` commits it (two points or more), otherwise it is discarded.
    func finishSpline(keep: Bool) {
        guard shapeTool?.hasActiveSpline == true else { return }
        shapeTool.finishSpline(keep: keep)
        publishDebug()
    }

    @objc func splineDoubleTapped() {
        // The first tap of the pair already placed the last point through the ink path.
        finishSpline(keep: true)
    }

    func setSplineBarVisible(_ visible: Bool) {
        splineDoubleTap.isEnabled = visible
        guard splineBar.isHidden == visible else { return }
        splineBar.isHidden = !visible
        if visible { view.bringSubviewToFront(splineBar) }
        view.setNeedsLayout()
        publishDebug()
    }

    @objc func keyPen() { keyTool(.pen) }
    @objc func keyShortcuts() {
        guard !EditorKeyCommands.typing(view) else { return }
        ShortcutsSheet.present(from: self)
    }
    @objc func keyHighlighter() { keyTool(.highlighter) }
    @objc func keyEraser() { keyTool(.eraser) }
    @objc func keySelect() { keyTool(.select) }
    @objc func keyText() { keyTool(.text) }
    @objc func keyShapes() { keyTool(.shape) }
    @objc func keyLaser() { keyTool(.laser) }
    func runTouchCommand(_ command: TouchCommand) {
        switch command {
        case .undo:
            // GES-11: feedback confirms a step was taken back (nothing plays on an empty history).
            if coordinator?.canUndo == true { Haptics.fire(.undo, in: view) }
            performUndo()
        case .redo:
            if coordinator?.canRedo == true { Haptics.fire(.redo, in: view) }
            performRedo()
        case .copy:
            selection?.copy()
        case .paste:
            pasteFromClipboard()
        }
    }

    /// In-app elements win until another app copies. An empty board with element XML
    /// pastes that, otherwise a system image or plain text. Paste lands in the select tool.
    func pasteFromClipboard() {
        setEditorTool(.select)
        let service = ClipboardService.shared
        if !service.elements.isEmpty && !service.pasteboardChanged {
            selection?.paste()
        } else if service.elements.isEmpty, let parsed = service.pasteboardElements(), !parsed.isEmpty {
            selection?.paste(elements: parsed)
        } else if let image = service.externalImage() {
            images?.placeImage(image)
        } else if let text = service.externalText() {
            placeExternalText(text)
        } else {
            selection?.paste()
        }
    }

    private func placeExternalText(_ text: String) {
        let page = min(max(0, scrollView.pageNearestCenter), max(0, document.pages.count - 1))
        guard document.pages.indices.contains(page) else { return }
        let pageModel = document.pages[page]
        let layer = editingLayer(pageModel).index
        let x: Double
        let y: Double
        if scrollView.pageViews.indices.contains(page) {
            let pageView = scrollView.pageViews[page]
            let visible = scrollView.visibleContentRect().intersection(pageView.frame)
            if !visible.isNull, visible.width > 40, visible.height > 40 {
                x = min(max(24, Double(visible.minX - pageView.frame.minX) + 40), max(24, pageModel.width - 120))
                y = min(max(36, Double(visible.minY - pageView.frame.minY) + 48), max(36, pageModel.height - 48))
            } else {
                x = 72
                y = 96
            }
        } else {
            x = 72
            y = 96
        }
        guard let element = placedText(
            x: x,
            y: y,
            text: text,
            font: textTool?.font ?? TextFonts.default,
            size: textTool?.size ?? TextFonts.defaultSize,
            color: textTool?.color ?? black
        ) else { return }
        do {
            let edit = try insertElements(document, pageIndex: page, elements: [element], preferredLayer: layer)
            coordinator.push([edit])
            cachedStrokeCounts = nil
            invalidatePageTiles(page)
            if scrollView.pageViews.indices.contains(page) {
                let indexes = Array(scrollView.pageViews[page].tiles.records.keys)
                _ = renderTilesNow(pageIndex: page, indexes: indexes)
            }
            selection?.show(Selection(pageIndex: page, layerIndex: edit.layerIndex, indexes: [edit.index]))
            markFrameDirty()
            sync(.settled)
            publishDebug()
        } catch {}
    }

    func performTouch(_ samples: [MultiTouchCommandRecognizer.Sample]) {
        for sample in samples {
            if let command = touchCommands.accept(sample) {
                runTouchCommand(command)
            }
        }
    }

    func holdZoomForThreeFingers(_ down: Bool) {
        if down {
            guard !penDown else {
                threeHold = nil
                return
            }
            threeHold = (scrollView.zoomScale, scrollView.contentOffset)
            scrollView.pinchGestureRecognizer?.isEnabled = false
            scrollView.panGestureRecognizer.isEnabled = false
        } else {
            guard let hold = threeHold else { return }
            threeHold = nil
            guard !penDown else { return }
            scrollView.pinchGestureRecognizer?.isEnabled = true
            scrollView.panGestureRecognizer.isEnabled = true
            scrollView.performWithoutEvents {
                scrollView.setZoomScale(hold.zoom, animated: false)
                scrollView.setContentOffset(hold.offset, animated: false)
            }
        }
    }

    @objc func keyCopy() {
        guard !EditorKeyCommands.typing(view) else { return }
        if readMode {
            copyReadSelection()
            return
        }
        selection?.copy()
    }

    @objc func keyCut() {
        guard !EditorKeyCommands.typing(view) else { return }
        selection?.cut()
    }

    @objc func keyPaste() {
        guard !EditorKeyCommands.typing(view) else { return }
        runTouchCommand(.paste)
    }

    @objc func keyDeleteSelection() {
        guard !EditorKeyCommands.typing(view), editorTool == .select else { return }
        selection?.delete()
    }

    @objc func keyUndo() {
        guard !EditorKeyCommands.typing(view) else { return }
        performUndo()
    }
    @objc func keyRedo() {
        guard !EditorKeyCommands.typing(view) else { return }
        performRedo()
    }

    @objc func keySelectTab(_ command: UIKeyCommand) {
        guard !penDown, !EditorKeyCommands.typing(view) else { return }
        guard let input = command.input, let number = TabStoreState.shortcutNumber(forKey: input) else { return }
        AppModel.shared.activateTab(number: number)
    }

    @objc func keyNextTab() {
        guard !penDown, !EditorKeyCommands.typing(view) else { return }
        AppModel.shared.cycleTab(delta: 1)
    }

    @objc func keyPreviousTab() {
        guard !penDown, !EditorKeyCommands.typing(view) else { return }
        AppModel.shared.cycleTab(delta: -1)
    }

    private func keyTool(_ tool: CanvasTool) {
        guard !EditorKeyCommands.typing(view) else { return }
        setEditorTool(tool)
    }

    private func eraserHover(_ point: CGPoint?) {
        guard editorTool == .eraser, !eraser.isActive else { return }
        guard let point, pageContains(point) else {
            eraser.hideRing()
            return
        }
        eraser.hover(at: point, zoom: scrollView.zoomScale)
    }

    private func pageContains(_ screen: CGPoint) -> Bool {
        let zoom = max(scrollView.zoomScale, 0.0001)
        let content = CGPoint(
            x: (screen.x + scrollView.contentOffset.x) / zoom,
            y: (screen.y + scrollView.contentOffset.y) / zoom
        )
        return scrollView.pageViews.contains { $0.frame.contains(content) }
    }

    func storedSquiggle(arguments: [String] = LaunchArgs.current) -> Bool {
        let keep = arguments.contains("-xwKeepPrefs")
        let uiTest = arguments.contains("-xwUITest")
        var on = true
        if !uiTest || keep, UserDefaults.standard.string(forKey: PrefKeys.squiggle) == "0" {
            on = false
        }
        if arguments.contains("-xwNoSquiggle") { on = false }
        return on
    }

    #if DEBUG
    func inkProbeBits() -> [Int] {
        inkProbes.map { probe in inkNear(x: probe.x, y: probe.y) ? 1 : 0 }
    }

    /// True when a tile pixel within 4 pt of the page point is ink rather than paper.
    func inkNear(x: Double, y: Double, page: Int = 0) -> Bool {
        guard scrollView.pageViews.indices.contains(page) else { return false }
        let pageView = scrollView.pageViews[page]
        for record in pageView.tiles.records.values {
            let region = record.region
            guard x >= region.minX - 4, x <= region.maxX + 4, y >= region.minY - 4, y <= region.maxY + 4 else { continue }
            guard let image = record.image else { continue }
            if pixelDark(image, region: region, x: x, y: y) { return true }
        }
        return false
    }

    private func pixelDark(_ image: CGImage, region: CGRect, x: Double, y: Double) -> Bool {
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return false }
        let width = image.width
        let height = image.height
        let row = image.bytesPerRow
        let scaleX = Double(width) / max(region.width, 0.001)
        let scaleY = Double(height) / max(region.height, 0.001)
        let cx = Int(((x - region.minX) * scaleX).rounded())
        let cy = Int(((y - region.minY) * scaleY).rounded())
        let length = CFDataGetLength(data)
        for dy in -6...6 {
            for dx in -6...6 {
                let px = cx + dx
                let py = cy + dy
                guard px >= 0, py >= 0, px < width, py < height else { continue }
                let index = py * row + px * 4
                guard index + 2 < length else { continue }
                if bytes[index] < 180 || bytes[index + 1] < 180 || bytes[index + 2] < 180 { return true }
            }
        }
        return false
    }
    #endif

    func tileHashes() -> [String: String] {
        var hashes: [String: String] = [:]
        for pageView in scrollView.pageViews {
            for record in pageView.tiles.records.values {
                guard let image = record.image else { continue }
                let key = "\(pageView.index):\(record.index.column):\(record.index.row)"
                hashes[key] = PixelHash.hex(image)
            }
        }
        return hashes
    }
}

/// Lets a helper recogniser (spline double-tap) run alongside the ink and scroll recognisers.
final class SimultaneousGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    static let shared = SimultaneousGestureDelegate()

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // Never on toolbar chrome or the spline pill itself.
        var current: UIView? = touch.view
        while let item = current {
            if item is UIControl || item is EditorToolbar || item is SplineFinishBar { return false }
            current = item.superview
        }
        return true
    }
}

extension CanvasViewController {
    /// Keeps the toolbar's cloud chip in step with the active tab's cloud state.
    func observeCloudStatus() {
        MainActor.assumeIsolated {
            withObservationTracking {
                let cloud = CloudSession.shared
                toolbar.setCloud(label: cloud.label, title: cloud.title, tappable: cloud.tappable)
            } onChange: { [weak self] in
                DispatchQueue.main.async { self?.observeCloudStatus() }
            }
        }
    }
}

// MARK: - Shape edit (SHP-12..17)

extension CanvasViewController {
    /// SHP-17: a one-finger tap (under 300 ms and 10 pt) on an editable shape while Pen,
    /// Highlighter or Shapes is the tool (Finger draws off) opens its Points-mode handles.
    func installShapeTap() {
        shapeTap.addTarget(self, action: #selector(shapeTapped(_:)))
        shapeTap.cancelsTouchesInView = false
        shapeTap.delaysTouchesBegan = false
        shapeTap.delaysTouchesEnded = false
        shapeTap.delegate = self
        shapeTap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        scrollView.addGestureRecognizer(shapeTap)
    }

    @objc private func shapeTapped(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, !penDown, !fingerDraws, selection != nil else { return }
        guard editorTool == .pen || editorTool == .highlighter || editorTool == .shape else { return }
        guard ProcessInfo.processInfo.systemUptime - shapeTapBeganAt < 0.3 else { return }
        let screen = gesture.location(in: wetView)
        guard let pageView = pageView(atScreen: screen) else {
            selection.closeShapeEdit()
            return
        }
        let point = pagePointOnPage(screen, pageView)
        selection.openShapeEdit(page: pageView.index, x: Double(point.x), y: Double(point.y))
        publishDebug()
    }

    /// UI tests: each page-1 stroke's `kshape` hint ("" when none), in layer order.
    func shapeHints() -> [String] {
        guard let page = document.pages.first else { return [] }
        return page.layers.flatMap(\.elements).compactMap { element -> String? in
            guard case .stroke(let stroke) = element else { return nil }
            return stroke.kshape ?? ""
        }
    }
}
