import UIKit

/// The `xw-debug` accessibility element. UI tests read its label as JSON.
/// Present whenever the canvas is up; `-xwUITest` is what tells a test launch to draw with a finger later.
final class DebugBridge {
    let view = UILabel(frame: CGRect(x: 0, y: 0, width: 4, height: 4))
    let uiTest: Bool

    init() {
        uiTest = ProcessInfo.processInfo.arguments.contains("-xwUITest")
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = "xw-debug"
        view.accessibilityLabel = "{}"
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.text = " "
    }

    func publish(_ json: String) {
        view.accessibilityLabel = json
    }
}
