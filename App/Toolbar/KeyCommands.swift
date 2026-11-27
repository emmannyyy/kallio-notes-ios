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
    static func commands() -> [UIKeyCommand] {
        let letters: [(String, String, Selector)] = [
            ("p", "Pen", #selector(CanvasViewController.keyPen)),
            ("h", "Highlighter", #selector(CanvasViewController.keyHighlighter)),
            ("e", "Eraser", #selector(CanvasViewController.keyEraser)),
            ("s", "Select", #selector(CanvasViewController.keySelect)),
            ("v", "Select", #selector(CanvasViewController.keySelect)),
            ("t", "Text", #selector(CanvasViewController.keyText)),
            ("a", "Shapes", #selector(CanvasViewController.keyShapes)),
            ("l", "Laser pointer", #selector(CanvasViewController.keyLaser)),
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
        commands.append(UIKeyCommand(title: "Zoom in", action: #selector(CanvasViewController.keyZoomIn), input: "=", modifierFlags: .command))
        commands.append(UIKeyCommand(title: "Zoom in", action: #selector(CanvasViewController.keyZoomIn), input: "+", modifierFlags: .command))
        commands.append(UIKeyCommand(title: "Zoom out", action: #selector(CanvasViewController.keyZoomOut), input: "-", modifierFlags: .command))
        commands.append(UIKeyCommand(title: "Fit width", action: #selector(CanvasViewController.keyFit), input: "0", modifierFlags: .command))
        commands.append(UIKeyCommand(title: "Finish shape", action: #selector(CanvasViewController.keyReturn), input: "\r"))
        commands.append(UIKeyCommand(title: "Copy", action: #selector(CanvasViewController.keyCopy), input: "c", modifierFlags: .command))
        commands.append(UIKeyCommand(title: "Cut", action: #selector(CanvasViewController.keyCut), input: "x", modifierFlags: .command))
        commands.append(UIKeyCommand(title: "Paste", action: #selector(CanvasViewController.keyPaste), input: "v", modifierFlags: .command))
        commands.append(UIKeyCommand(title: "Delete", action: #selector(CanvasViewController.keyDeleteSelection), input: UIKeyCommand.inputDelete))
        commands.append(UIKeyCommand(title: "Close menu", action: #selector(CanvasViewController.keyEscape), input: UIKeyCommand.inputEscape))
        for number in 1...9 {
            let cmd = UIKeyCommand(
                title: "Tab \(number)",
                action: #selector(CanvasViewController.keySelectTab(_:)),
                input: "\(number)",
                modifierFlags: .command
            )
            cmd.wantsPriorityOverSystemBehavior = true
            commands.append(cmd)
        }
        let nextTab = UIKeyCommand(
            title: "Next tab",
            action: #selector(CanvasViewController.keyNextTab),
            input: "\t",
            modifierFlags: .control
        )
        nextTab.wantsPriorityOverSystemBehavior = true
        commands.append(nextTab)
        let prevTab = UIKeyCommand(
            title: "Previous tab",
            action: #selector(CanvasViewController.keyPreviousTab),
            input: "\t",
            modifierFlags: [.control, .shift]
        )
        prevTab.wantsPriorityOverSystemBehavior = true
        commands.append(prevTab)
        return commands
    }

    static func typing(_ root: UIView) -> Bool {
        root.deepestFirstResponder() is UITextField || root.deepestFirstResponder() is UITextView
    }
}
