import KallioEditor
import UIKit
import XoppCore
import XoppFind

/// Find state for one canvas (web `FindBar`'s hooks).
struct FindState {
    var open = false
    var query = ""
    var searching = false
    var pdfHits: [Int: FindPdf.PageHits] = [:]
    var matches: [FindMatch] = []
    /// One per page with matches, for the results list.
    var rows: [FindResultRow] = []
    var filter: FindFilter = .all
    var resultsOpen = false
    /// Set when the page could not scroll the current match out from under the results list:
    /// the list starts here, below the match, instead.
    var resultsTop: CGFloat?
    /// Handwriting hits (by page content key) and scanned-page hits (by PDF page) for the query,
    /// mapped to model pages on each rebuild.
    var inkHits: [InkMatch] = []
    var scanHits: [ScanMatch] = []
    /// A background search of what has been read is running.
    var indexSearching = false
    /// The first hits from reading for a new query may move the view; later ones never do.
    var indexMayJump = false
    /// When the query was typed, until every search for it has answered (debug HUD).
    var searchStarted: TimeInterval?
    var current = -1
    /// The current match's page and first box corner, so it survives a rebuild (text typed, page moved).
    var currentKey: (page: Int, x: Double, y: Double)?
    /// Model generation / structure the matches were built from (typed text is searched live).
    var builtGeneration = -1
    var builtStructure = -1
    /// Highlight boxes painted on mounted pages at the last sync (debug report).
    var painted = 0
}

extension CanvasViewController {
    static let findLayerName = "xw-find"
    /// Handwriting is matched here, never on the main thread.
    private static let findQueue = DispatchQueue(label: "kallio.find.match", qos: .userInitiated)

    /// The notebook opened (or was replaced): start reading its handwriting and scanned pages.
    func startFindIndex() {
        stopFindIndex()
        let ink = FindInkSession(document: document, notebookID: session?.notebookId, visible: scrollView.pageNearestCenter)
        ink.onChange = { [weak self] in self?.findIndexChanged() }
        findInk = ink
        refreshFindScan()
    }

    func stopFindIndex() {
        findInk?.stop()
        findInk = nil
        findScan?.stop()
        findScan = nil
    }

    /// Cheap to call often: starts, replaces or stops the reading of scanned pages to match the
    /// PDF behind the notebook.
    func refreshFindScan() {
        let handle = rasterizer.pdfDocument
        guard findScan?.pdf !== handle else { return }
        findScan?.stop()
        findScan = nil
        // Hits from the replaced PDF must not stay.
        findState.scanHits = []
        guard let handle, document.pages.contains(where: { Self.pdfPage(of: $0) != nil }) else { return }
        let scan = FindScanSession(pdf: handle, visible: findVisiblePdfPage)
        scan.onChange = { [weak self] in self?.findIndexChanged() }
        findScan = scan
    }

    private static func pdfPage(of page: Page) -> Int? {
        if case .pdf(let number, _, _) = page.background { return number }
        return nil
    }

    /// The PDF page behind the page in view, or the nearest one.
    var findVisiblePdfPage: Int {
        let center = scrollView.pageNearestCenter
        for distance in 0..<document.pages.count {
            for index in [center + distance, center - distance] where document.pages.indices.contains(index) {
                if let number = Self.pdfPage(of: document.pages[index]) { return number }
            }
        }
        return 0
    }

    /// Reading moved on, or a page's words changed.
    private func findIndexChanged() {
        guard findState.open else {
            publishDebug()
            return
        }
        refreshFindStatus()
        publishDebug()
        guard !findState.query.isEmpty else { return }
        findThrottle.call { [weak self] in self?.runIndexSearch() }
    }

    /// Searches what has been read (handwriting and scanned pages) off the main thread.
    private func runIndexSearch() {
        guard findState.open, !findState.query.isEmpty else { return }
        let entries = findInk?.entries(for: document.pages) ?? []
        let scanned = findScan?.text
        guard !entries.isEmpty || scanned != nil else {
            findTickets.void()
            findState.indexSearching = false
            if findState.inkHits.isEmpty, findState.scanHits.isEmpty {
                refreshFindStatus()
                publishDebug()
            } else {
                findState.inkHits = []
                findState.scanHits = []
                rebuildFindMatches(jump: false)
            }
            return
        }
        let ticket = findTickets.issue(findState.query)
        findState.indexSearching = true
        Self.findQueue.async {
            let ink = InkMatcher.matches(query: ticket.query, pages: entries)
            let scan = scanned?.matches(query: ticket.query) ?? []
            DispatchQueue.main.async { [weak self] in
                guard let self, self.findState.open, self.findTickets.accepts(ticket) else { return }
                self.applyIndexHits(ink: ink, scan: scan)
            }
        }
    }

