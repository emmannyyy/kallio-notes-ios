import KallioEditor
import PDFKit
import UIKit
import XoppCore

/// PDF text and links under the Select tool (PDF-11 / PDF-12): holding on a word selects it, dragging
/// on extends it, and a tap on a link follows it. The rules are `SelectPress` in XoppCore.
struct PdfTextState {
    var selectionPage = -1
    /// Where the hold landed, and the word there (a selection never shrinks below it).
    var anchor: (Double, Double)?
    var word: PDFSelection?
    var text = ""
    var boxes: [Box] = []
    /// The Copy bar shows (set on lift).
    var shown = false
    var copied = ""
    var lastLink = ""
}

/// A PDF link's place on the page, for VoiceOver and UI tests. Touches fall through to Select.
private final class PdfLinkMark: UIView {
    var open: (() -> Void)?

    override func accessibilityActivate() -> Bool {
        open?()
        return open != nil
    }
}

extension CanvasViewController {
    static let pdfSelectionLayerName = "xw-pdf-selection"

    func installPdfText() {
        var config = UIButton.Configuration.filled()
        config.title = "Copy"
        config.baseBackgroundColor = BarChrome.ink
        config.baseForegroundColor = BarChrome.bar
        config.cornerStyle = .medium
        pdfCopyButton.configuration = config
        pdfCopyButton.accessibilityIdentifier = "pdf-copy"
        pdfCopyButton.isHidden = true
        pdfCopyButton.addTarget(self, action: #selector(pdfCopyTapped), for: .touchUpInside)
        view.addSubview(pdfCopyButton)
    }

    /// From `setEditorTool`: text selection and link places belong to Select only.
    func pdfTextToolChanged() {
        if editorTool != .select { clearPdfSelection() }
        syncPdfLinks()
    }

    private func pdfPlacement(page: Int) -> PdfTextReader.Placement? {
        guard document.pages.indices.contains(page) else { return nil }
        pdfReader.load(url: rasterizer.pdfDocument?.url)
        return pdfReader.placement(for: document.pages[page])
    }

    // MARK: - Selection (driven by the Select tool's contact, page points)

    func hasPdfText(page: Int, x: Double, y: Double) -> Bool {
        guard let placement = pdfPlacement(page: page) else { return false }
        return pdfReader.word(placement, x: x, y: y) != nil
    }

    /// Select the word under a point. False when there is none.
    @discardableResult
    func beginPdfSelection(page: Int, x: Double, y: Double) -> Bool {
        guard let placement = pdfPlacement(page: page), let word = pdfReader.word(placement, x: x, y: y) else { return false }
        // The Select options would cover the text and the Copy bar in a narrow window.
        _ = toolbar.dismissOverlays()
        pdfText.selectionPage = page
        pdfText.anchor = (x, y)
        pdfText.word = word
        pdfText.shown = false
        show(word, placement)
        return true
    }

    /// Stretch the selection from the held word to a point on the same page.
    func extendPdfSelection(page: Int, x: Double, y: Double) {
        guard page == pdfText.selectionPage, let anchor = pdfText.anchor, let word = pdfText.word,
              let placement = pdfPlacement(page: page) else { return }
        let onWord = pdfReader.boxes(word, placement).contains { boxContains($0, x, y) }
        guard !onWord, let stretched = pdfReader.selection(placement, from: anchor, to: (x, y)) else {
            show(word, placement)
            return
        }
        stretched.add(word)
        show(stretched, placement)
    }

    private func show(_ selection: PDFSelection, _ placement: PdfTextReader.Placement) {
        pdfText.text = selection.string ?? ""
        pdfText.boxes = pdfReader.boxes(selection, placement)
        paintPdfSelection()
    }

    /// The contact lifted (the Copy bar appears) or was cancelled (a selection not yet shown goes).
    func endPdfSelection(cancelled: Bool) {
        if pdfText.shown { return }
        if cancelled || pdfText.boxes.isEmpty {
            clearPdfSelection()
            return
        }
        pdfText.shown = true
        paintPdfSelection()
        publishDebug()
    }

    func clearPdfSelection() {
        guard pdfText.selectionPage >= 0 else { return }
        pdfText.selectionPage = -1
        pdfText.anchor = nil
        pdfText.word = nil
        pdfText.text = ""
        pdfText.boxes = []
        pdfText.shown = false
        paintPdfSelection()
        publishDebug()
    }

    @objc func pdfCopyTapped() {
        copyPdfSelection()
        clearPdfSelection()
    }

    /// Cmd+C and the three-finger copy. False when no PDF text is selected.
    @discardableResult
    func copyPdfSelection() -> Bool {
        let text = pdfText.text
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        UIPasteboard.general.string = text
        pdfText.copied = text
        publishDebug()
        return true
    }

    private func paintPdfSelection() {
        for pageView in scrollView.pageViews {
            let existing = pageView.layer.sublayers?.first { $0.name == Self.pdfSelectionLayerName }
            guard pageView.index == pdfText.selectionPage, !pdfText.boxes.isEmpty else {
                existing?.removeFromSuperlayer()
                continue
            }
            let host = existing ?? {
                let layer = CALayer()
                layer.name = Self.pdfSelectionLayerName
                layer.zPosition = 49
                layer.actions = NoAnimation.actions
                pageView.layer.addSublayer(layer)
                return layer
            }()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            host.frame = pageView.bounds
            host.sublayers?.forEach { $0.removeFromSuperlayer() }
            for box in pdfText.boxes {
                let mark = CALayer()
                mark.actions = NoAnimation.actions
                mark.frame = CGRect(x: box.minX, y: box.minY, width: box.maxX - box.minX, height: box.maxY - box.minY)
                mark.backgroundColor = UIColor(red: 56 / 255, green: 120 / 255, blue: 1, alpha: 0.30).cgColor
                mark.compositingFilter = "multiplyBlendMode"
                host.addSublayer(mark)
            }
            CATransaction.commit()
        }
        placePdfCopyButton()
    }

    /// The Copy bar sits above the selection (below it near the page top), kept inside the view.
    func placePdfCopyButton() {
        guard pdfText.shown, !pdfText.boxes.isEmpty,
              scrollView.pageViews.indices.contains(pdfText.selectionPage) else {
            pdfCopyButton.isHidden = true
            return
        }
        let pageView = scrollView.pageViews[pdfText.selectionPage]
        let minX = pdfText.boxes.map(\.minX).min() ?? 0
        let minY = pdfText.boxes.map(\.minY).min() ?? 0
        let maxY = pdfText.boxes.map(\.maxY).max() ?? 0
        let top = pageView.convert(CGPoint(x: minX, y: minY), to: view)
        let bottom = pageView.convert(CGPoint(x: minX, y: maxY), to: view)
        let size = CGSize(width: 76, height: 40)
        let chromeTop = (toolbar.isHidden ? view.safeAreaInsets.top : toolbar.frame.maxY) + 8
        var y = top.y - size.height - 8
        if y < chromeTop { y = bottom.y + 8 }
        let x = min(max(8, top.x), view.bounds.width - size.width - 8)
        pdfCopyButton.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
        pdfCopyButton.isHidden = false
        view.bringSubviewToFront(pdfCopyButton)
    }

    // MARK: - Links

    func hasPdfLink(page: Int, x: Double, y: Double) -> Bool {
        guard let placement = pdfPlacement(page: page) else { return false }
        return pdfReader.link(placement, x: x, y: y) != nil
    }

    /// Jump to an internal link's page, or ask before opening a web address.
    func followPdfLink(page: Int, x: Double, y: Double) {
        guard let placement = pdfPlacement(page: page),
              let target = pdfReader.link(placement, x: x, y: y) else { return }
        switch target {
        case .page(let pdfPage):
            pdfText.lastLink = "page:\(pdfPage)"
            if let index = PdfOutline.modelPage(document.pages, pdfPage: pdfPage) {
                jumpToPage(index)
            }
        case .url(let url):
            pdfText.lastLink = url.absoluteString
            // A PDF is untrusted: only web and mail links leave the app, never custom app schemes.
            guard SelectPress.mayOpenOutside(url) else { break }
            let alert = UIAlertController(title: "Open this link?", message: url.absoluteString, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(UIAlertAction(title: "Open", style: .default) { _ in UIApplication.shared.open(url) })
            present(alert, animated: true)
        }
        publishDebug()
    }

    /// PDF links as link elements inside each mounted page view while Select is the tool: they follow
    /// zoom and scroll with no work, and VoiceOver can find and open them.
    func syncPdfLinks() {
        guard editorTool == .select else {
            removePdfLinks()
            return
        }
        pdfReader.load(url: rasterizer.pdfDocument?.url)
        for index in scrollView.mountedPageIndexes() where scrollView.pageViews.indices.contains(index) {
            let pageView = scrollView.pageViews[index]
            guard case .pdf(let pdfIndex, _, _) = pageView.page.background, pageView.linkedPdfPage != pdfIndex,
                  let placement = pdfReader.placement(for: pageView.page) else { continue }
            pageView.linkedPdfPage = pdfIndex
            for (number, link) in pdfReader.links(placement).enumerated() {
                let box = link.box
                let mark = PdfLinkMark(frame: CGRect(x: box.minX, y: box.minY, width: box.maxX - box.minX, height: box.maxY - box.minY))
                mark.isUserInteractionEnabled = false
                mark.backgroundColor = .clear
                mark.isAccessibilityElement = true
                mark.accessibilityTraits = .link
                mark.accessibilityLabel = link.url?.absoluteString ?? "Link in this document"
                mark.accessibilityIdentifier = "pdf-link-\(index + 1)-\(number)"
                mark.open = { [weak self] in
                    self?.followPdfLink(page: index, x: (box.minX + box.maxX) / 2, y: (box.minY + box.maxY) / 2)
                }
                pageView.addSubview(mark)
            }
        }
    }

    func removePdfLinks() {
        for pageView in scrollView.pageViews where pageView.linkedPdfPage != nil {
            pageView.linkedPdfPage = nil
            pageView.subviews.filter { $0 is PdfLinkMark }.forEach { $0.removeFromSuperview() }
        }
    }

    var pdfTextDebugFacts: [String: Any] {
        [
            "pdfSelection": pdfText.text,
            "pdfSelectionPage": pdfText.selectionPage,
            "pdfSelectionBoxes": pdfText.boxes.count,
            "pdfCopyShown": !pdfCopyButton.isHidden,
            "pdfCopied": pdfText.copied,
            "pdfLastLink": pdfText.lastLink,
        ]
    }
}
