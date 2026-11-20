import UIKit

extension UIView {
    func deepestFirstResponder() -> UIView? {
        if isFirstResponder { return self }
        for child in subviews {
            if let found = child.deepestFirstResponder() { return found }
        }
        return nil
    }
}

enum EditorKeyCommands {
    static func commands(target: Any) -> [UIKeyCommand] {
        let letters: [(String, String, Selector)] = [
            ("p", "Pen", #selector(CanvasViewController.keyPen)),
            ("h", "Highlighter", #selector(CanvasViewController.keyHighlighter)),
            ("e", "Eraser", #selector(CanvasViewController.keyEraser)),
            ("s", "Select", #selector(CanvasViewController.keySelect)),
            ("v", "Select", #selector(CanvasViewController.keySelect)),
            ("t", "Text", #selector(CanvasViewController.keyText)),
            ("a", "Shapes", #selector(CanvasViewController.keyShapes)),
        ]
        var commands = letters.map { input, title, action in
            UIKeyCommand(title: title, action: action, input: input)
        }
        commands.append(UIKeyCommand(
            title: "Undo",
            action: #selector(CanvasViewController.keyUndo),
            input: "z",
            modifierFlags: .command
        ))
        commands.append(UIKeyCommand(
            title: "Redo",
            action: #selector(CanvasViewController.keyRedo),
            input: "z",
            modifierFlags: [.command, .shift]
        ))
        _ = target
        return commands
    }

    static func typing(_ root: UIView) -> Bool {
        root.deepestFirstResponder() is UITextField || root.deepestFirstResponder() is UITextView
    }
}
