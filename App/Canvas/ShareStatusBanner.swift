import UIKit

/// Status and error bar shown right under the editor toolbar during Share/Export/Print
/// (`docs/SHARING.md`, section 6).
final class ShareStatusBanner: UIView {
    var onDismissError: (() -> Void)?

    private let spinner = UIActivityIndicatorView(style: .medium)
    private let label = UILabel()
    private let okButton = UIButton(type: .system)
    private var showingError = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.shadowColor = UIColor(red: 20 / 255, green: 24 / 255, blue: 40 / 255, alpha: 1).cgColor
        layer.shadowOpacity = 0.14
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 4)
        isHidden = true

        spinner.hidesWhenStopped = true
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.numberOfLines = 0
        okButton.setTitle("OK", for: .normal)
        okButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        okButton.accessibilityIdentifier = "share-error-ok"
        okButton.addTarget(self, action: #selector(okTapped), for: .touchUpInside)

        addSubview(spinner)
        addSubview(label)
        addSubview(okButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func showProgress(_ text: String) {
        showingError = false
        backgroundColor = BarChrome.pop
        layer.borderColor = BarChrome.line.cgColor
        label.textColor = BarChrome.ink
        label.text = text
        label.accessibilityIdentifier = "share-status"
        accessibilityIdentifier = "share-status-banner"
        spinner.startAnimating()
        okButton.isHidden = true
        isHidden = false
        setNeedsLayout()
    }

    func showError(_ text: String) {
        showingError = true
        backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0x3b / 255, green: 0x1d / 255, blue: 0x22 / 255, alpha: 1)
                : UIColor(red: 0xfe / 255, green: 0xf2 / 255, blue: 0xf2 / 255, alpha: 1)
        }
        layer.borderColor = UIColor.systemRed.withAlphaComponent(0.4).cgColor
        label.textColor = UIColor.systemRed
        label.text = text
        label.accessibilityIdentifier = "share-error"
        accessibilityIdentifier = "share-error-banner"
        spinner.stopAnimating()
        okButton.isHidden = false
        isHidden = false
        setNeedsLayout()
    }

    func hide() {
        spinner.stopAnimating()
        isHidden = true
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let maxWidth = min(520, max(220, size.width - 32))
        let accessory: CGFloat = showingError ? 52 : 28
        let textMax = max(120, maxWidth - 28 - accessory)
        let textSize = label.sizeThatFits(CGSize(width: textMax, height: .greatestFiniteMagnitude))
        let width = min(maxWidth, ceil(textSize.width) + 28 + accessory)
        let height = max(44, ceil(textSize.height) + 20)
        return CGSize(width: width, height: height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if showingError {
            let buttonW: CGFloat = 44
            okButton.frame = CGRect(x: bounds.width - 10 - buttonW, y: (bounds.height - 44) / 2, width: buttonW, height: 44)
            label.frame = CGRect(x: 14, y: 8, width: max(40, okButton.frame.minX - 20), height: bounds.height - 16)
        } else {
            spinner.frame = CGRect(x: 12, y: (bounds.height - 20) / 2, width: 20, height: 20)
            label.frame = CGRect(x: 40, y: 8, width: max(40, bounds.width - 54), height: bounds.height - 16)
        }
    }

    @objc private func okTapped() {
        hide()
        onDismissError?()
    }
}
