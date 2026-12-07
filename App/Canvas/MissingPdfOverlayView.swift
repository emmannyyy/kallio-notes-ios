import UIKit
import UniformTypeIdentifiers
import XoppRender

/// Modal card shown over the editor when a notebook's PDF is missing or has a different page count.
/// Exact copy from `docs/NOTEBOOK_FLOWS.md`.
final class MissingPdfOverlayView: UIView, UIDropInteractionDelegate {
    enum Mode {
        case missing(name: String, error: String?)
        case wrongPages(expected: Int, actual: Int)
    }

    var onChoosePdf: (() -> Void)?
    var onContinueBlank: (() -> Void)?
    var onChooseAnother: (() -> Void)?
    var onUseAnyway: (() -> Void)?
    var onDropPdf: ((URL) -> Void)?
    /// Fired when the dialog appears or goes away, so the editor can block input behind it.
    var onVisibilityChanged: ((Bool) -> Void)?

    private let card = UIView()
    private let titleLabel = UILabel()
    private let bodyLabel = UILabel()
    private let errorLabel = UILabel()
    private let secondaryButton = UIButton(type: .system)
    private let primaryButton = UIButton(type: .system)
    private let buttonStack = UIStackView()
    private let buttonSpacer = UIView()
    private var mode: Mode?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.black.withAlphaComponent(0.38)
        isHidden = true
        accessibilityIdentifier = "missing-pdf-dialog"

