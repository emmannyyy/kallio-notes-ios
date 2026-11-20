import UIKit
import XoppCore
import XoppRender

extension CanvasViewController {
    func setupInk() {
        pipeline = InkInputPipeline(surface: wetView, counters: counters)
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
            guard self?.penDown != true else { return }
            self?.drawingTool = tool
        }
        toolbar.onWidth = { [weak self] width in
            guard self?.penDown != true else { return }
            self?.inkWidth = width
        }
        toolbar.onColor = { [weak self] color in
            guard self?.penDown != true else { return }
            self?.inkColor = color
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
        toolbar.onLatency = { [weak self] on in
            guard let self else { return }
            self.showLatency = on
            self.hud.setShown(on)
            self.toolbar.setOptions(
                penType: self.penType,
                stabilizer: self.stabilizerLevel,
                fingerDraws: self.fingerDraws,
                showLatency: on
            )
        }
        let tools = ToolState.load()
        setPenType(tools.penType, save: false)
        setStabilizer(tools.stabilizer, save: false)
        penSeen = tools.penSeen
        fingerDrawsChosen = tools.fingerDrawsChosen
        setFingerDraws(tools.fingerDraws, save: false)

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
            guard let self, self.fingerDraws, other === self.strokeGesture else { return false }
            return gesture === self.scrollView.panGestureRecognizer || gesture === self.scrollView.pinchGestureRecognizer
        }
        view.addGestureRecognizer(strokeGesture)

        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-xwReplay"), args.index(after: index) < args.endIndex {
            let name = args[args.index(after: index)]
            if !name.hasPrefix("-") {
                let file = StrokeReplay.load(named: name)
                replayStrokes = file?.strokes ?? []
                replayPan = file?.panPoints
                if let age = file?.panAgeMs { replayPanAgeMs = age }
                if replayStrokes.isEmpty {
                    replayError = "missing \(name)"
                }
                runReplayButton.isHidden = !debug.uiTest
            }
        }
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

    @objc func runReplay() {
        guard !penDown, !replayStrokes.isEmpty else { return }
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
            let samples = stroke.samples.map { sample in
                placedSample(sample, anchor: anchor, clock: clock)
            }
            let predicted = stroke.predicted.map { group in
                group.map { placedSample($0, anchor: anchor, clock: clock) }
            }
            guard let first = samples.first else { continue }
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
            guard let finished = pipeline.end(sample: samples.last ?? first) else {
                setPenDown(false)
                continue
            }
            setPenDown(false)
            commit(finished, pageIndex: anchor.pageIndex)
        }
        publishHashes = true
        replayDone = true
        publishDebug()
    }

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
        let before = document.pages.map(\.revision)
        let strokes = coordinator.peekUndoStrokes()
        let pages = coordinator.undo()
        cachedStrokeCounts = nil
        if strokes.isEmpty {
            for page in pages { invalidatePageTiles(page) }
        } else {
            for item in strokes {
                let from = item.page < before.count ? before[item.page] : 0
                refreshTiles(page: item.page, stroke: item.stroke, fromRevision: from)
            }
        }
        markFrameDirty()
        sync(.settled)
        publishDebug()
    }

    func performRedo() {
        guard !penDown else { return }
        let before = document.pages.map(\.revision)
        let strokes = coordinator.peekRedoStrokes()
        _ = coordinator.redo()
        cachedStrokeCounts = nil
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
        markFrameDirty()
        sync(.settled)
        publishDebug()
    }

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

    private func inkAccepts(_ touch: UITouch, _ event: UIEvent) -> Bool {
        let pencil = touch.type == .pencil
        if !pencil && !fingerDraws { return false }
        if !pencil && palm.shouldReject(touch) { return false }
        let point = touch.location(in: view)
        guard let hit = view.hitTest(point, with: event) else { return true }
        return !isChrome(hit)
    }

    private func isChrome(_ view: UIView) -> Bool {
        var current: UIView? = view
        while let item = current {
            if item is UIControl || item is MiniToolbar { return true }
            if item === self.view { break }
            current = item.superview
        }
        return false
    }

    private func inkBegan(_ touch: UITouch, _ event: UIEvent) {
        guard !penDown else { return }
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
        if wetHold != nil {
            heldHold = wetHold
            wetHold = nil
            pipeline.handOffHeldInk()
        }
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
        let sample = inkSample(touch, anchor: anchor, estimate: true)
        pipeline.begin(
            pageIndex: anchor.pageIndex,
            pageWidth: anchor.pageWidth,
            pageHeight: anchor.pageHeight,
            tool: drawingTool,
            color: inkColor,
            width: inkWidth,
            sample: sample,
            view: InkGeometry.inkView(anchor: anchor),
            clip: InkGeometry.pageClip(anchor: anchor),
            penType: penType,
            stabilizer: stabilizerLevel,
            pointer: touch.type == .pencil ? "pen" : "touch"
        )
        hud.drawing = true
        let beganCoalesced = event.coalescedTouches(for: touch) ?? [touch]
        noteDelivery(touch, coalesced: beganCoalesced)
        hud.armCommit()
    }

    private func inkMoved(_ touch: UITouch, _ event: UIEvent) {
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
        let coalescedTouches = event.coalescedTouches(for: touch) ?? [touch]
        let coalesced = coalescedTouches.map { inkSample($0, anchor: anchor, estimate: true) }
        let predicted = (event.predictedTouches(for: touch) ?? []).map { inkSample($0, anchor: anchor, estimate: false) }
        noteDelivery(touch, coalesced: coalescedTouches)
        pipeline.move(coalesced: coalesced, predicted: predicted)
        hud.armCommit()
    }

    private func inkEnded(_ touch: UITouch, _ event: UIEvent) {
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
        guard let stroke = pipeline.end(coalesced: coalesced, sample: sample) else {
            applyPendingFingerOff()
            hud.refresh(force: true)
            return
        }
        commit(stroke, pageIndex: anchor.pageIndex)
        applyPendingFingerOff()
        hud.notePenUp(milliseconds: (CACurrentMediaTime() - started) * 1000, tiles: counters.lastCommitTiles)
        hud.refresh(force: true)
        publishDebug()
    }

    private func inkCancelled() {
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
        coordinator.commit(
            pageIndex: pageIndex,
            stroke: stroke,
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
        let screen = touch.preciseLocation(in: wetView)
        let zoom = max(scrollView.zoomScale, 0.0001)
        let content = CGPoint(
            x: (screen.x + scrollView.contentOffset.x) / zoom,
            y: (screen.y + scrollView.contentOffset.y) / zoom
        )
        return scrollView.pageViews.first { $0.frame.contains(content) }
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
        guard let stroke = pipeline.end(sample: next) else { return }
        publishHashes = true
        commit(stroke, pageIndex: anchor.pageIndex)
        publishDebug()
    }

    func invalidatePageTiles(_ page: Int) {
        guard scrollView.pageViews.indices.contains(page) else { return }
        for record in scrollView.pageViews[page].tiles.records.values {
            record.imageRevision = nil
        }
    }

    private func renderTilesNow(pageIndex: Int, indexes: [TileIndex]) -> [TileIndex] {
        guard scrollView.pageViews.indices.contains(pageIndex) else { return indexes }
        let pageView = scrollView.pageViews[pageIndex]
        let snapshot = PageSnapshot(page: pageView.page)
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
                snapshot: snapshot,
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
                revision: snapshot.revision,
                transaction: false
            )
        }
        return pending
    }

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
