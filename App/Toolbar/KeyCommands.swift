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
    static func escapeCommand() -> UIKeyCommand {
        let cmd = UIKeyCommand(title: "Close menu", action: #selector(CanvasViewController.keyEscape), input: UIKeyCommand.inputEscape)
        cmd.wantsPriorityOverSystemBehavior = true
        return cmd
    }

    /// Cmd+F, and Cmd+G / Shift+Cmd+G for the next / previous match (also live in the find field).
    static func findCommands() -> [UIKeyCommand] {
        [
            ("Find", #selector(CanvasViewController.keyFind), "f", UIKeyModifierFlags.command),
            ("Find next", #selector(CanvasViewController.keyFindNext), "g", .command),
            ("Find previous", #selector(CanvasViewController.keyFindPrevious), "g", [.command, .shift]),
        ].map { title, action, input, modifiers in
            let cmd = UIKeyCommand(title: title, action: action, input: input, modifierFlags: modifiers)
            cmd.wantsPriorityOverSystemBehavior = true
            return cmd
        }
    }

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
            ("r", "Read mode", #selector(CanvasViewController.keyRead)),
        ]
        var commands = letters.map { input, title, action in
            UIKeyCommand(title: title, action: action, input: input)
        }
        func priority(_ title: String, action: Selector, input: String, modifiers: UIKeyModifierFlags = []) -> UIKeyCommand {
            let cmd = UIKeyCommand(title: title, action: action, input: input, modifierFlags: modifiers)
            cmd.wantsPriorityOverSystemBehavior = true
            return cmd
        }
        commands.append(priority("Undo", action: #selector(CanvasViewController.keyUndo), input: "z", modifiers: .command))
        commands.append(priority("Redo", action: #selector(CanvasViewController.keyRedo), input: "z", modifiers: [.command, .shift]))
        commands.append(priority("Zoom in", action: #selector(CanvasViewController.keyZoomIn), input: "=", modifiers: .command))
        commands.append(priority("Zoom in", action: #selector(CanvasViewController.keyZoomIn), input: "+", modifiers: .command))
        commands.append(priority("Zoom out", action: #selector(CanvasViewController.keyZoomOut), input: "-", modifiers: .command))
        commands.append(priority("Fit width", action: #selector(CanvasViewController.keyFit), input: "0", modifiers: .command))
        commands.append(priority("Finish shape", action: #selector(CanvasViewController.keyReturn), input: "\r"))
        commands.append(priority("Copy", action: #selector(CanvasViewController.keyCopy), input: "c", modifiers: .command))
        commands.append(priority("Cut", action: #selector(CanvasViewController.keyCut), input: "x", modifiers: .command))
        commands.append(priority("Paste", action: #selector(CanvasViewController.keyPaste), input: "v", modifiers: .command))
        commands.append(priority("Delete", action: #selector(CanvasViewController.keyDeleteSelection), input: UIKeyCommand.inputDelete))
        // The Delete (backspace) key on a hardware keyboard.
        commands.append(priority("Delete", action: #selector(CanvasViewController.keyDeleteSelection), input: "\u{8}"))
        commands.append(escapeCommand())
        commands.append(priority("Close tab", action: #selector(CanvasViewController.keyCloseTab), input: "w", modifiers: .command))
        commands.append(priority("New tab", action: #selector(CanvasViewController.keyNewTab), input: "t", modifiers: .command))
        commands.append(priority("New notebook", action: #selector(CanvasViewController.keyNewNotebook), input: "n", modifiers: .command))
        commands.append(priority("New whiteboard", action: #selector(CanvasViewController.keyNewWhiteboard), input: "n", modifiers: [.command, .shift]))
        commands.append(priority("Save", action: #selector(CanvasViewController.keySave), input: "s", modifiers: .command))
        commands.append(priority("Bookmark page", action: #selector(CanvasViewController.keyBookmark), input: "d", modifiers: .command))
        commands.append(contentsOf: findCommands())
        for number in 1...9 {
            commands.append(priority("Tab \(number)", action: #selector(CanvasViewController.keySelectTab(_:)), input: "\(number)", modifiers: .command))
        }
        // KEY-06: "?" is Shift+/ on most layouts; some report it as "?" with Shift, some without.
        commands.append(priority("Keyboard shortcuts", action: #selector(CanvasViewController.keyShortcuts), input: "?", modifiers: .shift))
        commands.append(priority("Keyboard shortcuts", action: #selector(CanvasViewController.keyShortcuts), input: "?"))
        commands.append(priority("Keyboard shortcuts", action: #selector(CanvasViewController.keyShortcuts), input: "/", modifiers: .shift))
        commands.append(priority("Next tab", action: #selector(CanvasViewController.keyNextTab), input: "\t", modifiers: .control))
        commands.append(priority("Previous tab", action: #selector(CanvasViewController.keyPreviousTab), input: "\t", modifiers: [.control, .shift]))
        #if DEBUG
        commands.append(contentsOf: debugSystemKeyCommands())
        #endif
        return commands
    }

    #if DEBUG
    /// UI-test seam. The iPadOS 26 simulator never delivers Escape, Return or Backspace from XCUITest
    /// `typeKey` to the app (they do not reach `UIApplication.sendEvent`). Control+Option+Command+E/R/D
    /// do arrive, and stand in for those keys: the handler resolves the real binding for the key through
    /// the responder chain's `keyCommands`, exactly as UIKit matches it, and sends its action.
    static func debugSystemKeyCommands() -> [UIKeyCommand] {
        ["e", "r", "d"].map { input in
            let cmd = UIKeyCommand(
                title: "Test key \(input)",
                action: #selector(UIResponder.xwDebugSystemKey(_:)),
                input: input,
                modifierFlags: [.control, .alternate, .command]
            )
            cmd.wantsPriorityOverSystemBehavior = true
            return cmd
        }
    }

    static func debugSystemKeyInput(_ letter: String?) -> String? {
        switch letter {
        case "e": return UIKeyCommand.inputEscape
        case "r": return "\r"
        case "d": return "\u{8}"
        default: return nil
        }
    }
    #endif

    static func typing(_ root: UIView) -> Bool {
        root.deepestFirstResponder() is UITextField || root.deepestFirstResponder() is UITextView
    }
}

#if DEBUG
extension UIResponder {
    /// See `EditorKeyCommands.debugSystemKeyCommands()`.
    @objc func xwDebugSystemKey(_ sender: UIKeyCommand) {
        guard let input = EditorKeyCommands.debugSystemKeyInput(sender.input) else { return }
        var responder: UIResponder? = self
        while let current = responder {
            if let match = current.keyCommands?.first(where: { $0.input == input && $0.modifierFlags.isEmpty }),
               let action = match.action,
               current.canPerformAction(action, withSender: match) {
                UIApplication.shared.sendAction(action, to: current, from: match, for: nil)
                return
            }
            responder = current.next
        }
    }
}
#endif
