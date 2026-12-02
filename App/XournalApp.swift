import SwiftUI
import XoppCore
import XoppLatex
import XoppRender
import XoppSync

@main
struct XournalApp: App {
    init() {
        _ = XoppCoreInfo.module
        _ = XoppRenderInfo.module
        _ = XoppLatexInfo.module
        _ = XoppSyncInfo.module
        // A whiteboard is saved at its content size, which needs real text metrics.
        XoppWriter.boardTextMeasure = measureTextBox
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-xwUITest"), !args.contains("-xwKeepPrefs") {
            UserDefaults.standard.set("0", forKey: AppSettings.latencyKey)
            UserDefaults.standard.removeObject(forKey: AppSettings.appearanceKey)
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .background(FirstFrameProbe())
        }
    }
}
