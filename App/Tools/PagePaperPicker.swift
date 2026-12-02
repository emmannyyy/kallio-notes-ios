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
        let title = UILabel()
        title.text = "Page paper"
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        title.textColor = BarChrome.ink
        title.frame = CGRect(x: 20, y: 20, width: 280, height: 28)
        view.addSubview(title)

        var y: CGFloat = 64
        y = row(templateStyles.map { ($0.capitalized, "paper-style-\($0)") }, y: y, width: 88, into: &styleButtons, action: #selector(styleTapped(_:)))
        y = row(templateColors.map { ($0.label, "paper-color-\($0.id)") }, y: y + 8, width: 120, into: &colorButtons, action: #selector(colorTapped(_:)))
        y = row(paperSizes.map { ($0.label, "paper-size-\($0.id)") }, y: y + 8, width: 88, into: &sizeButtons, action: #selector(sizeTapped(_:)))

        applyButton.frame = CGRect(x: 20, y: y + 16, width: 160, height: 44)
        applyButton.setTitle("Apply", for: .normal)
        applyButton.accessibilityIdentifier = "paper-apply"
        applyButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        applyButton.backgroundColor = BarChrome.accent
        applyButton.setTitleColor(.white, for: .normal)
        applyButton.layer.cornerRadius = 10
        applyButton.addTarget(self, action: #selector(applyTapped), for: .touchUpInside)
        view.addSubview(applyButton)
        preferredContentSize = CGSize(width: 420, height: applyButton.frame.maxY + 20)
        reflect()
    }

    private func row(_ items: [(String, String)], y start: CGFloat, width: CGFloat, into buttons: inout [UIButton], action: Selector) -> CGFloat {
        var x: CGFloat = 20
        var y = start
        for (index, item) in items.enumerated() {
            if x + width > 400 {
                x = 20
                y += 52
            }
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
            button.frame = CGRect(x: x, y: y, width: width, height: 44)
            view.addSubview(button)
            buttons.append(button)
            x += width + 8
        }
        return y + 52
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