    private func applyIndexHits(ink: [InkMatch], scan: [ScanMatch]) {
        findState.indexSearching = false
        let found = !ink.isEmpty || !scan.isEmpty
        // Scroll to them only while the user is still at the field waiting, and only once.
        let jump = findState.indexMayJump && found && findState.current < 0 && findBar.field.isFirstResponder
        if found { findState.indexMayJump = false }
        defer { noteFindSearchDone() }
        guard ink != findState.inkHits || scan != findState.scanHits else {
            refreshFindStatus()
            publishDebug()
            return
        }
        findState.inkHits = ink
        findState.scanHits = scan
        rebuildFindMatches(jump: jump)
    }

    private func noteFindSearchDone() {
        guard let started = findState.searchStarted, !findState.searching, !findState.indexSearching else { return }
        findState.searchStarted = nil
        findLastSearchMilliseconds = (ProcessInfo.processInfo.systemUptime - started) * 1000
    }

    /// What is still being read and matters to what is shown, one line each.
    var findReadingText: String {
        var lines: [String] = []
        if let ink = findInk, ink.isReading, findState.filter != .text {
            lines.append("Reading handwriting… \(ink.done) of \(ink.total) pages")
        }
        if let scan = findScan, scan.isReading, findState.filter != .handwriting {
            lines.append("Reading scanned pages… \(scan.done) of \(scan.total)")
        }
        return lines.joined(separator: "\n")
    }

    /// The empty list while reading goes on.
    private var findStillReadingText: String? {
        if findInk?.isReading == true, findState.filter != .text {
            return "No matches yet — still reading handwriting"
        }
        if findScan?.isReading == true, findState.filter != .handwriting {
            return "No matches yet — still reading scanned pages"
        }
        return nil
    }

    /// The "Find" lines of the debug HUD.
    var findHUDText: String {
        let ink = (done: findInk?.done ?? 0, total: findInk?.total ?? 0)
        let scan = (done: findScan?.done ?? 0, total: findScan?.total ?? 0)
        var allRead: Double?
        if findInk?.isReading != true, findScan?.isReading != true {
            allRead = [findInk?.indexedMilliseconds, findScan?.indexedMilliseconds].compactMap { $0 }.max()
                .map { Double($0) / 1000 }
        }
        let read = [findInk?.measured, findScan?.measured].compactMap { $0 }
        let pages = read.reduce(0) { $0 + $1.pages }
        let seconds = read.reduce(0.0) { $0 + $1.seconds }
        return FindHUD.text(
            handwriting: ink,
            scanned: scan,
            allReadSeconds: allRead,
            millisecondsPerPage: pages > 0 ? seconds / Double(pages) * 1000 : nil,
            lastSearchMilliseconds: findLastSearchMilliseconds
        )
    }

