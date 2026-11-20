import UIKit
import XoppCore

/// A number field for one size slot. Return commits. Letters do nothing while it is editing.
final class SizeControl: UIView {
    var onCommit: ((Double) -> Void)?
    var onEndEditing: (() -> Void)?
    let field = UITextField()
    var range: WidthRange
    private var returnDelegate: CommitOnReturn?

    init(range: WidthRange) {
        self.range = range
        super.init(frame: .zero)
        backgroundColor = BarChrome.pop
        layer.cornerRadius = 12
        layer.borderWidth = 1
        layer.borderColor = BarChrome.line.cgColor
        field.accessibilityLabel = "Slot size value"
        field.font = .systemFont(ofSize: 17)
        field.textColor = BarChrome.ink
        field.keyboardType = .numbersAndPunctuation
        field.borderStyle = .roundedRect
        field.returnKeyType = .done
        let delegate = CommitOnReturn(owner: self)
        returnDelegate = delegate
        field.delegate = delegate
        addSubview(field)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        field.frame = bounds.insetBy(dx: 8, dy: 8)
    }

    func begin(value: Double) {
        field.text = formatPointSize(value)
        field.becomeFirstResponder()
    }

    func commit() {
        let text = field.text?.replacingOccurrences(of: ",", with: ".") ?? ""
        guard let number = Double(text), number.isFinite else { return }
        let clamped = min(range.max, max(range.min, number))
        onCommit?(clamped)
        field.resignFirstResponder()
        onEndEditing?()
    }

    private final class CommitOnReturn: NSObject, UITextFieldDelegate {
        weak var owner: SizeControl?
        init(owner: SizeControl) { self.owner = owner }
        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            owner?.commit()
            return true
        }
    }
}
