import UIKit
import XoppCore
import XoppLatex
import XoppRender

/// The formula editor: source, a large live preview on white paper, then Insert or Update.
/// A formula SwiftMath cannot draw shows why, and keeps the last good preview dimmed.
final class LatexDialog: UIView, UITextViewDelegate {
    var onInsert: ((String) -> Void)?
    var onCancel: (() -> Void)?
    var onDelete: (() -> Void)?

    static let placeholderExample = "\\frac{a}{b} = \\sqrt{x^2 + 1}"
    static let emptyHint = "Type a formula to see it here"
    /// The preview never enlarges a formula past this multiple of its size on the page.
    static let maxPreviewZoom: CGFloat = 2

    private static let danger = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0xff / 255, green: 0x6b / 255, blue: 0x6b / 255, alpha: 1)
            : UIColor(red: 0xc4 / 255, green: 0x37 / 255, blue: 0x37 / 255, alpha: 1)
    }

    private let dim = UIView()
    private let card = UIView()
    private let body = UIScrollView()
    private let stack = UIStackView()
    private let titleLabel = UILabel()
    private let source = UITextView()
    private let placeholder = UILabel()
    private let paper = SizeReportingView()
    private let previewScroll = UIScrollView()
    private let preview = UIImageView()
    private let hintLabel = UILabel()
    private let errorLabel = UILabel()
    private let buttonRow = UIStackView()
    private let buttonSpacer = UIView()
    private let footer = SizeReportingView()
    private let insertButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)
    /// Editor and preview: one above the other, or side by side when the keyboard leaves little height.
    private let work = UIStackView()
    private let sourceCaption = UILabel()
    private let previewCaption = UILabel()
    private var sourceHeight: NSLayoutConstraint!
    private var cardWidth: NSLayoutConstraint!
    private var paperLeast: NSLayoutConstraint!
    private var paperRoomy: NSLayoutConstraint!
    /// Invisible; spans from the top safe area to the keyboard, so its height is the room there is.
    private let room = SizeReportingView()
    private var compact = false
    private var sideBySide = false
    private var inkColor = Rgba(r: 0, g: 0, b: 0)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        accessibilityIdentifier = "latex-dialog"
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func present(source text: String, updating: Bool, color: Rgba = Rgba(r: 0, g: 0, b: 0)) {
        inkColor = color
        titleLabel.text = updating ? "Edit formula" : "New formula"
        setTitle(insertButton, updating ? "Update" : "Insert")
        deleteButton.isHidden = !updating
        preview.image = nil
        source.text = text
        isHidden = false
        layoutIfNeeded()
        adapt()
        layoutIfNeeded()
        fitButtons()
        sizeSource()
        refresh()
        body.contentOffset = .zero
        source.becomeFirstResponder()
    }

    func close() {
        source.resignFirstResponder()
        isHidden = true
    }

    var sourceText: String { isHidden ? "" : (source.text ?? "") }
    var isOpen: Bool { !isHidden }

    /// With a landscape keyboard up there is room for about 300 points: drop the captions,
    /// shorten the preview and, if the window is wide, put it beside the editor.
    private func adapt() {
        let height = room.bounds.height
        guard height > 0 else { return }
        let nowCompact = height < 460
        let nowSide = nowCompact && bounds.width >= 700
        guard nowCompact != compact || nowSide != sideBySide else { return }
        compact = nowCompact
        sideBySide = nowSide
        sourceCaption.isHidden = nowCompact
        previewCaption.isHidden = nowCompact
        work.axis = nowSide ? .horizontal : .vertical
        work.distribution = nowSide ? .fillEqually : .fill
        work.alignment = nowSide ? .top : .fill
        work.spacing = nowCompact ? 8 : 12
        cardWidth.constant = nowSide ? 860 : 560
        paperLeast.constant = nowCompact ? (nowSide ? 120 : 90) : 120
        paperRoomy.constant = nowCompact ? paperLeast.constant : 150
        sizeSource()
        setNeedsLayout()
    }

    func textViewDidChange(_ textView: UITextView) {
        sizeSource()
        refresh()
    }

    // MARK: Building

    private func build() {
        dim.backgroundColor = UIColor(white: 0.08, alpha: 0.45)
        card.backgroundColor = BarChrome.pop
        card.layer.cornerRadius = 14
        card.layer.borderWidth = 1
        card.maximumContentSizeCategory = .accessibilityMedium

        titleLabel.font = scaled(17, .semibold)
        titleLabel.textColor = BarChrome.ink
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.accessibilityTraits = .header

        source.font = UIFontMetrics(forTextStyle: .body)
            .scaledFont(for: .monospacedSystemFont(ofSize: 16, weight: .regular))
        source.adjustsFontForContentSizeCategory = true
        source.textColor = BarChrome.ink
        source.backgroundColor = .clear
        source.textContainerInset = UIEdgeInsets(top: 10, left: 6, bottom: 10, right: 6)
        source.accessibilityIdentifier = "latex-source"
        source.accessibilityLabel = "Formula"
        source.layer.borderWidth = 1
        source.layer.cornerRadius = 8
        source.autocapitalizationType = .none
        source.autocorrectionType = .no
        source.spellCheckingType = .no
        source.smartQuotesType = .no
        source.smartDashesType = .no
        source.smartInsertDeleteType = .no
        source.keyboardType = .asciiCapable
        source.delegate = self

        placeholder.text = Self.placeholderExample
        placeholder.font = source.font
        placeholder.adjustsFontForContentSizeCategory = true
        placeholder.textColor = BarChrome.muted.withAlphaComponent(0.55)
        placeholder.lineBreakMode = .byTruncatingTail
        placeholder.isAccessibilityElement = false
        source.addSubview(placeholder)

        // Paper stays white in both themes, so black ink shows.
        paper.backgroundColor = .white
        paper.layer.cornerRadius = 8
        paper.layer.borderWidth = 1
        paper.clipsToBounds = true
        // Rotation, Split View and the keyboard change the preview's room and the field's width.
        // Deferred: changing constraints in the middle of a layout pass leaves stale frames.
        paper.onResize = { [weak self] in
            DispatchQueue.main.async {
                guard let self, !self.isHidden else { return }
                self.sizeSource()
                self.refresh()
            }
        }
        previewScroll.showsHorizontalScrollIndicator = true
        previewScroll.alwaysBounceVertical = false
        previewScroll.contentInsetAdjustmentBehavior = .never
        preview.contentMode = .scaleToFill
        preview.isAccessibilityElement = true
        preview.accessibilityLabel = "Formula preview"
        preview.accessibilityIdentifier = "latex-preview"
        previewScroll.addSubview(preview)
        hintLabel.text = Self.emptyHint
        hintLabel.font = .preferredFont(forTextStyle: .subheadline)
        hintLabel.adjustsFontForContentSizeCategory = true
        hintLabel.textColor = UIColor(red: 0x6b / 255, green: 0x72 / 255, blue: 0x85 / 255, alpha: 1)
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0
        for view in [previewScroll, hintLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            paper.addSubview(view)
        }

        errorLabel.font = .preferredFont(forTextStyle: .footnote)
        errorLabel.adjustsFontForContentSizeCategory = true
        errorLabel.textColor = Self.danger
        errorLabel.numberOfLines = 3
        errorLabel.isHidden = true
        // The preview gives up height before the reason is cut off.
        errorLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        errorLabel.accessibilityIdentifier = "latex-error"

        stack.axis = .vertical
        stack.spacing = 6
        caption(sourceCaption, "Formula")
        caption(previewCaption, "Preview")
        work.axis = .vertical
        work.spacing = 12
        for (label, view) in [(sourceCaption, source as UIView), (previewCaption, paper as UIView)] {
            let column = UIStackView(arrangedSubviews: [label, view])
            column.axis = .vertical
            column.spacing = 6
            work.addArrangedSubview(column)
        }
        stack.addArrangedSubview(titleLabel)
        stack.addArrangedSubview(work)
        stack.setCustomSpacing(10, after: titleLabel)

        configure(deleteButton, "Delete", "latex-delete", style: .plain(), colour: Self.danger)
        configure(cancelButton, "Cancel", "latex-cancel", style: .gray(), colour: BarChrome.ink)
        var primary = UIButton.Configuration.filled()
        primary.baseBackgroundColor = BarChrome.accent
        configure(insertButton, "Insert", "latex-insert", style: primary, colour: BarChrome.onAccent)
        insertButton.addTarget(self, action: #selector(insertTapped), for: .touchUpInside)
        cancelButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
        deleteButton.addTarget(self, action: #selector(deleteTapped), for: .touchUpInside)
        buttonSpacer.setContentHuggingPriority(.init(1), for: .horizontal)
        buttonRow.axis = .horizontal
        buttonRow.spacing = 8
        for view in [deleteButton, buttonSpacer, cancelButton, insertButton] {
            buttonRow.addArrangedSubview(view)
        }
        buttonRow.setCustomSpacing(0, after: buttonSpacer)
        footer.onResize = { [weak self] in
            DispatchQueue.main.async { self?.fitButtons() }
        }

        room.isUserInteractionEnabled = false
        room.onResize = { [weak self] in
            DispatchQueue.main.async { self?.adapt() }
        }
        room.translatesAutoresizingMaskIntoConstraints = false
        addSubview(room)
        addSubview(dim)
        addSubview(card)
        // The error and the buttons stay put; only what is above them scrolls.
        let rows = UIStackView(arrangedSubviews: [errorLabel, buttonRow])
        rows.axis = .vertical
        rows.spacing = 8
        rows.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(rows)
        NSLayoutConstraint.activate([
            rows.topAnchor.constraint(equalTo: footer.topAnchor),
            rows.bottomAnchor.constraint(equalTo: footer.bottomAnchor),
            rows.leadingAnchor.constraint(equalTo: footer.leadingAnchor),
            rows.trailingAnchor.constraint(equalTo: footer.trailingAnchor),
        ])
        card.addSubview(body)
        card.addSubview(footer)
        body.addSubview(stack)
        for view in [dim, card, body, stack, footer] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        constrain()
        applyBorders()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: LatexDialog, _) in
            view.applyBorders()
        }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: LatexDialog, _) in
            view.setNeedsLayout()
        }
    }

    private func constrain() {
        sourceHeight = source.heightAnchor.constraint(equalToConstant: 80)
        sourceHeight.priority = .init(999)

        cardWidth = card.widthAnchor.constraint(equalToConstant: 560)
        cardWidth.priority = .defaultHigh
        let preferredTop = card.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 72)
        preferredTop.priority = .init(500)
        // The body is as tall as its content until the keyboard leaves less room; then it scrolls.
        let fullBody = body.heightAnchor.constraint(equalTo: stack.heightAnchor)
        fullBody.priority = .init(700)
        paperRoomy = paper.heightAnchor.constraint(equalToConstant: 150)
        paperRoomy.priority = .init(600)
        paperLeast = paper.heightAnchor.constraint(greaterThanOrEqualToConstant: 120)
        paperLeast.priority = .init(999)

        NSLayoutConstraint.activate([
            room.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            room.bottomAnchor.constraint(equalTo: keyboardLayoutGuide.topAnchor),
            room.leadingAnchor.constraint(equalTo: leadingAnchor),
            room.trailingAnchor.constraint(equalTo: trailingAnchor),

            dim.topAnchor.constraint(equalTo: topAnchor),
            dim.bottomAnchor.constraint(equalTo: bottomAnchor),
            dim.leadingAnchor.constraint(equalTo: leadingAnchor),
            dim.trailingAnchor.constraint(equalTo: trailingAnchor),

            card.centerXAnchor.constraint(equalTo: centerXAnchor),
            cardWidth,
            card.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -32),
            preferredTop,
            card.topAnchor.constraint(greaterThanOrEqualTo: safeAreaLayoutGuide.topAnchor, constant: 8),
            card.bottomAnchor.constraint(lessThanOrEqualTo: keyboardLayoutGuide.topAnchor, constant: -8),

            body.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            body.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            body.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            fullBody,

            stack.topAnchor.constraint(equalTo: body.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: body.contentLayoutGuide.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: body.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: body.contentLayoutGuide.trailingAnchor),
            stack.widthAnchor.constraint(equalTo: body.frameLayoutGuide.widthAnchor),

            sourceHeight,
            paperRoomy,
            paperLeast,

            previewScroll.topAnchor.constraint(equalTo: paper.topAnchor),
            previewScroll.bottomAnchor.constraint(equalTo: paper.bottomAnchor),
            previewScroll.leadingAnchor.constraint(equalTo: paper.leadingAnchor),
            previewScroll.trailingAnchor.constraint(equalTo: paper.trailingAnchor),
            hintLabel.centerYAnchor.constraint(equalTo: paper.centerYAnchor),
            hintLabel.leadingAnchor.constraint(equalTo: paper.leadingAnchor, constant: 12),
            hintLabel.trailingAnchor.constraint(equalTo: paper.trailingAnchor, constant: -12),

            footer.topAnchor.constraint(equalTo: body.bottomAnchor, constant: 8),
            footer.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            footer.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            footer.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
        ])
    }

    private func caption(_ label: UILabel, _ text: String) {
        label.text = text
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = BarChrome.muted
    }

    private func scaled(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: size, weight: weight))
    }

    private func configure(
        _ button: UIButton, _ title: String, _ identifier: String,
        style: UIButton.Configuration, colour: UIColor
    ) {
        var configuration = style
        configuration.baseForegroundColor = colour
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        configuration.titleLineBreakMode = .byTruncatingTail
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFontMetrics(forTextStyle: .body)
                .scaledFont(for: .systemFont(ofSize: 16, weight: .semibold), maximumPointSize: 22)
            return outgoing
        }
        button.configuration = configuration
        button.accessibilityIdentifier = identifier
        setTitle(button, title)
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    }

    /// Side by side when the three titles fit in full, stacked (narrow window, large text) when not.
    private func fitButtons() {
        let shown = [deleteButton, cancelButton, insertButton].filter { !$0.isHidden }
        let needed = shown.reduce(CGFloat(0)) { $0 + $1.intrinsicContentSize.width }
            + CGFloat(shown.count - 1) * buttonRow.spacing
        let stacked = footer.bounds.width > 1 && needed > footer.bounds.width
        buttonSpacer.isHidden = stacked
        buttonRow.axis = stacked ? .vertical : .horizontal
    }

    private func setTitle(_ button: UIButton, _ title: String) {
        button.configuration?.title = title
        button.accessibilityLabel = title
    }

    /// Layer colours do not follow the theme by themselves.
    private func applyBorders() {
        let line = BarChrome.line.resolvedColor(with: traitCollection).cgColor
        card.layer.borderColor = line
        source.layer.borderColor = line
        paper.layer.borderColor = line
    }

    // MARK: Updating

    /// At least three lines (two when a narrow window is short of height), growing to six,
    /// then the field scrolls.
    private func sizeSource() {
        guard source.bounds.width > 1, let font = source.font else { return }
        let inset = source.textContainerInset
        let padding = inset.top + inset.bottom
        let fits = source.sizeThatFits(CGSize(width: source.bounds.width, height: .greatestFiniteMagnitude)).height
        let least = (font.lineHeight * (compact && !sideBySide ? 2 : 3) + padding).rounded(.up)
        let most = compact ? least + (sideBySide ? 40 : 0) : (font.lineHeight * 6 + padding).rounded(.up)
        let height = min(max(fits, least), most)
        if abs(sourceHeight.constant - height) > 0.5 {
            sourceHeight.constant = height
        }
        placeholder.isHidden = !source.text.isEmpty
        let x = inset.left + source.textContainer.lineFragmentPadding
        placeholder.frame = CGRect(
            x: x, y: inset.top, width: max(0, source.bounds.width - x - inset.right), height: font.lineHeight
        )
    }

    private func refresh() {
        let text = source.text ?? ""
        placeholder.isHidden = !text.isEmpty
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            preview.image = nil
            preview.isHidden = true
            hintLabel.isHidden = false
            showError(nil)
            insertButton.isEnabled = false
            return
        }
        hintLabel.isHidden = true
        switch LatexRenderer.layout(text, color: inkColor) {
        case .failure(let message):
            fail(message)
        case .layout(let formula):
            if show(formula, text: text) {
                showError(nil)
                insertButton.isEnabled = true
            }
        }
    }

    private func fail(_ message: String) {
        preview.alpha = 0.25
        preview.isHidden = preview.image == nil
        showError("Can't read this formula: \(message)")
        insertButton.isEnabled = false
    }

    /// One label with the warning sign in the text, so it wraps like any other line.
    private func showError(_ message: String?) {
        if let message {
            let sign = NSTextAttachment()
            sign.image = UIImage(
                systemName: "exclamationmark.triangle.fill",
                withConfiguration: UIImage.SymbolConfiguration(font: errorLabel.font)
            )?.withTintColor(Self.danger, renderingMode: .alwaysOriginal)
            let text = NSMutableAttributedString(attachment: sign)
            text.append(NSAttributedString(string: " " + message))
            text.addAttributes(
                [.font: errorLabel.font as Any, .foregroundColor: Self.danger],
                range: NSRange(location: 0, length: text.length)
            )
            errorLabel.attributedText = text
            errorLabel.accessibilityLabel = message
        } else {
            errorLabel.attributedText = nil
            errorLabel.accessibilityLabel = nil
        }
        // A stack view miscounts if a view is hidden twice, so only change it.
        if errorLabel.isHidden != (message == nil) {
            errorLabel.isHidden = message == nil
        }
    }

    /// Draws the formula at exactly the pixels it will cover on this screen.
    private func show(_ formula: LatexLayout, text: String) -> Bool {
        let box = LatexRenderer.pageBox(formula)
        let room = paper.bounds.insetBy(dx: 12, dy: 12).size
        let width = CGFloat(box.width)
        let height = CGFloat(box.height)
        let zoom = Self.previewZoom(formula: CGSize(width: width, height: height), room: room)
        let screen = max(1, traitCollection.displayScale)
        guard case .image(let raster) = LatexRenderer.render(text, color: inkColor, scale: Double(zoom * screen)),
              let image = UIImage(data: raster.png, scale: screen) else {
            fail("It is too big to draw")
            return false
        }
        preview.image = image
        preview.alpha = 1
        preview.isHidden = false
        // Centred when it fits; a very wide or tall formula scrolls from its start.
        let area = paper.bounds.size
        let size = image.size
        let content = CGSize(width: max(area.width, size.width + 24), height: max(area.height, size.height + 24))
        previewScroll.contentSize = content
        preview.frame = CGRect(
            x: ((content.width - size.width) / 2 * screen).rounded() / screen,
            y: ((content.height - size.height) / 2 * screen).rounded() / screen,
            width: size.width,
            height: size.height
        )
        previewScroll.contentOffset = .zero
        return true
    }

    /// Fit the room, at most twice the page size. A very wide formula stays at its page size and
    /// scrolls sideways; a very tall one stops shrinking at half size.
    static func previewZoom(formula: CGSize, room: CGSize) -> CGFloat {
        guard formula.width > 0, formula.height > 0, room.width > 0, room.height > 0 else { return 1 }
        let tall = max(0.5, room.height / formula.height)
        let wide = room.width / formula.width
        return min(maxPreviewZoom, tall, max(wide, 1))
    }

    // MARK: Actions

    @objc private func insertTapped() {
        let text = source.text ?? ""
        guard case .image = LatexRenderer.render(text, color: inkColor) else { return }
        onInsert?(text)
    }

    @objc private func cancelTapped() { onCancel?() }
    @objc private func deleteTapped() { onDelete?() }
}

/// Tells its owner when Auto Layout gave it a new size.
private final class SizeReportingView: UIView {
    var onResize: (() -> Void)?
    private var reported = CGSize.zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != reported else { return }
        reported = bounds.size
        onResize?()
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
        #if DEBUG || XW_TEST_HOOKS
        LatexDemo.start(canvas) { [weak self] source, updating in
            self?.show(source: source, updating: updating)
        }
        #endif
    }

    func setEnabled(_ on: Bool) {
        tap.isEnabled = on
        if !on { dismiss() }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let canvas, dialog.isHidden, canvas.ribbons.claims(touch) == nil else { return false }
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

    /// The canvas raises its toolbar on every layout; an open editor stays above it.
    func keepOnTop() {
        guard !dialog.isHidden else { return }
        canvas?.view.bringSubviewToFront(dialog)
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
