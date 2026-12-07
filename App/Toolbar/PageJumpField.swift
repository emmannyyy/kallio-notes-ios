import UIKit

/// "3 / 12". Tap the number, type a page, press Return.
final class PageJumpField: UIView, UITextFieldDelegate {
    var onGo: ((Int) -> Void)?
    var onEndEditing: (() -> Void)?
    private let field = UITextField()
    private let countLabel = UILabel()
    private var page = 1
    private var count = 1
    private var committing = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        field.font = .monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        field.textColor = BarChrome.ink
        field.textAlignment = .center
        field.keyboardType = .numberPad
        field.returnKeyType = .go
        field.delegate = self
        field.accessibilityLabel = "Go to page"
        field.backgroundColor = BarChrome.pressed
        field.layer.cornerRadius = 8
        field.clipsToBounds = true
        countLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        countLabel.textColor = BarChrome.muted
        // The toolbar chip is the editor's one page number (UI_SPEC §5, #70): it carries the
        // page indicator's identity, read as "3 / 12".
        countLabel.accessibilityIdentifier = "page-indicator"
        accessibilityIdentifier = "page-jump"
        addSubview(field)
        addSubview(countLabel)
        let done = UIToolbar(frame: CGRect(x: 0, y: 0, width: 200, height: 44))
        let flex = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let commit = UIBarButtonItem(title: "Go", style: .done, target: self, action: #selector(commit))
        commit.accessibilityLabel = "Go to page"
        done.items = [flex, commit]
        field.inputAccessoryView = done
        show(page: 1, count: 1)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(page: Int, count: Int) {
        self.page = page
        self.count = max(1, count)
        if !field.isFirstResponder {
            field.text = "\(page)"
        }
        countLabel.text = "/ \(self.count)"
        countLabel.accessibilityLabel = "\(page) / \(self.count)"
    }

    /// The page box is 36 × 32 pt: touches around it still reach it.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        snappingToControl(point, hit: super.hitTest(point, with: event))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let box = CGRect(x: 0, y: (bounds.height - 32) / 2, width: 36, height: 32)
        field.frame = box
        countLabel.frame = CGRect(x: 40, y: 0, width: bounds.width - 40, height: bounds.height)
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        textField.selectedTextRange = textField.textRange(from: textField.beginningOfDocument, to: textField.endOfDocument)
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        commit()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        commit()
        return false
    }

    func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
        if string.contains("\n") || string.contains("\r") {
            let clean = string.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
            if !clean.isEmpty, let current = textField.text as NSString? {
                textField.text = current.replacingCharacters(in: range, with: clean)
            }
            commit()
            return false
        }
        return true
    }

    @objc private func commit() {
        guard !committing else { return }
        committing = true
        let digits = field.text?.filter(\.isNumber) ?? ""
        if let number = Int(digits) {
            let next = min(count, max(1, number))
            onGo?(next - 1)
        }
        field.text = "\(page)"
        field.resignFirstResponder()
        committing = false
        onEndEditing?()
    }
}
