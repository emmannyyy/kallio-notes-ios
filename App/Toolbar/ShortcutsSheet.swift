import UIKit

/// KEY-06: the keyboard shortcuts cheatsheet (`?`, or File → Keyboard shortcuts).
/// Lists the editor's live key commands, so it never shows a binding that does not work.
final class ShortcutsSheet: UITableViewController {
    struct Row: Equatable {
        var title: String
        var keys: String
    }

    private let rows: [Row]

    init(commands: [UIKeyCommand] = EditorKeyCommands.commands()) {
        rows = Self.rows(from: commands)
        super.init(style: .insetGrouped)
        title = "Keyboard shortcuts"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// One row per action; keys that do the same thing share it ("S or V").
    static func rows(from commands: [UIKeyCommand]) -> [Row] {
        var order: [String] = []
        var keys: [String: [String]] = [:]
        for command in commands {
            guard let input = command.input, !command.title.hasPrefix("Test key") else { continue }
            let label = keyLabel(input: input, modifiers: command.modifierFlags)
            if keys[command.title] == nil {
                order.append(command.title)
                keys[command.title] = []
            }
            if keys[command.title]?.contains(label) == false {
                keys[command.title]?.append(label)
            }
        }
        return order.map { Row(title: $0, keys: (keys[$0] ?? []).joined(separator: " or ")) }
    }

    static func keyLabel(input: String, modifiers: UIKeyModifierFlags) -> String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.alternate) { text += "⌥" }
        if modifiers.contains(.shift), input != "?" { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        switch input {
        case UIKeyCommand.inputEscape: text += "Esc"
        case "\r": text += "Return"
        case "\t": text += "Tab"
        case "\u{8}", UIKeyCommand.inputDelete: text += "Delete"
        default: text += input.uppercased()
        }
        return text
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "shortcuts-sheet"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "row")
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done,
            primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) }
        )
        navigationItem.rightBarButtonItem?.accessibilityIdentifier = "shortcuts-done"
    }

    override var keyCommands: [UIKeyCommand]? {
        let close = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(close))
        close.wantsPriorityOverSystemBehavior = true
        return [close]
    }

    @objc private func close() {
        dismiss(animated: true)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        rows.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        let row = rows[indexPath.row]
        var content = UIListContentConfiguration.valueCell()
        content.text = row.title
        content.secondaryText = row.keys
        content.secondaryTextProperties.font = .monospacedSystemFont(ofSize: 15, weight: .medium)
        cell.contentConfiguration = content
        cell.selectionStyle = .none
        cell.accessibilityIdentifier = "shortcut-\(row.title)"
        cell.accessibilityLabel = "\(row.title), \(row.keys)"
        return cell
    }

    /// Wrapped in a navigation controller, as a form sheet.
    static func present(from host: UIViewController) {
        guard host.presentedViewController == nil else { return }
        let nav = UINavigationController(rootViewController: ShortcutsSheet())
        nav.modalPresentationStyle = .formSheet
        host.present(nav, animated: true)
    }
}
