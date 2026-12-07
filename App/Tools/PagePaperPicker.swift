import UIKit
import XoppCore

/// PAG-08: change the current page's paper (style, colour) and size. Ink stays; one undo step.
/// Opened from File → Pages → Page paper… and the page sidebar's page menu.
final class PagePaperPicker: UIViewController {
    var onApply: ((_ style: String, _ color: String, _ size: (width: Double, height: Double)?) -> Void)?
    private var style: String
    private var color: String
    private var sizeId: String?
    private let currentSize: (width: Double, height: Double)
    private var styleButtons: [UIButton] = []
    private var colorButtons: [UIButton] = []
    private var sizeButtons: [UIButton] = []
    private let applyButton = UIButton(type: .system)
    private let scroll = UIScrollView()
    private let titleLabel = UILabel()

    init(style: String, color: String, width: Double, height: Double) {
        self.style = templateStyles.contains(style) ? style : "plain"
        self.color = color
        currentSize = (width, height)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = BarChrome.bar
        view.accessibilityIdentifier = "page-paper-picker"
        titleLabel.text = "Page paper"
        titleLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        titleLabel.textColor = BarChrome.ink
        view.addSubview(scroll)
        scroll.addSubview(titleLabel)

        styleButtons = row(templateStyles.map { ($0.capitalized, "paper-style-\($0)") }, action: #selector(styleTapped(_:)))
        colorButtons = row(templateColors.map { ($0.label, "paper-color-\($0.id)") }, action: #selector(colorTapped(_:)))
        sizeButtons = row(paperSizes.map { ($0.label, "paper-size-\($0.id)") }, action: #selector(sizeTapped(_:)))

        applyButton.setTitle("Apply", for: .normal)
        applyButton.accessibilityIdentifier = "paper-apply"
        applyButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        applyButton.backgroundColor = BarChrome.accent
        applyButton.setTitleColor(.white, for: .normal)
        applyButton.layer.cornerRadius = 10
        applyButton.addTarget(self, action: #selector(applyTapped), for: .touchUpInside)
        scroll.addSubview(applyButton)
        preferredContentSize = CGSize(width: 420, height: arrange(width: 420))
        reflect()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scroll.frame = view.bounds
        scroll.contentSize = CGSize(width: view.bounds.width, height: arrange(width: view.bounds.width))
    }

    /// Lays everything out for a sheet `width` wide and returns the height it takes.
    private func arrange(width sheet: CGFloat) -> CGFloat {
        let width = max(0, sheet - 40)
        titleLabel.frame = CGRect(x: 20, y: 20, width: width, height: 28)
        var y = PaperRows.place(styleButtons, itemWidth: 88, width: width, top: 64)
        y = PaperRows.place(colorButtons, itemWidth: 120, width: width, top: y + 16)
        y = PaperRows.place(sizeButtons, itemWidth: 88, width: width, top: y + 16)
        applyButton.frame = CGRect(x: 20, y: y + 24, width: 160, height: 44)
        return applyButton.frame.maxY + 20
    }

    private func row(_ items: [(String, String)], action: Selector) -> [UIButton] {
        items.enumerated().map { index, item in
            let button = UIButton(type: .system)
            button.setTitle(item.0, for: .normal)
            button.accessibilityLabel = item.0
            button.accessibilityIdentifier = item.1
            button.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
            button.setTitleColor(BarChrome.ink, for: .normal)
            button.tag = index
            button.layer.cornerRadius = 10
            button.layer.borderWidth = 1
            button.addTarget(self, action: action, for: .touchUpInside)
            scroll.addSubview(button)
            return button
        }
    }

    private func reflect() {
        func mark(_ button: UIButton, _ on: Bool) {
            button.backgroundColor = on ? BarChrome.accent.withAlphaComponent(0.22) : BarChrome.pressed
            button.layer.borderColor = (on ? BarChrome.accent : BarChrome.line).cgColor
            button.accessibilityTraits = on ? [.button, .selected] : .button
        }
        for (index, button) in styleButtons.enumerated() { mark(button, templateStyles[index] == style) }
        for (index, button) in colorButtons.enumerated() { mark(button, templateColors[index].id == color) }
        for (index, button) in sizeButtons.enumerated() {
            let entry = paperSizes[index]
            let on = sizeId == entry.id
                || (sizeId == nil && abs(entry.width - currentSize.width) < 0.5 && abs(entry.height - currentSize.height) < 0.5)
            mark(button, on)
        }
    }

    @objc private func styleTapped(_ sender: UIButton) {
        style = templateStyles[sender.tag]
        reflect()
    }

    @objc private func colorTapped(_ sender: UIButton) {
        color = templateColors[sender.tag].id
        reflect()
    }

    @objc private func sizeTapped(_ sender: UIButton) {
        sizeId = paperSizes[sender.tag].id
        reflect()
    }

    @objc private func applyTapped() {
        let size = paperSizes.first { $0.id == sizeId }.map { (width: $0.width, height: $0.height) }
        onApply?(style, color, size)
    }
}
