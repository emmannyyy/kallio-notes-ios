import AppKit
import SwiftUI

/// The one Settings window for the whole app (⌘,). It is closed, never released, so the
/// window and the model behind it survive and the frame is restored where the user left it.
final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    /// The model the form edits: the same UserDefaults every editor reads.
    let settings = MacSettings()
    private let hosting: NSHostingController<SettingsView>

    init() {
        hosting = NSHostingController(rootView: SettingsView(settings: settings))
        // The window is exactly the size the form asks for: 460 pt wide, as tall as the content.
        hosting.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: hosting)
        window.title = "Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Rereads the stored values, then shows the window (centred the first time).
    func show() {
        settings.reload()
        guard let window else { return }
        if !window.setFrameUsingName("KallioSettings") {
            // The form's own height, so the window is never clipped or oversized.
            hosting.view.layoutSubtreeIfNeeded()
            let preferred = hosting.preferredContentSize
            if preferred.height > 1 {
                window.setContentSize(preferred)
            }
            window.center()
        }
        window.setFrameAutosaveName("KallioSettings")
        window.makeKeyAndOrderFront(nil)
    }
}
