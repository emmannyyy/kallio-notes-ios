import PDFKit
import UIKit
import XoppCore

/// Read mode state (web `ReadMode`): a selection on one page, and what was last copied.
struct ReadState {
    var selectionPage = -1
    var anchor: (Double, Double)?
    var text = ""
    var boxes: [Box] = []
    /// The Copy bar shows (set on pen up).
    var shown = false
    var copied = ""
    var lastLink = ""
    /// A pen / mouse contact in Read mode started on text: it selects, else it was a tap.
    var selecting = false
    var moved = false
    /// When the ink path last handled a tap, so the Read tap recogniser does not act twice.
    var inkTapAt: CFTimeInterval = 0
}

/// The "Read mode · Done" chip under the toolbar.
final class ReadChip: UIView {
    let label = UILabel()
    let done = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (chip: ReadChip, _: UITraitCollection) in
            chip.layer.borderColor = BarChrome.line.resolvedColor(with: chip.traitCollection).cgColor
        }
        backgroundColor = BarChrome.pop
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = BarChrome.line.cgColor
        layer.shadowColor = BarChrome.shadow.cgColor
        layer.shadowOpacity = 1
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 4)
        accessibilityIdentifier = "read-chip"
        label.text = "Read mode"
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = BarChrome.ink
        addSubview(label)
        var config = UIButton.Configuration.filled()
        config.title = "Done"
        config.baseBackgroundColor = BarChrome.accent
        config.baseForegroundColor = BarChrome.onAccent
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)
        done.configuration = config
        done.accessibilityIdentifier = "read-done"
        addSubview(done)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }


    override func sizeThatFits(_ size: CGSize) -> CGSize { CGSize(width: 176, height: 36) }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = CGRect(x: 14, y: 0, width: 86, height: bounds.height)
        done.frame = CGRect(x: bounds.width - 72, y: 4, width: 66, height: bounds.height - 8)
    }
}

extension CanvasViewController {
    static let readLayerName = "xw-read"

