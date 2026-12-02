import UIKit
import XoppCore
import XoppLatex
import XoppRender

/// Source, live preview, Insert or Update. A formula SwiftMath cannot draw shows the error and keeps the old image.
final class LatexDialog: UIView, UITextViewDelegate {
    var onInsert: ((String) -> Void)?
    var onCancel: (() -> Void)?
    var onDelete: (() -> Void)?

    private let dim = UIView()
    private let card = UIView()
    private let titleLabel = UILabel()
    private let source = UITextView()
    private let preview = UIImageView()
    private let errorLabel = UILabel()
    private let insertButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)
    private var updating = false
    private var inkColor = Rgba(r: 0, g: 0, b: 0)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        accessibilityIdentifier = "latex-dialog"
        dim.backgroundColor = UIColor(white: 0.08, alpha: 0.45)
        card.backgroundColor = .systemBackground
        card.layer.cornerRadius = 12
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        source.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
        source.accessibilityIdentifier = "latex-source"
        source.layer.borderWidth = 1
        source.layer.borderColor = UIColor.separator.cgColor
        source.layer.cornerRadius = 8
        source.autocapitalizationType = .none
        source.autocorrectionType = .no
        source.spellCheckingType = .no
        source.smartQuotesType = .no
        source.smartDashesType = .no
        source.delegate = self
        preview.contentMode = .scaleAspectFit
        preview.accessibilityIdentifier = "latex-preview"
        preview.backgroundColor = UIColor.secondarySystemBackground
        errorLabel.font = .systemFont(ofSize: 14)
        errorLabel.textColor = UIColor(red: 0.64, green: 0, blue: 0, alpha: 1)
        errorLabel.numberOfLines = 3
        errorLabel.accessibilityIdentifier = "latex-error"
        style(insertButton, "Insert formula", "latex-insert")
        style(cancelButton, "Cancel", "latex-cancel")
        style(deleteButton, "Delete", "latex-delete")
        insertButton.addTarget(self, action: #selector(insertTapped), for: .touchUpInside)
        cancelButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
        deleteButton.addTarget(self, action: #selector(deleteTapped), for: .touchUpInside)
        addSubview(dim)
        addSubview(card)
        for view in [titleLabel, source, preview, errorLabel, insertButton, cancelButton, deleteButton] {
            card.addSubview(view)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func present(source text: String, updating: Bool, color: Rgba = Rgba(r: 0, g: 0, b: 0)) {
        self.updating = updating
        self.inkColor = color
        titleLabel.text = updating ? "Edit formula" : "New formula"
        insertButton.setTitle(updating ? "Update formula" : "Insert formula", for: .normal)
        deleteButton.isHidden = !updating
        source.text = text
        isHidden = false
        refresh()
        source.becomeFirstResponder()
    }

    func close() {
        source.resignFirstResponder()
        isHidden = true
    }

    var sourceText: String { isHidden ? "" : (source.text ?? "") }
    var isOpen: Bool { !isHidden }

    override func layoutSubviews() {
        super.layoutSubviews()
        dim.frame = bounds
        let width = min(560, bounds.width - 24)
        let top = safeAreaInsets.top + 72
        card.frame = CGRect(x: (bounds.width - width) / 2, y: top, width: width, height: 300)
        titleLabel.frame = CGRect(x: 12, y: 12, width: width - 24, height: 24)
        source.frame = CGRect(x: 12, y: 44, width: width - 24, height: 72)
        preview.frame = CGRect(x: 12, y: 124, width: width - 24, height: 72)
        errorLabel.frame = CGRect(x: 12, y: 200, width: width - 24, height: 36)
        insertButton.frame = CGRect(x: 12, y: 248, width: 150, height: 40)
        cancelButton.frame = CGRect(x: 170, y: 248, width: 88, height: 40)
        deleteButton.frame = CGRect(x: 266, y: 248, width: 88, height: 40)
    }

    func textViewDidChange(_ textView: UITextView) {
        refresh()
    }

    private func refresh() {
        let text = source.text ?? ""
        switch LatexRenderer.render(text, color: inkColor) {
        case .failure(let message):
            preview.image = nil
            errorLabel.text = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : message
            insertButton.isEnabled = false
        case .image(let raster):
            if let provider = CGDataProvider(data: raster.png as CFData),
               let image = CGImage(
                   pngDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
               ) {
                preview.image = UIImage(cgImage: image)
            }
            errorLabel.text = nil
            insertButton.isEnabled = true
        }
    }

    @objc private func insertTapped() {
        let text = source.text ?? ""
        guard case .image = LatexRenderer.render(text, color: inkColor) else { return }
        onInsert?(text)
    }

    @objc private func cancelTapped() { onCancel?() }
    @objc private func deleteTapped() { onDelete?() }

    private func style(_ button: UIButton, _ title: String, _ identifier: String) {
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        button.accessibilityIdentifier = identifier
        button.accessibilityLabel = title
    }
}

/// Tap the page to insert a formula, or tap an existing one to edit its source.
final class LatexController: NSObject, UIGestureRecognizerDelegate {
    private(set) var isOpen = false
    var dialogSource: String { dialog.sourceText }

    private weak var canvas: CanvasViewController?
    private let dialog = LatexDialog()
    private let tap = UITapGestureRecognizer()
    private var page = 0
    private var layer = 0
    private var index: Int?
    private var x = 0.0
    private var y = 0.0

    func attach(_ canvas: CanvasViewController) {
        self.canvas = canvas
        canvas.view.addSubview(dialog)
        dialog.frame = canvas.view.bounds
        dialog.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dialog.onInsert = { [weak self] source in self?.commit(source) }
        dialog.onCancel = { [weak self] in self?.dismiss() }
        dialog.onDelete = { [weak self] in self?.remove() }
        tap.addTarget(self, action: #selector(tapped))
        tap.delegate = self
        tap.cancelsTouchesInView = false
        canvas.view.addGestureRecognizer(tap)
        tap.isEnabled = false
    }

    func setEnabled(_ on: Bool) {
        tap.isEnabled = on
        if !on { dismiss() }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let canvas, dialog.isHidden else { return false }
        let point = touch.location(in: canvas.view)
        guard let hit = canvas.view.hitTest(point, with: nil) else { return true }
        return !canvas.touchIsChrome(hit)
    }

    @objc private func tapped() {
        guard let canvas, dialog.isHidden else { return }
        let screen = tap.location(in: canvas.view)
        guard let pageView = canvas.pageView(atScreen: screen) else { return }
        let point = canvas.pagePointOnPage(screen, pageView)
        let pageModel = canvas.document.pages[pageView.index]
        let (layerModel, layerIndex) = editingLayer(pageModel)
        let zoom = max(Double(canvas.scrollView.zoomScale), 0.15)
        let hit = hitTest(layerModel.elements, Double(point.x), Double(point.y), measure: measureTextBox, slop: 10 / zoom)
        page = pageView.index
        layer = layerIndex
        if hit >= 0, case .image(let box) = layerModel.elements[hit], box.kind == ImageKind.teximage {
            index = hit
            x = box.legacy?.left ?? box.matrix?.x ?? Double(point.x)
            y = box.legacy?.top ?? box.matrix?.y ?? Double(point.y)
            show(source: box.latex ?? "", updating: true)
            return
        }
        index = nil
        x = Double(point.x)
        y = Double(point.y)
        show(source: "", updating: false)
    }

    private func show(source: String, updating: Bool) {
        guard let canvas else { return }
        isOpen = true
        canvas.view.bringSubviewToFront(dialog)
        dialog.present(source: source, updating: updating, color: canvas.formulaColor)
        canvas.publishDebug()
    }

    func dismiss() {
        isOpen = false
        dialog.close()
        canvas?.publishDebug()
    }

    private func commit(_ source: String) {
        guard let canvas, case .image(let raster) = LatexRenderer.render(source, color: canvas.formulaColor) else { return }
        let element = createTexImage(
            latex: source,
            left: x,
            top: y,
            cssWidth: raster.pointWidth,
            cssHeight: raster.pointHeight,
            pngWidth: Double(raster.pixelWidth),
            pngHeight: Double(raster.pixelHeight),
            png: raster.png
        )
        write(element, canvas: canvas)
        dismiss()
    }

    private func remove() {
        guard let canvas, index != nil else { return }
        write(nil, canvas: canvas)
        dismiss()
    }

    private func write(_ element: Element?, canvas: CanvasViewController) {
        do {
            let edit: Edit
            if let index {
                edit = try replaceElement(
                    canvas.document, pageIndex: page, layerIndex: layer, index: index, next: element
                )
            } else if let element {
                edit = try insertElements(
                    canvas.document, pageIndex: page, elements: [element], preferredLayer: layer
                )
            } else {
                return
            }
            canvas.coordinator.push([edit])
            canvas.cachedStrokeCounts = nil
            canvas.invalidatePageTiles(page)
            if canvas.scrollView.pageViews.indices.contains(page) {
                let indexes = Array(canvas.scrollView.pageViews[page].tiles.records.keys)
                _ = canvas.renderTilesNow(pageIndex: page, indexes: indexes)
            }
            canvas.markFrameDirty()
            canvas.sync(.settled)
        } catch {}
    }
}