    func installFind() {
        view.addSubview(findBar)
        findBar.onQuery = { [weak self] text in self?.findQueryChanged(text) }
        findBar.onStep = { [weak self] direction in self?.stepFind(direction) }
        findBar.onClose = { [weak self] in self?.closeFind() }
        findBar.onToggleResults = { [weak self] in self?.toggleFindResults() }
        findBar.onMoveRow = { [weak self] direction in self?.moveFindRow(direction) }
        view.addSubview(findResults)
        findResults.onFilter = { [weak self] filter in self?.findFilterChanged(filter) }
        findResults.onSelect = { [weak self] row in self?.selectFindRow(row) }
        findResults.imageForPage = { [weak self] page in self?.thumbnail(page) }
        findResults.onNeedImage = { [weak self] page in self?.requestThumbnail(page) }
        // The keyboard covers the foot of the list: size it again as the keyboard comes and goes.
        for name in [UIResponder.keyboardDidShowNotification, UIResponder.keyboardDidHideNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(findKeyboardChanged), name: name, object: nil)
        }
        FileMenu.onFind = { [weak self] in self?.openFind() }
    }

    @objc private func findKeyboardChanged() {
        guard findState.resultsOpen else { return }
        // More or less room: the list may need to move off the current match, or back under the bar.
        findState.resultsTop = nil
        view.setNeedsLayout()
        view.layoutIfNeeded()
        dodgeCurrentMatch()
    }

    /// The list moves below the current match when it would cover it and there is room there.
    /// Nothing scrolls.
    private func dodgeCurrentMatch() {
        findState.resultsTop = nil
        guard !findResults.isHidden, findState.matches.indices.contains(findState.current) else { return }
        let match = findState.matches[findState.current]
        guard let shown = findMatchRect(match) else { return }
        if findResultsHomeFrame().intersects(shown) {
            findState.resultsTop = shown.maxY + 8
        }
        view.setNeedsLayout()
    }

    /// A match's boxes together, in the canvas view's space.
    private func findMatchRect(_ match: FindMatch) -> CGRect? {
        guard scrollView.pageViews.indices.contains(match.page), let union = Self.union(match.boxes) else { return nil }
        return scrollView.pageViews[match.page].convert(union, to: view)
    }

    private static func union(_ boxes: [Box]) -> CGRect? {
        guard !boxes.isEmpty else { return nil }
        return boxes.reduce(CGRect.null) {
            $0.union(CGRect(x: $1.minX, y: $1.minY, width: $1.maxX - $1.minX, height: $1.maxY - $1.minY))
        }
    }

    /// Cmd+F or File → Find…: open the bar, or focus and select its field again.
    @objc func keyFind() {
        openFind()
    }

    @objc func keyFindNext() {
        guard findState.open else { return openFind() }
        stepFind(1)
    }

    @objc func keyFindPrevious() {
        guard findState.open else { return openFind() }
        stepFind(-1)
    }

    func openFind() {
        // The toolbar's own popovers and the find bar share the same corner.
        _ = toolbar.dismissOverlays()
        if !findState.open {
            findState.open = true
            findState.filter = FindResultsPanel.storedFilter()
            findResults.filter = findState.filter
            findResults.whiteboard = document.isWhiteboard
            findBar.isHidden = false
            // Above the canvas and its panels, below the toolbar and the popovers it opens.
            view.insertSubview(findResults, belowSubview: toolbar)
            view.insertSubview(findBar, belowSubview: toolbar)
            view.setNeedsLayout()
            view.layoutIfNeeded()
        }
        findBar.focusAndSelect()
        refreshFindStatus()
        publishDebug()
    }

    func closeFind() {
        guard findState.open else { return }
        findTickets.void()
        findThrottle.cancel()
        findState = FindState()
        findBar.isHidden = true
        findBar.setResultsOpen(false)
        findResults.isHidden = true
        findResults.show(rows: [], currentPage: nil, emptyText: "")
        findBar.field.text = ""
        if findBar.field.isFirstResponder {
            findBar.field.resignFirstResponder()
        }
        paintFindHighlights()
        becomeFirstResponder()
        // Give back the room the bar had above the page.
        view.setNeedsLayout()
        publishDebug()
    }

    /// While Find is open the page can be scrolled down by the height of the bar, so a match at the
    /// very top of the document is not stuck under it.
    var findScrollRoom: CGFloat {
        guard findState.open, !findBar.isHidden else { return 0 }
        return findBar.sizeThatFits(view.bounds.size).height + (toolbar.isHidden ? 60 : 8) + 8
    }

    func layoutFindBar(top: CGFloat) {
        guard !findBar.isHidden else { return }
        let size = findBar.sizeThatFits(view.bounds.size)
        let side: CGFloat = view.bounds.width < 500 ? 16 : 12
        // With the toolbar hidden, its Show button has this corner: sit below it.
        let y = top + (toolbar.isHidden ? 60 : 8)
        findBar.frame = CGRect(x: view.bounds.width - size.width - side, y: y, width: size.width, height: size.height)
        layoutFindResults()
    }

    private func layoutFindResults() {
        guard !findResults.isHidden else { return }
        var frame = findResultsHomeFrame()
        if let top = findState.resultsTop, findResultsBottom - top >= FindResultsPanel.minimumHeight {
            frame.origin.y = top
            frame.size.height = min(frame.height, findResultsBottom - top)
        }
        findResults.frame = frame
    }

    /// The foot of what can be seen: above the home indicator or the software keyboard.
    var findResultsBottom: CGFloat {
        let keyboardTop = view.keyboardLayoutGuide.layoutFrame.minY
        return min(view.bounds.height - view.safeAreaInsets.bottom, keyboardTop > 0 ? keyboardTop : view.bounds.height) - 8
    }

    /// Under the bar, as wide as the bar, at most 60% of the canvas and clear of the keyboard.
    private func findResultsHomeFrame() -> CGRect {
        let top = findBar.frame.maxY + 6
        let canvas = view.bounds.height - (toolbar.isHidden ? view.safeAreaInsets.top : toolbar.frame.maxY)
        let height = findResults.height(maxHeight: min(canvas * 0.6, findResultsBottom - top))
        return CGRect(x: findBar.frame.minX, y: top, width: findBar.frame.width, height: height)
    }

    func toggleFindResults() {
        guard findState.open else { return }
        findState.resultsOpen.toggle()
        findResults.isHidden = !findState.resultsOpen
        findBar.setResultsOpen(findState.resultsOpen)
        refreshFindResults()
        view.setNeedsLayout()
        view.layoutIfNeeded()
        // The list may now lie over the current match.
        if findState.resultsOpen, findState.matches.indices.contains(findState.current) {
            revealFindMatch(findState.matches[findState.current])
        }
        publishDebug()
    }

    private func findFilterChanged(_ filter: FindFilter) {
        guard filter != findState.filter else { return }
        findState.filter = filter
        findState.current = -1
        rebuildFindMatches(jump: true)
    }

    /// A tap on a result: that page's first match becomes the current one; the list stays.
    private func selectFindRow(_ row: FindResultRow) {
        if findBar.field.isFirstResponder {
            findBar.field.resignFirstResponder()
            becomeFirstResponder()
            view.layoutIfNeeded()
        }
        goToFindMatch(row.firstMatch)
    }

    private func moveFindRow(_ direction: Int) {
        let rows = findState.rows
        guard !rows.isEmpty, findState.matches.indices.contains(findState.current) else { return }
        let page = findState.matches[findState.current].page
        let here = rows.firstIndex { $0.page == page } ?? 0
        goToFindMatch(rows[(here + direction + rows.count) % rows.count].firstMatch)
    }

    private func refreshFindResults() {
        guard findState.resultsOpen else { return }
        let page = findState.matches.indices.contains(findState.current) ? findState.matches[findState.current].page : nil
        let empty: String
        if findState.query.isEmpty {
            empty = "Type a word to search"
        } else if findState.searching || findState.indexSearching {
            empty = "Searching…"
        } else {
            empty = findStillReadingText ?? "No matches"
        }
        findResults.show(
            rows: findState.rows,
            currentPage: page,
            emptyText: empty,
            version: document.structureGeneration
        )
    }

    private func findQueryChanged(_ text: String) {
        let query = FindQuery.normalize(text)
        guard query != findState.query else { return }
        findState.query = query
        findState.current = -1
        findState.currentKey = nil
        findState.inkHits = []
        findState.scanHits = []
        findState.indexSearching = false
        findState.indexMayJump = true
        findState.searchStarted = ProcessInfo.processInfo.systemUptime
        findTickets.void()
        findThrottle.cancel()
        guard !query.isEmpty else {
            findState.searchStarted = nil
            findState.searching = false
            findState.pdfHits = [:]
            rebuildFindMatches(jump: false)
            return
        }
        findState.searching = rasterizer.pdfDocument != nil
        // Typed text shows at once; PDF text joins when the background search is back.
        rebuildFindMatches(jump: true)
        runIndexSearch()
        findIndex.searchPdf(url: rasterizer.pdfDocument?.url, query: query) { [weak self] hits in
            guard let self, self.findState.open, self.findState.query == query else { return }
            self.findState.searching = false
            self.findState.pdfHits = hits
            self.rebuildFindMatches(jump: true)
            self.noteFindSearchDone()
        }
    }

    /// Recompute matches; keep the current one when it is still there. A new query (`jump`)
    /// goes to its first match at or after the page in view.
    private func rebuildFindMatches(jump: Bool) {
        let keys = findState.inkHits.isEmpty ? [] : document.pages.map { findInk?.key(of: $0) }
        var read = InkFindResults.byPage(findState.inkHits, keys: keys)
        read.merge(ScanFindResults.byPage(findState.scanHits, pages: document.pages)) { $0 + $1 }
        let matches = FindMerge.matches(
            pages: document.pages,
            pdf: findState.pdfHits,
            query: findState.query,
            filter: findState.filter,
            extra: read
        )
        findState.matches = matches
        findState.rows = FindMerge.rows(matches)
        findState.builtGeneration = document.generation
        findState.builtStructure = document.structureGeneration
        // Searching typed text loaded the pages: their handwriting can be read now.
        if session?.notebook != nil { findInk?.documentChanged() }
        if matches.isEmpty {
            findState.current = -1
        } else if let key = findState.currentKey,
                  let same = matches.firstIndex(where: { $0.page == key.page && Self.cornerMatches($0, key) }) {
            findState.current = same
        } else if jump {
            let from = scrollView.pageNearestCenter
            let first = matches.firstIndex { $0.page >= from } ?? 0
            goToFindMatch(first)
            return
        } else {
            findState.current = min(max(findState.current, 0), matches.count - 1)
        }
        refreshFindStatus()
        paintFindHighlights()
        publishDebug()
    }

    private static func cornerMatches(_ match: FindMatch, _ key: (page: Int, x: Double, y: Double)) -> Bool {
        guard let box = match.boxes.first else { return false }
        return abs(box.minX - key.x) < 0.01 && abs(box.minY - key.y) < 0.01
    }

    func stepFind(_ direction: Int) {
        let count = findState.matches.count
        guard count > 0 else { return }
        let next = findState.current < 0 ? 0 : (findState.current + direction + count) % count
        goToFindMatch(next)
    }

    private func goToFindMatch(_ index: Int) {
        guard findState.matches.indices.contains(index) else { return }
        let match = findState.matches[index]
        findState.current = index
        if let box = match.boxes.first {
            findState.currentKey = (match.page, box.minX, box.minY)
        }
        revealFindMatch(match)
        refreshFindStatus()
        paintFindHighlights()
        publishDebug()
    }

    /// Scroll so the match sits in view: below the toolbar and the find bar, above the keyboard,
    /// and clear of the results list when there is room.
    private func revealFindMatch(_ match: FindMatch) {
        guard scrollView.pageViews.indices.contains(match.page), let local = Self.union(match.boxes) else { return }
        // The bar's height follows its status line: lay it, and the room it needs, out first.
        view.setNeedsLayout()
        view.layoutIfNeeded()
        let pageView = scrollView.pageViews[match.page]
        let rect = pageView.convert(local, to: scrollView)
        let offset = scrollView.contentOffset
        let baseInset = scrollView.contentInset.top - appliedFindRoom
        let topClear = findBar.isHidden ? baseInset : max(baseInset, findBar.frame.maxY + 8)
        let bottom = findResultsBottom - 16
        var target = offset
        if rect.minY < offset.y + topClear || rect.maxY > offset.y + bottom {
            target.y = rect.midY - topClear - (bottom - topClear) / 3
        }
        if rect.minX < offset.x + 12 || rect.maxX > offset.x + scrollView.bounds.width - 12 {
            target.x = rect.midX - scrollView.bounds.width / 2
        }
        target = scrollView.clampedContentOffset(target)
        if !findResults.isHidden {
            // The results list must not cover the match: if it would, bring the match below it,
            // unless that would put it behind the keyboard.
            let list = view.convert(findResultsHomeFrame(), to: scrollView).offsetBy(dx: -offset.x, dy: -offset.y)
            let below = bottom - list.maxY
            if list.intersects(rect.offsetBy(dx: -target.x, dy: -target.y)), below >= rect.height + 16 {
                target.y = rect.midY - list.maxY - max(rect.height / 2 + 8, below / 3)
                target = scrollView.clampedContentOffset(target)
            }
        }
        // Use the room above the top of the document only when the bar would cover the match
        // without it.
        if target.y < -baseInset {
            let bar = findBar.convert(findBar.bounds, to: scrollView).offsetBy(dx: -offset.x, dy: -offset.y)
            if !bar.intersects(rect.offsetBy(dx: -target.x, dy: baseInset)) {
                target.y = -baseInset
            }
        }
        if target != offset {
            scrollView.setContentOffset(target, animated: false)
            sync(.settled)
        }
        // The top of the document cannot scroll further down: move the list instead.
        dodgeCurrentMatch()
    }

    func refreshFindStatus() {
        guard findState.open else { return }
        refreshFindResults()
        let count = findState.matches.count
        var status = ""
        if !findState.query.isEmpty {
            if count > 0 {
                status = "\(max(findState.current, 0) + 1) of \(count)"
            } else {
                status = findState.searching || findState.indexSearching ? "Searching…" : "No matches"
            }
        }
        findBar.setStatus(status, hint: findReadingText, canStep: count > 0)
    }

    /// Called from `sync`: typed text may have changed (re-match), and page views come and go.
    func syncFind() {
        guard findState.open || findState.painted > 0 else { return }
        if findState.open, !findState.query.isEmpty,
           findState.builtGeneration != document.generation || findState.builtStructure != document.structureGeneration {
            rebuildFindMatches(jump: false)
            return
        }
        paintFindHighlights()
    }

    /// Every match, the current one stronger, on each mounted page (page points: the page
    /// views are sized in points at zoom 1). Multiply blending keeps ink and PDF text dark.
    func paintFindHighlights() {
        var byPage: [Int: [(Box, Bool)]] = [:]
        if findState.open {
            for (index, match) in findState.matches.enumerated() {
                for box in match.boxes {
                    byPage[match.page, default: []].append((box, index == findState.current))
                }
            }
        }
        var painted = 0
        for pageView in scrollView.pageViews {
            let existing = pageView.layer.sublayers?.first { $0.name == Self.findLayerName }
            let boxes = byPage[pageView.index] ?? []
            guard !boxes.isEmpty else {
                existing?.removeFromSuperlayer()
                continue
            }
            let signature = boxes.map { "\($0.0.minX),\($0.0.minY),\($0.0.maxX),\($0.0.maxY),\($0.1)" }.joined(separator: ";")
            let host: CALayer
            if let existing {
                host = existing
            } else {
                host = CALayer()
                host.name = Self.findLayerName
                host.zPosition = 50
                host.actions = NoAnimation.actions
                pageView.layer.addSublayer(host)
            }
            painted += boxes.count
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            host.frame = pageView.bounds
            if host.value(forKey: "xwSignature") as? String != signature {
                host.setValue(signature, forKey: "xwSignature")
                host.sublayers?.forEach { $0.removeFromSuperlayer() }
                for (box, current) in boxes {
                    let mark = CALayer()
                    mark.actions = NoAnimation.actions
                    mark.frame = CGRect(x: box.minX, y: box.minY, width: box.maxX - box.minX, height: box.maxY - box.minY)
                    mark.backgroundColor = current
                        ? UIColor(red: 1, green: 140 / 255, blue: 0, alpha: 0.45).cgColor
                        : UIColor(red: 1, green: 210 / 255, blue: 0, alpha: 0.38).cgColor
                    mark.compositingFilter = "multiplyBlendMode"
                    mark.cornerRadius = 1.5
                    host.addSublayer(mark)
                }
            }
            CATransaction.commit()
        }
        findState.painted = painted
    }

    var findDebugFacts: [String: Any] {
        let current = findState.matches.indices.contains(findState.current) ? findState.matches[findState.current] : nil
        let box = current?.boxes.first
        var visible = false
        if let current, let box, scrollView.pageViews.indices.contains(current.page) {
            let pageView = scrollView.pageViews[current.page]
            let rect = pageView.convert(
                CGRect(x: box.minX, y: box.minY, width: box.maxX - box.minX, height: box.maxY - box.minY),
                to: view
            )
            let top = toolbar.isHidden ? view.safeAreaInsets.top : toolbar.frame.maxY
            visible = rect.minY >= top && rect.maxY <= findResultsBottom + 8 && rect.minX >= 0 && rect.maxX <= view.bounds.width
                && !rect.intersects(findBar.frame)
                && (findResults.isHidden || !rect.intersects(findResults.frame))
        }
        return [
            "findCurrentVisible": visible,
            "findOpen": findState.open,
            "findQuery": findState.query,
            "findCount": findState.matches.count,
            "findCurrent": findState.current,
            "findCurrentPage": current?.page ?? -1,
            "findCurrentBox": box.map { [$0.minX, $0.minY, $0.maxX, $0.maxY] } ?? [],
            "findMatchPages": findState.matches.map(\.page),
            "findSearching": findState.searching,
            "findPainted": findState.painted,
            "findScan": findIndex.pdfIsScan,
            "findFieldFocused": findBar.field.isFirstResponder,
            "findSource": findState.filter.rawValue,
            "findResultsOpen": findState.resultsOpen,
            "findRowPages": findState.rows.map(\.page),
            "findRowCounts": findState.rows.map(\.count),
            "findInkDone": findInk?.done ?? 0,
            "findInkTotal": findInk?.total ?? 0,
            "findInkIndexedMs": findInk?.indexedMilliseconds ?? -1,
            "findInkSearching": findState.indexSearching,
            "findScanDone": findScan?.done ?? 0,
            "findScanTotal": findScan?.total ?? 0,
            "findScanIndexedMs": findScan?.indexedMilliseconds ?? -1,
            "findCountBySource": Dictionary(grouping: findState.matches, by: \.source.rawValue).mapValues(\.count),
        ]
    }
}