        card.backgroundColor = .systemBackground
        card.layer.cornerRadius = 16
        card.layer.cornerCurve = .continuous
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.22
        card.layer.shadowRadius = 24
        card.layer.shadowOffset = CGSize(width: 0, height: 8)
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)

        titleLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.numberOfLines = 0

        bodyLabel.font = .systemFont(ofSize: 15)
        bodyLabel.textColor = .secondaryLabel
        bodyLabel.numberOfLines = 0

        errorLabel.font = .systemFont(ofSize: 14, weight: .medium)
        errorLabel.textColor = .systemRed
        errorLabel.numberOfLines = 0
        errorLabel.isHidden = true
        errorLabel.accessibilityIdentifier = "missing-pdf-error"

        var secondaryConfig = UIButton.Configuration.gray()
        secondaryConfig.cornerStyle = .medium
        // One line, so the button reports its real width and `layoutSubviews` can stack them.
        secondaryConfig.titleLineBreakMode = .byTruncatingTail
        secondaryConfig.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)
        secondaryButton.configuration = secondaryConfig
        secondaryButton.addTarget(self, action: #selector(secondaryTapped), for: .touchUpInside)

        var primaryConfig = UIButton.Configuration.filled()
        primaryConfig.cornerStyle = .medium
        primaryConfig.titleLineBreakMode = .byTruncatingTail
        primaryConfig.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)
        primaryButton.configuration = primaryConfig
        primaryButton.addTarget(self, action: #selector(primaryTapped), for: .touchUpInside)

        buttonStack.addArrangedSubview(secondaryButton)
        buttonStack.addArrangedSubview(primaryButton)
        buttonStack.axis = .horizontal
        buttonStack.spacing = 12
        buttonStack.alignment = .center
        buttonStack.distribution = .fill

        buttonSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [buttonSpacer, buttonStack])
        row.axis = .horizontal

        let stack = UIStackView(arrangedSubviews: [titleLabel, bodyLabel, errorLabel, row])
        stack.axis = .vertical
        stack.spacing = 14
        stack.setCustomSpacing(20, after: errorLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: centerXAnchor),
            card.centerYAnchor.constraint(equalTo: centerYAnchor),
            card.widthAnchor.constraint(lessThanOrEqualToConstant: 480),
            card.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            card.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -24),
        ])

        addInteraction(UIDropInteraction(delegate: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Side by side while both titles fit on one line; otherwise one above the other, full width.
    override func layoutSubviews() {
        let room = min(480, bounds.width - 48) - 48
        let needed = secondaryButton.intrinsicContentSize.width + 12 + primaryButton.intrinsicContentSize.width
        let stacked = bounds.width > 0 && needed > room
        if buttonSpacer.isHidden != stacked {
            buttonSpacer.isHidden = stacked
            buttonStack.axis = stacked ? .vertical : .horizontal
            buttonStack.alignment = stacked ? .fill : .center
        }
        super.layoutSubviews()
    }

    func show(_ next: Mode) {
        mode = next
        switch next {
        case .missing(let name, let error):
            accessibilityIdentifier = "missing-pdf-dialog"
            let baseFont = UIFont.systemFont(ofSize: 20, weight: .semibold)
            let italicDescriptor = baseFont.fontDescriptor.withSymbolicTraits([.traitItalic, .traitBold])
            let italicFont = italicDescriptor.map { UIFont(descriptor: $0, size: 20) } ?? baseFont
            let title = NSMutableAttributedString(
                string: "This notebook was written on ",
                attributes: [.font: baseFont, .foregroundColor: UIColor.label]
            )
            title.append(NSAttributedString(
                string: name,
                attributes: [.font: italicFont, .foregroundColor: UIColor.label]
            ))
            titleLabel.attributedText = title
            bodyLabel.text = "Your writing is here, but the PDF it was written on isn’t. Choose the PDF to put it back behind your writing, or drop it here."
            if let error, !error.isEmpty {
                errorLabel.text = error
                errorLabel.isHidden = false
            } else {
                errorLabel.text = nil
                errorLabel.isHidden = true
            }
            secondaryButton.setTitle("Continue on blank pages", for: .normal)
            secondaryButton.accessibilityIdentifier = "missing-pdf-continue"
            // The title above already names the file; VoiceOver still hears it on the button.
            primaryButton.setTitle("Choose PDF", for: .normal)
            primaryButton.accessibilityLabel = "Choose \(name)"
            primaryButton.accessibilityIdentifier = "missing-pdf-choose"
        case .wrongPages(let expected, let actual):
            accessibilityIdentifier = "wrong-pages-dialog"
            titleLabel.attributedText = nil
            titleLabel.text = "The page count doesn’t match"
            bodyLabel.text = PdfLookup.pageCountMismatchMessage(notebookPages: expected, pdfPages: actual)
            errorLabel.text = nil
            errorLabel.isHidden = true
            secondaryButton.setTitle("Choose another PDF", for: .normal)
            secondaryButton.accessibilityIdentifier = "wrong-pages-choose-another"
            primaryButton.setTitle("Use it anyway", for: .normal)
            primaryButton.accessibilityLabel = nil
            primaryButton.accessibilityIdentifier = "wrong-pages-use-anyway"
        }
        isHidden = false
        setNeedsLayout()
        superview?.bringSubviewToFront(self)
        onVisibilityChanged?(true)
    }

    func hide() {
        mode = nil
        let wasVisible = !isHidden
        isHidden = true
        if wasVisible { onVisibilityChanged?(false) }
    }

    @objc private func secondaryTapped() {
        switch mode {
        case .missing:
            onContinueBlank?()
        case .wrongPages:
            onChooseAnother?()
        case nil:
            break
        }
    }

    @objc private func primaryTapped() {
        switch mode {
        case .missing:
            onChoosePdf?()
        case .wrongPages:
            onUseAnyway?()
        case nil:
            break
        }
    }

    // MARK: - UIDropInteractionDelegate

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        session.hasItemsConforming(toTypeIdentifiers: [UTType.pdf.identifier, UTType.fileURL.identifier])
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        guard let item = session.items.first else { return }
        let provider = item.itemProvider
        if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) {
            provider.loadFileRepresentation(forTypeIdentifier: UTType.pdf.identifier) { [weak self] url, _ in
                guard let url else { return }
                let copy = Self.copyTemp(url)
                DispatchQueue.main.async {
                    if let copy { self?.onDropPdf?(copy) }
                }
            }
        } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { [weak self] obj, _ in
                let url = (obj as? URL) ?? (obj as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                guard let url, url.pathExtension.lowercased() == "pdf" else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                let copy = Self.copyTemp(url)
                if scoped { url.stopAccessingSecurityScopedResource() }
                DispatchQueue.main.async {
                    if let copy { self?.onDropPdf?(copy) }
                }
            }
        }
    }

    private static func copyTemp(_ source: URL) -> URL? {
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString.lowercased() + "-" + source.lastPathComponent)
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: source, to: dest)
            return dest
        } catch {
            return nil
        }
    }
}
