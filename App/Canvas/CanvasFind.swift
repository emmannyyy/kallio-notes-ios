import UIKit
import XoppCore

/// Find state for one canvas (web `FindBar`'s hooks).
struct FindState {
    var open = false
    var query = ""
    var searching = false
    var pdfHits: [Int: FindIndex.PdfHits] = [:]
    var matches: [FindMatch] = []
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

    func installFind() {
        view.addSubview(findBar)
        findBar.onQuery = { [weak self] text in self?.findQueryChanged(text) }
        findBar.onStep = { [weak self] direction in self?.stepFind(direction) }
        findBar.onClose = { [weak self] in self?.closeFind() }
        FileMenu.onFind = { [weak self] in self?.openFind() }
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
        if !findState.open {
            findState.open = true
            findBar.isHidden = false
            view.bringSubviewToFront(findBar)
            view.setNeedsLayout()
            view.layoutIfNeeded()
        }
        findBar.focusAndSelect()
        refreshFindStatus()
        publishDebug()
    }

    func closeFind() {
        guard findState.open else { return }
        findState = FindState()
        findBar.isHidden = true
        findBar.field.text = ""
        if findBar.field.isFirstResponder {
            findBar.field.resignFirstResponder()
        }
        paintFindHighlights()
        becomeFirstResponder()
        publishDebug()
    }

    func layoutFindBar(top: CGFloat) {
        guard !findBar.isHidden else { return }
        let size = findBar.sizeThatFits(view.bounds.size)
        findBar.frame = CGRect(x: view.bounds.width - size.width - 12, y: top + 8, width: size.width, height: size.height)
    }

    private func findQueryChanged(_ text: String) {
        let query = FindIndex.normalize(text)
        guard query != findState.query else { return }
        findState.query = query
        findState.current = -1
        findState.currentKey = nil
        guard !query.isEmpty else {
            findState.searching = false
            findState.pdfHits = [:]
            rebuildFindMatches(jump: false)
            return
        }
        findState.searching = rasterizer.pdfDocument != nil
        // Typed text shows at once; PDF text joins when the background search is back.
        rebuildFindMatches(jump: true)
        findIndex.searchPdf(url: rasterizer.pdfDocument?.url, query: query) { [weak self] hits in
            guard let self, self.findState.open, self.findState.query == query else { return }
            self.findState.searching = false
            self.findState.pdfHits = hits
            self.rebuildFindMatches(jump: true)
        }
    }

    /// Recompute matches; keep the current one when it is still there. A new query (`jump`)
    /// goes to its first match at or after the page in view.
    private func rebuildFindMatches(jump: Bool) {
        let matches = FindIndex.matches(pages: document.pages, pdf: findState.pdfHits, query: findState.query)
        findState.matches = matches
        findState.builtGeneration = document.generation
        findState.builtStructure = document.structureGeneration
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

    /// Scroll so the match sits in view, below the toolbar and the find bar.
    private func revealFindMatch(_ match: FindMatch) {
        guard scrollView.pageViews.indices.contains(match.page), let first = match.boxes.first else { return }
        let union = match.boxes.dropFirst().reduce(first) {
            Box(minX: min($0.minX, $1.minX), minY: min($0.minY, $1.minY), maxX: max($0.maxX, $1.maxX), maxY: max($0.maxY, $1.maxY))
        }
        let pageView = scrollView.pageViews[match.page]
        let local = CGRect(x: union.minX, y: union.minY, width: union.maxX - union.minX, height: union.maxY - union.minY)
        let rect = pageView.convert(local, to: scrollView)
        let offset = scrollView.contentOffset
        let topClear = scrollView.contentInset.top + (findBar.isHidden ? 0 : findBar.bounds.height + 16)
        let visibleTop = offset.y + topClear
        let visibleBottom = offset.y + scrollView.bounds.height - 24
        var target = offset
        if rect.minY < visibleTop || rect.maxY > visibleBottom {
            let room = scrollView.bounds.height - topClear
            target.y = rect.midY - topClear - room / 3
        }
        if rect.minX < offset.x + 12 || rect.maxX > offset.x + scrollView.bounds.width - 12 {
            target.x = rect.midX - scrollView.bounds.width / 2
        }
        target = scrollView.clampedContentOffset(target)
        if target != offset {
            scrollView.setContentOffset(target, animated: false)
            sync(.settled)
        }
    }

    func refreshFindStatus() {
        guard findState.open else { return }
        let count = findState.matches.count
        var status = ""
        if !findState.query.isEmpty {
            if count > 0 {
                status = "\(max(findState.current, 0) + 1) of \(count)"
            } else {
                status = findState.searching ? "Searching…" : "No matches"
            }
        }
        let scan = rasterizer.pdfDocument != nil && findIndex.pdfIsScan
        findBar.setStatus(
            status,
            hint: scan ? "This PDF is a scan; only typed notes can be searched." : "",
            canStep: count > 0
        )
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
            visible = rect.minY >= top && rect.maxY <= view.bounds.height && rect.minX >= 0 && rect.maxX <= view.bounds.width
                && !rect.intersects(findBar.frame)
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
        ]
    }
}