    func installRead() {
        readChip.done.addTarget(self, action: #selector(exitReadMode), for: .touchUpInside)
        view.addSubview(readChip)
        var config = UIButton.Configuration.filled()
        config.title = "Copy"
        config.baseBackgroundColor = BarChrome.ink
        config.baseForegroundColor = BarChrome.bar
        config.cornerStyle = .medium
        readCopyButton.configuration = config
        readCopyButton.accessibilityIdentifier = "read-copy"
        readCopyButton.isHidden = true
        readCopyButton.addTarget(self, action: #selector(readCopyTapped), for: .touchUpInside)
        view.addSubview(readCopyButton)
        readTap.addTarget(self, action: #selector(readTapped(_:)))
        readTap.isEnabled = false
        readTap.cancelsTouchesInView = false
        readTap.delaysTouchesEnded = false
        readTap.delegate = self
        scrollView.addGestureRecognizer(readTap)
    }

    var readMode: Bool { editorTool == .read }

    /// Entering or leaving Read mode (from `setEditorTool`).
    func readModeChanged() {
        let on = readMode
        readChip.isHidden = !on
        readTap.isEnabled = on
        if on {
            readText.load(url: rasterizer.pdfDocument?.url)
            view.bringSubviewToFront(readChip)
        } else {
            clearReadSelection()
        }
        for pageView in scrollView.pageViews { pageView.accessibilityHint = nil }
        syncReadLinks()
        view.setNeedsLayout()
    }

    @objc func exitReadMode() {
        guard readMode else { return }
        let back = previousEditorTool == .read ? CanvasTool.pen : previousEditorTool
        setEditorTool(back)
    }

    /// R toggles Read mode (web: "Read mode (again to leave)").
    @objc func keyRead() {
        guard !EditorKeyCommands.typing(view) else { return }
        if readMode { exitReadMode() } else { setEditorTool(.read) }
    }

    func layoutReadChrome(top: CGFloat) {
        if !readChip.isHidden {
            let size = readChip.sizeThatFits(view.bounds.size)
            readChip.frame = CGRect(x: (view.bounds.width - size.width) / 2, y: top + 10, width: size.width, height: size.height)
        }
        placeReadCopyButton()
    }

    // MARK: - Input (called from the ink recogniser)

    /// A pen, mouse or finger-draws contact in Read mode: true when it lands on PDF text (it then
    /// selects); anything else pans.
    func readAccepts(screen: CGPoint) -> Bool {
        guard let pageView = pageView(atScreen: screen) else { return false }
        guard let placement = readText.placement(for: pageView.page) else { return false }
        let point = pagePointOnPage(screen, pageView)
        return readText.hasText(placement, x: Double(point.x), y: Double(point.y))
    }

    func readBegan(screen: CGPoint) {
        guard let pageView = pageView(atScreen: screen) else { return }
        let point = pagePointOnPage(screen, pageView)
        readState.selecting = true
        readState.moved = false
        readState.selectionPage = pageView.index
        readState.anchor = (Double(point.x), Double(point.y))
        readState.text = ""
        readState.boxes = []
        readState.shown = false
        paintReadSelection()
    }

    func readMoved(screen: CGPoint) {
        guard readState.selecting, let anchor = readState.anchor,
              scrollView.pageViews.indices.contains(readState.selectionPage) else { return }
        let pageView = scrollView.pageViews[readState.selectionPage]
        let point = pagePointOnPage(screen, pageView)
        let x = min(max(0, Double(point.x)), pageView.page.width)
        let y = min(max(0, Double(point.y)), pageView.page.height)
        if abs(x - anchor.0) + abs(y - anchor.1) > 2 { readState.moved = true }
        guard readState.moved, let placement = readText.placement(for: pageView.page) else { return }
        if let selection = readText.selection(placement, from: anchor, to: (x, y)) {
            readState.text = selection.string ?? ""
            readState.boxes = readText.boxes(selection, placement)
        } else {
            readState.text = ""
            readState.boxes = []
        }
        paintReadSelection()
    }

    func readEnded(screen: CGPoint) {
        guard readState.selecting else { return }
        readState.selecting = false
        if !readState.moved {
            // A tap on text: follow a link under it, else clear.
            clearReadSelection()
            readState.inkTapAt = CACurrentMediaTime()
            followReadLink(screen: screen)
            return
        }
        if readState.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            clearReadSelection()
            return
        }
        readState.shown = true
        paintReadSelection()
        publishDebug()
    }

    func readCancelled() {
        readState.selecting = false
        if !readState.shown { clearReadSelection() }
    }

    @objc private func readTapped(_ gesture: UITapGestureRecognizer) {
        guard readMode, gesture.state == .ended else { return }
        if CACurrentMediaTime() - readState.inkTapAt < 0.4 { return }
        let screen = gesture.location(in: wetView)
        if !readState.boxes.isEmpty { clearReadSelection() }
        followReadLink(screen: screen)
    }

    private func followReadLink(screen: CGPoint) {
        guard let pageView = pageView(atScreen: screen),
              let placement = readText.placement(for: pageView.page) else { return }
        let point = pagePointOnPage(screen, pageView)
        switch readText.link(placement, x: Double(point.x), y: Double(point.y)) {
        case .page(let pdfPage):
            readState.lastLink = "page:\(pdfPage)"
            if let index = PdfOutline.modelPage(document.pages, pdfPage: pdfPage) {
                jumpToPage(index)
            }
        case .url(let url):
            readState.lastLink = url.absoluteString
            // A PDF is untrusted: only web and mail links leave the app, never custom app schemes.
            guard let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else { break }
            let alert = UIAlertController(title: "Open this link?", message: url.absoluteString, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(UIAlertAction(title: "Open", style: .default) { _ in UIApplication.shared.open(url) })
            present(alert, animated: true)
        case nil:
            break
        }
        publishDebug()
    }

    // MARK: - Selection

    @objc func readCopyTapped() {
        _ = copyReadSelection()
        clearReadSelection()
    }

    /// Cmd+C in Read mode with text selected. False when there is nothing to copy.
    @discardableResult
    func copyReadSelection() -> Bool {
        let text = readState.text
        guard readMode, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        UIPasteboard.general.string = text
        readState.copied = text
        publishDebug()
        return true
    }

    /// Escape in Read mode: clear the selection, or leave when there is none.
    func readEscape() {
        if !readState.boxes.isEmpty { clearReadSelection() } else { exitReadMode() }
    }

    func clearReadSelection() {
        readState.selectionPage = -1
        readState.anchor = nil
        readState.text = ""
        readState.boxes = []
        readState.shown = false
        readState.selecting = false
        paintReadSelection()
        publishDebug()
    }

    func paintReadSelection() {
        for pageView in scrollView.pageViews {
            let existing = pageView.layer.sublayers?.first { $0.name == Self.readLayerName }
            guard pageView.index == readState.selectionPage, !readState.boxes.isEmpty else {
                existing?.removeFromSuperlayer()
                continue
            }
            let host = existing ?? {
                let layer = CALayer()
                layer.name = Self.readLayerName
                layer.zPosition = 49
                layer.actions = NoAnimation.actions
                pageView.layer.addSublayer(layer)
                return layer
            }()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            host.frame = pageView.bounds
            host.sublayers?.forEach { $0.removeFromSuperlayer() }
            for box in readState.boxes {
                let mark = CALayer()
                mark.actions = NoAnimation.actions
                mark.frame = CGRect(x: box.minX, y: box.minY, width: box.maxX - box.minX, height: box.maxY - box.minY)
                mark.backgroundColor = UIColor(red: 56 / 255, green: 120 / 255, blue: 1, alpha: 0.30).cgColor
                mark.compositingFilter = "multiplyBlendMode"
                host.addSublayer(mark)
            }
            CATransaction.commit()
        }
        placeReadCopyButton()
    }

    /// The Copy bar sits above the selection (below it near the page top), kept inside the view.
    func placeReadCopyButton() {
        guard readState.shown, !readState.boxes.isEmpty,
              scrollView.pageViews.indices.contains(readState.selectionPage) else {
            readCopyButton.isHidden = true
            return
        }
        let pageView = scrollView.pageViews[readState.selectionPage]
        let minX = readState.boxes.map(\.minX).min() ?? 0
        let minY = readState.boxes.map(\.minY).min() ?? 0
        let maxY = readState.boxes.map(\.maxY).max() ?? 0
        let top = pageView.convert(CGPoint(x: minX, y: minY), to: view)
        let bottom = pageView.convert(CGPoint(x: minX, y: maxY), to: view)
        let size = CGSize(width: 76, height: 40)
        let chromeTop = (toolbar.isHidden ? view.safeAreaInsets.top : toolbar.frame.maxY) + 8
        var y = top.y - size.height - 8
        if y < chromeTop { y = bottom.y + 8 }
        let x = min(max(8, top.x), view.bounds.width - size.width - 8)
        readCopyButton.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
        readCopyButton.isHidden = false
        view.bringSubviewToFront(readCopyButton)
    }

    /// PDF links as link elements inside each mounted page view (web `.read-link`): they follow
    /// zoom and scroll with no work, and VoiceOver / UI tests can find them. Taps fall through
    /// to the scroll view's Read tap.
    func syncReadLinks() {
        for pageView in scrollView.pageViews {
            let existing = pageView.subviews.filter { $0.tag == 0x7EAD }
            guard readMode, let placement = readText.placement(for: pageView.page) else {
                existing.forEach { $0.removeFromSuperview() }
                continue
            }
            let key = "\(placement.pdfIndex)"
            if let first = existing.first, first.accessibilityHint == key { continue }
            if existing.isEmpty, pageView.accessibilityHint == key { continue }
            existing.forEach { $0.removeFromSuperview() }
            pageView.accessibilityHint = key
            for (index, link) in readText.links(placement).enumerated() {
                let box = link.box
                let mark = UIView(frame: CGRect(x: box.minX, y: box.minY, width: box.maxX - box.minX, height: box.maxY - box.minY))
                mark.tag = 0x7EAD
                mark.isUserInteractionEnabled = false
                mark.backgroundColor = .clear
                mark.isAccessibilityElement = true
                mark.accessibilityTraits = .link
                mark.accessibilityHint = key
                mark.accessibilityLabel = link.url?.absoluteString ?? "Link in this document"
                mark.accessibilityIdentifier = "read-link-\(pageView.index + 1)-\(index)"
                pageView.addSubview(mark)
            }
        }
    }

    var readDebugFacts: [String: Any] {
        [
            "readMode": readMode,
            "readSelection": readState.text,
            "readSelectionPage": readState.selectionPage,
            "readSelectionBoxes": readState.boxes.count,
            "readCopyShown": !readCopyButton.isHidden,
            "readCopied": readState.copied,
            "readLastLink": readState.lastLink,
        ]
    }
}
