import UIKit
import XoppCore

/// The paper sheets' rows of equal buttons, wrapped to the sheet's width (Split View is 280 pt).
enum PaperRows {
    /// Places `buttons` from `top` with a 20 pt left margin and returns the bottom of the last row.
    static func place(_ buttons: [UIButton], itemWidth: CGFloat, width: CGFloat, top: CGFloat) -> CGFloat {
        let frames = wrapRows(
            widths: Array(repeating: itemWidth, count: buttons.count),
            height: 44,
            maxWidth: width,
            spacing: 8,
            rowSpacing: 8
        )
        for (button, frame) in zip(buttons, frames) { button.frame = frame.offsetBy(dx: 20, dy: top) }
        return top + boundingSize(frames).height
    }
}

/// Plain, lined, ruled, graph, and dotted, in white or yellow, plus the current page's paper.
/// The last choice is `xournal-page-template`.
final class TemplatePicker: UIViewController {
    static let prefKey = "xournal-page-template"

    var onInsert: ((PageTemplate) -> Void)?
    private var style = "lined"
    private var color = "white"
    private var same = true
    private var styleButtons: [UIButton] = []
    private var colorButtons: [UIButton] = []
    private let sameButton = UIButton(type: .system)
    private let addButton = UIButton(type: .system)
    private let scroll = UIScrollView()
    private let titleLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = BarChrome.bar
        view.accessibilityIdentifier = "template-picker"
        let stored = storedTemplate(UserDefaults.standard.string(forKey: Self.prefKey) ?? "")
        switch stored {
        case .same:
            same = true
        case .paper(let style, let color):
            same = false
            self.style = style
            self.color = color
        }
        titleLabel.text = "Add page"
        titleLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        titleLabel.textColor = BarChrome.ink
        view.addSubview(scroll)
        scroll.addSubview(titleLabel)

        for (index, name) in templateStyles.enumerated() {
            let button = choice(name.capitalized, label: name.capitalized, tag: index, action: #selector(styleTapped(_:)))
            scroll.addSubview(button)
            styleButtons.append(button)
        }
        for (index, entry) in templateColors.enumerated() {
            let button = choice(entry.label, label: entry.label, tag: index, action: #selector(colorTapped(_:)))
            scroll.addSubview(button)
            colorButtons.append(button)
        }
        sameButton.setTitle("Same as this page", for: .normal)
        sameButton.accessibilityLabel = "Same as this page"
        sameButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
        sameButton.addTarget(self, action: #selector(sameTapped), for: .touchUpInside)
        scroll.addSubview(sameButton)

        addButton.setTitle("Add page", for: .normal)
        addButton.accessibilityLabel = "Insert template"
        addButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        addButton.backgroundColor = BarChrome.accent
        addButton.setTitleColor(.white, for: .normal)
        addButton.layer.cornerRadius = 10
        addButton.addTarget(self, action: #selector(addTapped), for: .touchUpInside)
        scroll.addSubview(addButton)
        reflect()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scroll.frame = view.bounds
        let width = max(0, view.bounds.width - 40)
        titleLabel.frame = CGRect(x: 20, y: 20, width: width, height: 28)
        var y = PaperRows.place(styleButtons, itemWidth: 88, width: width, top: 64)
        y = PaperRows.place(colorButtons, itemWidth: 120, width: width, top: y + 16)
        sameButton.frame = CGRect(x: 20, y: y + 16, width: min(240, width), height: 44)
        addButton.frame = CGRect(x: 20, y: sameButton.frame.maxY + 16, width: 160, height: 44)
        scroll.contentSize = CGSize(width: view.bounds.width, height: addButton.frame.maxY + 20)
    }

    private func choice(_ title: String, label: String, tag: Int, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.accessibilityLabel = label
        button.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
        button.tag = tag
        button.layer.cornerRadius = 10
        button.layer.borderWidth = 1
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    private func reflect() {
        for (index, button) in styleButtons.enumerated() {
            let on = !same && templateStyles[index] == style
            button.backgroundColor = on ? BarChrome.accent.withAlphaComponent(0.22) : BarChrome.pressed
            button.layer.borderColor = (on ? BarChrome.accent : BarChrome.line).cgColor
        }
        for (index, button) in colorButtons.enumerated() {
            let on = !same && templateColors[index].id == color
            button.backgroundColor = on ? BarChrome.accent.withAlphaComponent(0.22) : BarChrome.pressed
            button.layer.borderColor = (on ? BarChrome.accent : BarChrome.line).cgColor
        }
        sameButton.backgroundColor = same ? BarChrome.accent.withAlphaComponent(0.22) : .clear
    }

    @objc private func styleTapped(_ sender: UIButton) {
        same = false
        style = templateStyles[sender.tag]
        reflect()
    }

    @objc private func colorTapped(_ sender: UIButton) {
        same = false
        color = templateColors[sender.tag].id
        reflect()
    }

    @objc private func sameTapped() {
        same = true
        reflect()
    }

    @objc private func addTapped() {
        let template: PageTemplate = same ? .same : .paper(style: style, color: color)
        UserDefaults.standard.set(templateKey(template), forKey: Self.prefKey)
        onInsert?(template)
    }
}
