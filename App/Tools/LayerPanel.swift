import UIKit
import XoppCore

/// The web layer list: top layer first, the active row filled, hide / rename / reorder / delete.
final class LayerPanel: UIView, UITextFieldDelegate {
    /// The page `reload` last showed. Every button passes this, not whatever page is centred now.
    private(set) var pageIndex = 0
    var onAdd: ((Int) -> Void)?
    var onSelect: ((Int, Int) -> Void)?
    var onRename: ((Int, Int, String) -> Void)?
    var onToggle: ((Int, Int) -> Void)?
    var onMove: ((Int, Int, Int) -> Void)?
    var onAskDelete: ((Int, Int) -> Void)?

    private let scroll = UIScrollView()
    private let addButton = UIButton(type: .system)
    private var rows: [UIView] = []
    private var renaming: Int?
    private var draft = ""
    private var page: Page?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = BarChrome.bar
        layer.cornerRadius = 14
        layer.borderWidth = 1
        layer.borderColor = BarChrome.line.cgColor
        accessibilityIdentifier = "layer-panel"
        isHidden = true

        addButton.setTitle("Add layer", for: .normal)
        addButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        addButton.accessibilityLabel = "Add layer"
        addButton.addTarget(self, action: #selector(addTapped), for: .touchUpInside)
        addSubview(addButton)
        addSubview(scroll)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func reload(_ page: Page, index: Int? = nil) {
        if let index { pageIndex = index }
        self.page = page
        rows.forEach { $0.removeFromSuperview() }
        rows.removeAll()
        let count = page.layers.count
        let active = activeIndex(page)
        for index in stride(from: count - 1, through: 0, by: -1) {
            let row = rowView(index: index, layer: page.layers[index], active: index == active, count: count)
            rows.append(row)
            scroll.addSubview(row)
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        addButton.frame = CGRect(x: 8, y: 8, width: bounds.width - 16, height: 44)
        scroll.frame = CGRect(x: 0, y: 56, width: bounds.width, height: max(0, bounds.height - 60))
        let width = scroll.bounds.width
        // Narrow (Split View): the name gets its own line above the five buttons.
        let stacked = width < 340
        let rowHeight: CGFloat = stacked ? 88 : 44
        var y: CGFloat = 4
        for row in rows {
            row.frame = CGRect(x: 4, y: y, width: max(0, width - 8), height: rowHeight)
            layout(row: row, stacked: stacked)
            y += rowHeight + 4
        }
        scroll.contentSize = CGSize(width: width, height: y)
    }

    private func layout(row: UIView, stacked: Bool) {
        let chips = row.subviews.dropFirst()
        if stacked {
            row.subviews.first?.frame = CGRect(x: 0, y: 0, width: row.bounds.width, height: 44)
            let width = row.bounds.width / CGFloat(max(chips.count, 1))
            for (index, chip) in chips.enumerated() {
                chip.frame = CGRect(x: CGFloat(index) * width, y: 44, width: width, height: 44)
            }
            return
        }
        let chipWidth: CGFloat = 52
        let chipsWidth = CGFloat(chips.count) * chipWidth
        let nameWidth = max(44, row.bounds.width - chipsWidth - 4)
        row.subviews.first?.frame = CGRect(x: 0, y: 0, width: nameWidth, height: 44)
        var x = nameWidth + 4
        for chip in chips {
            chip.frame = CGRect(x: x, y: 0, width: chipWidth - 2, height: 44)
            x += chipWidth
        }
    }

    private func rowView(index: Int, layer: Layer, active: Bool, count: Int) -> UIView {
        let number = index + 1
        let row = UIView()
        row.accessibilityIdentifier = "layer-row-\(number)"
        if renaming == index {
            let field = UITextField()
            field.text = draft
            field.font = .systemFont(ofSize: 16)
            field.backgroundColor = BarChrome.pressed
            field.layer.cornerRadius = 8
            field.accessibilityLabel = "Layer name"
            field.returnKeyType = .done
            field.delegate = self
            field.tag = index
            row.addSubview(field)
            DispatchQueue.main.async { field.becomeFirstResponder() }
        } else {
            let name = UIButton(type: .system)
            let title = layer.name ?? "Layer \(number)"
            // Padded, so the name does not touch the edge of the active row's fill.
            var config = UIButton.Configuration.plain()
            config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 6)
            config.titleLineBreakMode = .byTruncatingTail
            config.attributedTitle = AttributedString(title, attributes: AttributeContainer([
                .font: UIFont.systemFont(ofSize: 16, weight: active ? .semibold : .regular),
            ]))
            name.configuration = config
            name.contentHorizontalAlignment = .leading
            name.accessibilityLabel = title
            name.accessibilityIdentifier = "layer-name-\(number)"
            name.tag = index
            if active {
                name.backgroundColor = BarChrome.accent.withAlphaComponent(0.22)
                name.layer.cornerRadius = 8
            }
            name.addTarget(self, action: #selector(selectTapped(_:)), for: .touchUpInside)
            row.addSubview(name)
        }
        let hidden = !layer.visible
        row.addSubview(chip(hidden ? "Show" : "Hide", label: hidden ? "Show layer \(number)" : "Hide layer \(number)", index: index, action: #selector(toggleTapped(_:)), enabled: true))
        row.addSubview(chip("Rename", label: "Rename layer \(number)", index: index, action: #selector(renameTapped(_:)), enabled: true))
        row.addSubview(chip("Up", label: "Move layer \(number) up", index: index, action: #selector(upTapped(_:)), enabled: index < count - 1))
        row.addSubview(chip("Down", label: "Move layer \(number) down", index: index, action: #selector(downTapped(_:)), enabled: index > 0))
        row.addSubview(chip("Delete", label: "Delete layer \(number)", index: index, action: #selector(deleteTapped(_:)), enabled: count > 1))
        return row
    }

    private func chip(_ title: String, label: String, index: Int, action: Selector, enabled: Bool) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        button.accessibilityLabel = label
        button.tag = index
        button.isEnabled = enabled
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    private func activeIndex(_ page: Page) -> Int {
        let fallback = unchosenLayerIndex(page)
        let index = page.activeLayer ?? fallback
        if index < 0 || index >= page.layers.count { return fallback }
        return index
    }

    @objc private func addTapped() { onAdd?(pageIndex) }
    @objc private func selectTapped(_ sender: UIButton) { onSelect?(pageIndex, sender.tag) }
    @objc private func toggleTapped(_ sender: UIButton) { onToggle?(pageIndex, sender.tag) }
    @objc private func upTapped(_ sender: UIButton) { onMove?(pageIndex, sender.tag, sender.tag + 1) }
    @objc private func downTapped(_ sender: UIButton) { onMove?(pageIndex, sender.tag, sender.tag - 1) }
    @objc private func deleteTapped(_ sender: UIButton) { onAskDelete?(pageIndex, sender.tag) }

    @objc private func renameTapped(_ sender: UIButton) {
        let index = sender.tag
        draft = page?.layers.indices.contains(index) == true ? (page?.layers[index].name ?? "") : ""
        renaming = index
        if let page { reload(page) }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        commitRename(textField)
        return false
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        if renaming == textField.tag { commitRename(textField) }
    }

    private func commitRename(_ field: UITextField) {
        let index = field.tag
        guard renaming == index else { return }
        renaming = nil
        let name = field.text ?? ""
        onRename?(pageIndex, index, name)
    }
}
