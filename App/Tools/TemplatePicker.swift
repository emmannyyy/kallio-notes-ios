import UIKit
import XoppCore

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
        let title = UILabel()
        title.text = "Add page"
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        title.textColor = BarChrome.ink
        view.addSubview(title)
        title.frame = CGRect(x: 20, y: 20, width: 280, height: 28)

        var x: CGFloat = 20
        var y: CGFloat = 64
        for (index, name) in templateStyles.enumerated() {
            let button = choice(name.capitalized, label: name.capitalized, tag: index, action: #selector(styleTapped(_:)))
            button.frame = CGRect(x: x, y: y, width: 88, height: 44)
            view.addSubview(button)
            styleButtons.append(button)
            x += 96
            if x > 320 {
                x = 20
                y += 52
            }
        }
        y += 60
        x = 20
        for (index, entry) in templateColors.enumerated() {
            let button = choice(entry.label, label: entry.label, tag: index, action: #selector(colorTapped(_:)))
            button.frame = CGRect(x: x, y: y, width: 120, height: 44)
            view.addSubview(button)
            colorButtons.append(button)
            x += 128
        }
        y += 60
        sameButton.frame = CGRect(x: 20, y: y, width: 240, height: 44)
        sameButton.setTitle("Same as this page", for: .normal)
        sameButton.accessibilityLabel = "Same as this page"
        sameButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
        sameButton.contentHorizontalAlignment = .left
        sameButton.addTarget(self, action: #selector(sameTapped), for: .touchUpInside)
        view.addSubview(sameButton)

        addButton.frame = CGRect(x: 20, y: y + 60, width: 160, height: 44)
        addButton.setTitle("Add page", for: .normal)
        addButton.accessibilityLabel = "Insert template"
        addButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        addButton.backgroundColor = BarChrome.accent
        addButton.setTitleColor(.white, for: .normal)
        addButton.layer.cornerRadius = 10
        addButton.addTarget(self, action: #selector(addTapped), for: .touchUpInside)
        view.addSubview(addButton)
        reflect()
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
